# Algorithms for future implementation

Candidate algorithms for Kërko, grouped by job, with where each would fit in this codebase and a suggested order.
Compiled from a web search on 10 Nov 2026. **Most sources are vendor blogs and tutorials, not peer-reviewed research**,
so the specific figures (thresholds, latency targets, "% improvement" claims) are illustrative, not benchmarks. Validate
anything numeric against your own pilot data before relying on it.

## Suggested order

| # | Item | Why now | Effort |
|---|---|---|---|
| 1 | Rate limiting (token bucket) on public endpoints | Closes the open gap in `docs/PRODUCTION_READINESS.md` §2 | Small |
| 2 | Fixed-schedule reminders | Useful immediately, no data or model needed | Small |
| 3 | Rule-based risk checks (limits, velocity, name changes) | Cheap first line of defence against impersonation | Small–medium |
| 4 | Funnel analytics (event counting) | Blueprint §15 metrics need counting, not ML | Small |
| 5 | Reconciliation matching beyond exact reference | Only needed once real provider/bank-statement data exists | Medium |
| 6 | ML risk scoring (gradient boosting + anomaly detection) | Needs labelled data from a real pilot | Large |
| 7 | Per-payer reminder timing prediction | Needs repeated-payment history | Large |

## 1. Abuse protection and rate limiting

Gap today: `get_public_checkout`, `checkout-initiate` and the auth endpoints have no rate limits. Tokens are 192-bit
so guessing is infeasible, but flooding is possible.

| Algorithm | Behaviour | Use when |
|---|---|---|
| **Token bucket** | Allows short bursts, enforces an average rate | Default for APIs; good fit for the payer endpoints |
| **Sliding window (counter)** | Strict "N per period", compromise between accuracy and memory | Hard caps such as sign-ups per hour |
| **Sliding window (log)** | Most precise, most memory | Rarely worth it here |
| **Fixed window** | Simplest; lets bursts through at window edges | Only as a quick stopgap |

Implementation notes for Kërko:
- Key limits by IP **and** by token (checkout lookups) and by IP for sign-up/sign-in.
- Edge Functions are stateless, so the counter needs shared storage: a Postgres table with an atomic upsert (fits
  the existing stack) or Redis if added later. Also use Cloudflare/WAF limits in front of the web checkout, and
  Supabase Auth's own rate-limit settings plus CAPTCHA on sign-up.
- Return `429` with `Retry-After`; log rejected calls for alerting.

Sources: [Azion](https://www.azion.com/en/learning/api/rate-limiting-algorithms/),
[Gravitee](https://gravitee.io/rate-limiting-algorithms.html), [Redis guide](https://redis.io/tutorials/howtos/ratelimiting/).

## 2. Reminders and collections

- **Fixed sequence (start here):** e.g. 1 day before expiry, on expiry day, 3 days after. Simple to build as a
  scheduled function reading open requests. Needs the requester's consent per request and a cap on reminders so
  payers aren't spammed.
- **Per-payer timing prediction (later):** model each payer's days-to-pay distribution and send when they are most
  likely to respond; skip reminders for payers likely to pay anyway. Requires history of repeat payers, which Kërko
  only has for merchants/groups over time.
- Vendor claims such as "10–30% higher payment rates" or "30–40% better with automated sequences" are unverified
  marketing; measure with your own A/B test (blueprint metric: paid conversion).

Sources: [Chaser (PYMNTS)](https://www.pymnts.com/artificial-intelligence-2/2023/chaser-deploys-ai-to-predict-best-times-for-payment-reminders/),
[dev.to: predicting when a client will pay](https://dev.to/kynth/predicting-when-a-client-will-actually-pay-modeling-invoice-timing-with-an-ai-agent-2cjo),
[EngageLab](https://www.engagelab.com/blog/payment-reminder-email), [Symend](https://symend.com/blog/hyper-personalized-payment-reminders-boost-collections).

## 3. Fraud and risk scoring

Why it matters here: the requester chooses the name the payer sees (`recipient_name`), so impersonation and
social-engineering requests are the main abuse risk (blueprint §23).

**Start with rules (no data needed):**
- Per-user caps on amount, open requests and requests per hour (velocity).
- Flag recently created accounts with large amounts; flag frequent display-name changes.
- Block or review names that look like banks, authorities or well-known brands.
- Report-abuse flow and link kill-switch.

**Later, with labelled pilot data:**
- **Gradient boosting (XGBoost / LightGBM):** the usual default for tabular transaction scoring; fast and
  explainable enough for compliance review.
- **Anomaly detection (Isolation Forest, autoencoders):** finds unusual behaviour without many fraud labels; commonly
  used as an extra feature for the boosting model. Train anomaly models on legitimate traffic only.
- **Imbalance handling:** cost-sensitive loss weighting or undersampling; ensembling usually beats a single model.
- **Decisioning:** score → allow / manual review / block, thresholds tuned on your own false-positive tolerance.
- A cascade (cheap model on everything, heavier model only on ambiguous cases) keeps latency low. Latency targets in
  sources (≈100 ms total) are vendor/system-design figures, not standards.

Candidate features: account age, request velocity, amount vs. history, name-change count, payer failure rate,
share-channel mix, time-to-first-open.

Caveats: no model is useful without real labelled data; scores must be explainable and reviewable; check data
protection and automated-decision obligations with counsel before scoring real people.

Sources: [Codemia](https://codemia.io/courses/ml_systems_and_infrastructure/fraud_detection_and_anomaly_systems),
[Sift](https://sift.com/blog/fraud-score-how-ai-calculates-transaction-risk-in-real-time/),
[MDPI (BI-GBDT paper)](https://www.mdpi.com/2076-3417/16/2/876),
[HyperVerge](https://hyperverge.co/blog/fraud-detection-machine-learning/).

## 4. Reconciliation (matching payments to requests)

Today every request has a unique reference (`KRK-XXXXX`) and every attempt a unique provider reference, so matching a
provider event to a request is an **exact** match (already implemented in `apply_provider_event`). Fuzzy matching only
matters if you later reconcile against bank statements or merchant order systems (blueprint merchant tooling).

Pipeline pattern (deterministic first):
1. Exact: reference found in the payment reference/description.
2. Exact amount + payer/beneficiary name match.
3. Fuzzy: weighted score on amount (small tolerance), date proximity, and name similarity
   (Levenshtein / Jaro-Winkler; normalise case, diacritics such as ë/ç, abbreviations).
4. Confidence tiers: auto-accept (example ≈ 95%+), human review for the middle band with top candidates shown,
   otherwise unmatched.

Never auto-accept a fuzzy match for money movement without an amount check; keep rule-based accounting in code and
use any LLM only for messy name normalisation. Vendor "95%+ accuracy" claims are unverified.

Also relevant and **not** fuzzy: the planned reconciliation job that compares `PaymentProvider.paymentStatus()` with
stored attempts for anything still non-terminal after N minutes.

Sources: [Enterprise DNA](https://enterprisedna.co/resources/guides/accounting-automate-transaction-matching),
[CallSphere](https://callsphere.ai/blog/ai-agent-invoice-reconciliation-matching-payments-automatically),
[Odoo Smart Reconcile](https://apps.odoo.com/apps/modules/16.0/softeam_smart_reconcile),
[GrowwStacks](https://growwstacks.com/blog/automated-bank-reconciliation-n8n-gpt4).

## 5. Other ideas (not researched in depth)

- **Smart bank suggestion / retry:** after a failure, suggest another bank using historical success rates per bank
  (needs real provider data and per-bank coverage).
- **Amount sanity checks:** flag unusual or repeated amounts relative to a requester's history.
- **Funnel analytics:** link-open, checkout-start, authorization-completion and paid-conversion rates from event
  counts (blueprint §15). No ML needed; mostly new event types plus queries.
- **Request expiry heuristics:** suggest expiry from the use case (e.g. shorter for restaurants, longer for rent).

## Already in the codebase

| Algorithm | Where |
|---|---|
| HMAC-SHA256 signatures with timestamp tolerance, constant-time compare | `Services/WebhookSigner.swift`, `supabase/functions/_shared/signature.ts` |
| Idempotency keys with unique constraints; deduplication by provider event id | `payment_attempts`, `processed_provider_events`, `PaymentEngine` |
| Finite state machine for payment and attempt status | `Domain/PaymentStatus.swift`, `kerko_can_transition`, `state-machine.ts` |
| 192-bit cryptographically random public tokens | `SecureToken`, `create_payment_request` |
| Row-level locking to serialise concurrent notifications | `apply_provider_event` |
