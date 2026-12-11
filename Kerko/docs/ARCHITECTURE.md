# Architecture

## Layers

| Layer | Location | Rule |
|---|---|---|
| Presentation | `Features/`, `DesignSystem/`, `App/` | SwiftUI + `@Observable` view models. Depends only on repository protocols and domain types. |
| Domain | `Domain/` | Pure Swift. `PaymentEngine` owns every payment rule. No networking, no UI, no provider code. |
| Services | `Services/` | `PaymentProvider` protocol and implementations, webhook signing, link/QR helpers. |
| Data | `Data/` | `AuthRepository`, `PaymentRequestRepository`, `CheckoutRepository`; `SupabaseBackend` (the product) and `LocalBackend` (debug builds only: tests and previews). |
| Backend | `supabase/` | Postgres (RLS + SECURITY DEFINER functions) and Edge Functions. |

`AppEnvironment.live()` is the only place that chooses between local and Supabase backends (Supabase when the config file is present; the in-app demo backend only for tests and previews).

## Payment states

`created → awaiting_payer → pending → succeeded → refunded`, with `failed`, `cancelled`, `expired` branches.

| From | To (allowed) |
|---|---|
| created | awaiting_payer, cancelled, expired |
| awaiting_payer | pending, succeeded, failed, cancelled, expired |
| pending | succeeded, failed |
| failed | awaiting_payer (payer retry), cancelled, expired |
| succeeded | refunded (no refund flow exists yet) |
| cancelled, expired, refunded | — |

The table is implemented three times and kept in sync deliberately: `PaymentStatus.allowedNext` (Swift),
`kerko_can_transition` (SQL, authoritative on Supabase) and `state-machine.ts` (Edge Functions). Tests assert all
of them. Each **attempt** (one bank authorization) has its own smaller state machine (`AttemptStatus`); the request
status derives from attempt outcomes.

Rules worth knowing:

- A request with a payment `pending` at the bank cannot be cancelled or expired (an in-flight bank payment can't be
  assumed cancellable).
- A success reported for an attempt that was already cancelled/expired is **not** applied; it is logged as
  `RECONCILIATION REQUIRED` for manual handling. (Real money may have moved in a live system.)
- An unexpected event order (e.g. `pending` after `succeeded`) never regresses status.

## Payment flow

```
Requester app      Backend (RLS + functions)         Provider (mock → PISP)        Payer
create request ──► create_payment_request()
share link ───────────────────────────────────────────────────────────────────────► opens link
                   get_public_checkout(token) ◄───────────────────────────────────── sees recipient/amount
                   checkout-initiate ◄──────────────────────────────────────────────── selects bank
                     prepare_payment_attempt()  (validate, idempotency)
                     provider.createInitiationSession() ───────────► session
                     record_payment_attempt()   → request = awaiting_payer
                                                                       payer authorizes at bank
                   provider-webhook ◄── signed notification ◄──────── pending / succeeded / failed
                     verify signature + timestamp (HMAC, 5 min)
                     apply_provider_event(): dedupe by event id, match amount, check transition
requester polls ─► status = succeeded (read via RLS)
```

The payer's screen after the bank step only **asks the server** for status. It never treats the bank screen or any
redirect as proof of payment.

### Idempotency and duplicates

- `checkout-initiate` takes an `idempotency_key`; `unique(request_id, idempotency_key)` plus a deterministic
  provider reference make double taps and retries return the same session.
- Notifications are deduplicated by `(provider, event_id)` in `processed_provider_events` and serialized with row locks.
- Amount and currency in a notification must equal the attempt's; mismatches are rejected and logged, not applied.

### Retry handling

A failed attempt leaves the request `failed` and payable until expiry. The payer retries with a new idempotency key
(a new attempt); previous open attempts are cancelled. Provider webhooks should be retried by the provider on 5xx;
the endpoint returns 200 for every handled outcome (applied, duplicate, stale, rejected-and-logged) and 5xx only for
transient failures.

## Provider abstraction

```swift
protocol PaymentProvider {
    func createInitiationSession(_:) async throws -> InitiationSession   // idempotent per key
    func paymentStatus(providerReference:) async throws -> ProviderStatusSnapshot
    func verifyNotification(body:headers:now:) throws -> VerifiedProviderEvent   // never mutates state
    func cancelSession(providerReference:) async throws
}
```

The TypeScript twin lives in `supabase/functions/_shared/providers/types.ts`; adapters normalise provider statuses to
`ProviderState`. `MockPaymentProvider`/`MockProvider` simulate the PISP **and** the bank side (they sign the
notifications a real provider would send). The mock is only available when `KERKO_ENABLE_MOCK_PROVIDER=true`.
Adding a real provider = implement the TS interface, register it in `providers/registry.ts`, add its webhook
signature scheme in `verifyNotification`; no change to SQL or the app.

## Data model (Supabase)

| Table | Purpose | Client access |
|---|---|---|
| `profiles` | one row per auth user (created by trigger) | select own; update `display_name` only |
| `supported_banks` | banks offered at checkout (all simulations) | select active (anon + authenticated) |
| `payment_requests` | canonical request; `amount_minor` integer cents; unique `public_token` and `reference` | select own; **no** insert/update/delete |
| `payment_attempts` | one row per bank authorization; unique `(provider, provider_reference)` and `(request_id, idempotency_key)` | none |
| `payment_events` | append-only audit trail (trigger blocks update/delete) | select via owning request |
| `processed_provider_events` | duplicate-notification protection | none |
| `mock_provider_sessions` | mock provider state (simulation only; drop in production) | none |

All tables have RLS enabled; privileges start from zero and are granted minimally. Status changes happen only inside
SECURITY DEFINER functions (`search_path` pinned to empty). Functions callable by clients: `create_payment_request`,
`cancel_payment_request`, `get_public_checkout`. Everything that touches attempts or provider events is
`service_role`-only.

## Backend

`SupabaseBackend` is the product backend. It speaks plain REST to GoTrue,
PostgREST and Edge Functions (no SDK dependency) using only the anon key; session tokens are stored in the Keychain.

`LocalBackend` (an actor that mimics the server, running `PaymentEngine` with `MockPaymentProvider`) exists only in debug builds, as a fast
harness for tests and Xcode previews. Without the config file the app falls back to it, so a release build must always ship with `SupabaseConfig.plist`.
