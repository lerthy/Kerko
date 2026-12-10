# Shared expenses, groups and settlements

Status: implemented in the **local backend** (the app's offline "trusted layer") and on **Supabase** (migration `20261211000001_groups.sql`, applied to the hosted project; verified by SQL tests, not yet on a real device).

## Trust boundary

All money and permission rules live in `Domain/GroupEngine.swift` (+ `Splitting.swift`, `SettlementEngine.swift`).
Views only display results and send intents. `LocalBackend` applies each mutation to a copy of the ledger and commits
only if it passes validation, so a rejected request leaves no trace (tested). The Supabase twin is
`supabase/migrations/20261211000001_groups.sql`: tables with RLS and no direct access, plus SECURITY DEFINER `group_*`
functions for authenticated users only. The server checks membership, roles, archived groups (read-only), limits,
that shares add up to the total (equal splits within 1 cent) and that settlements fit the balances. The app still
computes the split rounding and the settle-up suggestions (`SupabaseGroups.swift`); the server re-validates the result.
Tests: `supabase/tests/groups.test.sql` (run by `scripts/test-backend.sh`).

## Money

Integer cents everywhere; percentages are basis points (10 000 = 100%). No floating point in any financial path.

- **Equal:** `total / n` each, the remainder cents handed out one by one; the starting person rotates per expense
  (derived from the expense id) so rounding doesn't always favour the same person.
- **Amounts:** must add up exactly to the total (zero = excluded).
- **Percent:** largest-remainder method; percentages must total exactly 100.00%.
- Excluding someone = not selecting them. Invariant (tested with ~500 random cases): `sum(shares) == total`, and
  equal/percent shares are within one cent of the exact value.

## Balances

`net = paid − share + settlements sent − settlements received` (confirmed settlements only; pending/rejected/cancelled
change nothing). Nets always sum to 0 (property-tested). Positive means others owe you.

Worked example (spec): Alex pays €60, John €30, Sara €0, each share €30 → Alex +€30, John €0, Sara −€30 → one
transfer: Sara pays Alex €30.

## Minimising transfers

Settling with the fewest payments is NP-hard in general. Approach: partition the people with non-zero balances into the
maximum number of disjoint groups that each sum to zero; a group of k people needs k − 1 transfers.
- ≤ 12 people: **exact** (bitmask DP over subsets, O(2ⁿ·n)).
- more: deterministic greedy (largest creditor ↔ largest debtor), at most n − 1 transfers.
Tests verify every suggestion set zeroes all balances, never exceeds n − 1 transfers, and beats naive greedy where
independent sub-groups exist (e.g. {+5, −3, −2} and {+4, −4} → 3 transfers, not 4).

## Settlements are not payments

A settlement is a **record by people** that money changed hands outside Kërko (cash, bank app). Flow: the payer taps
"I paid" → *pending* → the receiver confirms (or rejects); the receiver can also record "I received it" (confirmed at
once); admins can confirm for guests who have no account. The UI says plainly that Kërko doesn't move or verify this
money. The server checks amounts against current balances (including other pending payments, so two pending payments
can't overpay). Nothing here claims a bank transfer happened. To collect real, verified money, use a payment request
(same verified-webhook flow as before); linking a settlement to a payment request is a future step.

## Permissions

| Action | Owner | Admin | Member |
|---|---|---|---|
| Add expenses, record own payments | ✓ | ✓ | ✓ |
| Delete expense | any | any | own only |
| Add guest by name, remove others | ✓ | ✓ (not admins) | – |
| Promote/demote admins, archive | ✓ | – | – |
| Leave group | – (archive instead) | ✓ | ✓ |

Members can only leave/be removed with a zero balance and no pending settlements. Removed members stay in the ledger
(soft removal) so history stays correct. Archived groups are read-only and their invite link stops working.

## Photos (receipts)

Optional photo on a group expense or a payment request, Supabase mode only (migration `20261211000002_receipts.sql`).
The `receipts` bucket is private (2 MB, JPEG only); the app shrinks the picture first and uploads under `<my user id>/`.
The database stores only the path. Group members read an expense photo through a short-lived signed link; the payer reads a
request photo only after tapping "View photo", through the `receipt-url` Edge Function (token scoped, 2-minute link).
Photos are people's own uploads and are not verified. Known gaps: a photo stays in storage after its expense or request is
deleted or if saving fails after the upload (no cleanup job yet), and "ask several people" requests have no photo.

## Not built yet (and why)

| Item | State |
|---|---|
| Device test of groups against Supabase | Not done. SQL tests pass; the Swift client builds but has no automated test. |
| Push notifications and per-event preferences | Needs the paid Apple Developer Program (APNs). In-app: group events appear in **Activity**. |
| Multi-recipient payment requests ("request €10 from five people") | One request per person today. Plan: a `request_batches` parent with N child requests, each with its own link/status. |
| Claiming a guest by a later signup | Not built; guests stay name-only. |
| Refunds | No provider support in the mock; state exists (`refunded`) but no flow. |
| QR scanner verified on a device | Written with AVFoundation, iOS only; **untested at runtime** (no camera in this environment). Scanned text is validated before anything happens. |

## Rewards / cashback (evaluation, not implemented)

Feasible as an isolated module, **only** when a funding source and legal basis exist. Do not ship UI that implies
cashback before then. Suggested shape when the time comes:
- Tables `reward_campaigns` (rules, budget, window), `reward_eligibility`, `reward_ledger` (append-only entries, status
  pending/earned/paid/revoked), all server-written; clients read their own rows under RLS.
- Trigger rewards only from **verified** `succeeded` payment events (never from clicks or redirects), with idempotency
  keyed by `(campaign, payment_attempt)`.
- Funding/payout must be handled by a licensed partner; a cashback balance Kërko holds could count as stored value
  (blueprint: no wallet). Needs legal review first.

## Business / merchant (evaluation, not implemented)

The payment-request pipeline already covers the core: unique links, verified status, references. Missing pieces:
business profiles (`merchant_accounts`, in the blueprint but not built), invoice/reference fields on requests,
team roles (reuse the group role model), CSV export, a dashboard, and refunds (only if the PISP contract supports
returns). Recommended order: merchant profile → invoice reference + export → team roles → dashboard.

## Links for people added by name

Someone added by name has no account, so they can't open the app. Any member can open **Members → ⋯ → Share their link or QR** next to that person. It creates a secret link (`/m/<token>`, stored in `group_members.view_token`) that opens a read-only web page with only that person's balance and the expenses they are part of. They can't change anything, and the page never shows other members' balances or names, except who paid and who the organiser is.

- Possession of the link is the credential, like a payment link. It is `noindex` and not cached.
- The link stops working when the person is removed from the group.
- The page can't record a payment. The organiser records it in the app.
- Not available in local demo mode (no server).
- Gap: a person who later installs the app and joins by invite is a separate member from their name-only entry. There is no merge yet.
