# Production readiness

Kërko must **not** initiate real payments until a licensed PISP agreement, bank coverage, a regulatory opinion and
operational ownership exist (blueprint §21 "production launch gate"). This document records what the codebase is ready
for, what it is not, and what has to happen first. Regulatory statements below come from the blueprint and have **not**
been independently verified; confirm them with Kosovo fintech counsel and the CBK.

## 1. Findings from reviewing the blueprint

Inconsistencies and assumptions discovered while implementing it:

| # | Finding | Decision / action |
|---|---|---|
| 1 | Blueprint state names (CREATED, INITIATED, PAID, REJECTED, RETURNED…) differ from the product brief (created, awaiting_payer, pending, succeeded, failed, cancelled, expired, refunded). | Followed the brief. Mapping: INITIATED/AWAITING_PAYER → `awaiting_payer`; PAID → `succeeded`; REJECTED/FAILED → `failed`; RETURNED/REVERSED → `refunded` (no flow yet; original events are never erased). |
| 2 | Blueprint suggests storing only a hash of the public token. The requester must be able to re-share the link later, so the token must be retrievable by its owner. | Token stored in clear in `payment_requests` (RLS: owner-only read). Anonymous payers cannot read the table; they use `get_public_checkout(token)`. Revisit if DB read access by staff is a concern (e.g. store an encrypted token or let the requester regenerate). |
| 3 | Blueprint's payer journey is a **mobile web page** (Next.js/Vercel) so the payer needs no app. | Built as a simulation in the KerkoWeb repo (`/r/:token`, see its `PAYER_PAGE_PLAN.md`): payer opens the link in a browser, picks a demo bank, approves in a simulated bank screen and sees the server-verified result. Exercised locally against `scripts/dev-api.sh`; not yet run against a hosted Supabase project or on real devices, and there is no real provider. |
| 4 | Blueprint API is REST-style (`POST /requests`, `GET /r/{token}`…). | Implemented as PostgREST RPC functions (requester + public read) and Edge Functions (initiate, webhook), which gives the same boundaries with less code. |
| 5 | Tables `merchant_accounts`, `share_events` are in the blueprint but not in the brief's table list. | Not built (merchant tooling is out of MVP). |
| 6 | Blueprint legal/market claims (Law 10/L-026, CBK regulations, TIPS-K, competitor features, capital figures) are dated 9 Nov 2026 and cite sources the author could not re-check. | Treated as assumptions, not facts, in this repo. |
| 7 | The Xcode template targets iOS 27.2 only, Swift language mode 5. | Left as generated. Lower the deployment target before shipping to real users. |
| 8 | "Realtime" in the blueprint vs. effort: Supabase Realtime needs a websocket client. | App polls every 2 s while a request page is visible; documented as a gap. |

## 2. Security review (current state)

Strengths (all covered by tests unless noted):

- Clients cannot write payment tables or change status; only `service_role` functions can (SQL tests assert
  `insufficient_privilege` for direct updates, inserts, event deletion, and calls to privileged functions).
- Row Level Security isolates requesters; public payer reads are token-scoped and minimal (no requester id, no token echo).
- Notifications are authenticated (HMAC-SHA256, constant-time compare, ±5 min window), de-duplicated by event id, amount/currency
  checked, and idempotent; redirects/bank screens are never proof of payment.
- Audit trail is append-only (trigger) and records rejected and reconciliation-required events.
- No secrets in the app. Only the anon key is shipped; service-role key and webhook secret exist only in Edge Function secrets.
  `.env`, `SupabaseConfig.plist` are git-ignored. Session tokens live in the Keychain (`AfterFirstUnlockThisDeviceOnly`).
- No bank credentials, PINs, OTPs or card data are collected; the mock bank screen has no credential fields.

Open items (must be addressed before any pilot with real users):

| Risk | Detail | Suggested fix |
|---|---|---|
| **No rate limiting** | `get_public_checkout`, `checkout-initiate`, auth endpoints are open to enumeration/abuse (tokens are 192-bit so guessing is infeasible, but flooding is possible). | Edge/WAF limits (Cloudflare), per-IP + per-token counters in Postgres, Supabase Auth rate-limit settings, CAPTCHA on sign-up. |
| Mock decision endpoint is public | `mock-bank-decision` lets anyone holding a provider reference "approve" a simulated payment. | Keep `KERKO_ENABLE_MOCK_PROVIDER` off outside demos; remove the function and `mock_provider_sessions` in production. |
| Provider webhook replay window | Replay protection = timestamp tolerance + event-id dedupe table (retained forever). | Keep the table; add retention policy and alerting on rejected signatures. |
| Local backend password hashing | `LocalBackend` uses salted SHA-256 for **demo** accounts only. | Not used with Supabase Auth; remove or gate behind `#if DEBUG` for release builds. |
| No device/jailbreak, certificate pinning, or screenshot protection | Not required for a demo. | Evaluate for production (pinning has operational cost). |
| Fraud/social engineering | A requester chooses the displayed name (`recipient_name`); a malicious requester can impersonate. | Verified display names / KYB via the PISP partner, report-abuse flow, limits, link expiry (exists), velocity checks. |
| Data protection | No privacy notice, retention policy or DSR process. Event details hold minimal personal data. | Privacy counsel; define retention; add account deletion. |
| Dependency/secret scanning, SAST, pen test | None configured. | CI with secret scanning + independent penetration test (blueprint §21). |
| Edge Functions untested in the real runtime | E2E ran under Node with a Deno shim. | Run against a staging Supabase project; add CI using `supabase start`. |

## 3. Replacing the mock with a PISP

Contract: implement `PaymentProvider` (`supabase/functions/_shared/providers/types.ts`; Swift twin in
`Kerko/Services/PaymentProvider.swift`) and register it in `providers/registry.ts`.

| Method | What the provider integration must supply |
|---|---|
| `createInitiationSession` | Create a payment initiation for amount (minor units), beneficiary, reference, bank, return URL; **idempotent** on `idempotencyKey`; return the provider reference and the bank/PISP authorization URL (open it in a browser/app switch — Kërko never embeds bank credential entry). |
| `getPaymentStatus` | Authenticated status query used for polling and reconciliation (webhooks alone are not enough). |
| `verifyNotification` | The provider's real signature scheme (cert/HMAC), timestamp + replay checks, mapping of provider statuses to `awaiting_authorization / pending / succeeded / failed / cancelled`. Provider-specific "booked/settled" semantics must be mapped deliberately — decide what counts as final. |
| `cancelSession` | Cancel where supported; otherwise no-op (and rely on the in-flight rules). |

Also needed: a hosted return page (navigation only), a reconciliation job comparing `getPaymentStatus` with stored
attempts for anything non-terminal after N minutes, provider outage handling (honest `pending` states), and a
`refunded`/returns flow if the contract supports returns.

**Bank integration requirements** (from blueprint §10–12, to confirm in writing from the provider): list of Kosovo
banks and account types reachable today with date last tested; whether the payer needs any account/app; supported
authorization journeys (redirect, app switch, embedded); sandbox + production certification; fees per initiation /
success / failure / return; signed webhooks, idempotency, status polling, reconciliation files; who handles SCA,
consent records, complaints, fraud investigation, retention and regulator reporting.

## 4. CBK authorization readiness checklist

Not legal advice. Pre-application steps suggested by the blueprint:

- [ ] Informational pre-application meeting with CBK Licensing and Standardization (contact and draft email in blueprint §25).
- [ ] Written legal opinion: is Kërko a technical service provider, agent, outsourced provider, or itself a payment
      institution under the Law on Payment Services and CBK regulations?
- [ ] Decision: partner with a licensed PISP (Option B) vs. apply for own PISP authorization (initial capital €50,000 plus
      initial expense fund per blueprint — verify; professional indemnity insurance; governance, ICT/cyber,
      incident-reporting, outsourcing and business-continuity controls; SCA/open-communication technical standards).
- [ ] Customer disclosures, consent wording, complaints process, terms of service, privacy notice.
- [ ] Data protection mapping (controller/processor with the PISP), retention, cross-border transfer review.
- [ ] Incident response plan and operational ownership (support, reconciliation, provider outages).
- [ ] Independent penetration test and secure-SDLC evidence.
- [ ] Remove/disable everything simulation-related for the production environment (see §5).

## 5. Production deployment checklist

- Separate Supabase **production project**; no mock tables/functions; `KERKO_ENABLE_MOCK_PROVIDER` unset; real provider secrets in function secrets; key rotation plan.
- Hosted payer web checkout + Associated Domains (`apple-app-site-association`, entitlement, signing) on a domain Kërko controls; real `KERKO_PUBLIC_BASE_URL`.
- Rate limiting/WAF, alerting on rejected signatures, reconciliation exceptions and failed webhooks; structured logging with retention.
- Backups with tested restore, PITR, migration process in CI (`supabase db push` from reviewed PRs), staging environment.
- Remove `LocalBackend` demo auth and sample-data tooling from release builds (`#if DEBUG`); lower iOS deployment target; accessibility audit on devices; App Store privacy manifest and review notes explaining payment-initiation partner model.
- Launch gates from the blueprint: provider contract, regulator/legal model, bank coverage matrix and operational ownership documented; no "instant" or "all banks" claims without evidence; no customer funds or stored balances.
