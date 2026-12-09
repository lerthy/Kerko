# Supabase setup

Until you do this the app runs entirely on its local demo backend. Nothing here has been run against a live
Supabase project by the author (no credentials were available); `./scripts/test-backend.sh` verifies the SQL and
function logic locally. Expect to debug small environment differences on first deploy.

## 1. Create the project and apply the schema

```bash
brew install supabase/tap/supabase          # or any supported install method
supabase login
supabase link --project-ref <YOUR-PROJECT-REF>
supabase db push                            # applies supabase/migrations/*
```

Migrations: `…01_core_schema` (tables, RLS, grants), `…02_payment_functions` (state machine + payment functions),
`…03_mock_provider` (simulation only).

In the dashboard: **Authentication → Providers → Email**. For the demo, disable "Confirm email" so sign-up returns a
session immediately (with confirmation on, the app tells the user to confirm and sign in).

## 2. Edge Function secrets and deployment

```bash
openssl rand -hex 32                        # → MOCK_WEBHOOK_SECRET
supabase secrets set KERKO_ENABLE_MOCK_PROVIDER=true MOCK_WEBHOOK_SECRET=<value> KERKO_PAYMENT_PROVIDER=mock
supabase functions deploy checkout-initiate
supabase functions deploy provider-webhook      # deployed with verify_jwt=false via supabase/config.toml
supabase functions deploy mock-bank-decision
```

`SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY` are injected into deployed functions automatically. Never copy the
service-role key anywhere else. **Do not enable `KERKO_ENABLE_MOCK_PROVIDER` in a production project.**

Local development: `supabase start` then `supabase functions serve --env-file supabase/.env` (copy values from
`.env.example`).

## 3. Point the app at the project

1. Dashboard → **Project Settings → API**: copy the project URL and the **anon / publishable** key.
2. `cp Config/SupabaseConfig.example.plist Kerko/SupabaseConfig.plist`, fill in `SUPABASE_URL` and
   `SUPABASE_ANON_KEY` (leave `KERKO_PUBLIC_BASE_URL` until a web checkout exists). The file is git-ignored.
   Alternatively set the same names as environment variables in the Xcode scheme (Run → Arguments).
3. Run the app. Profile → *Environment* should show **Backend: Supabase**.

Check the wiring with curl (replace values):

```bash
curl -s "$SUPABASE_URL/rest/v1/supported_banks?select=code,name" -H "apikey: $SUPABASE_ANON_KEY"
# → the 3 demo banks. A request to payment_requests with only the anon key must return 401/403 or [].
```

## 4. Housekeeping

- Schedule `select public.expire_overdue_requests();` (pg_cron or a scheduled function). Reads also expire lazily, so
  this only keeps stored statuses tidy.
- Optional Realtime: `payment_requests` is added to the `supabase_realtime` publication by the migration; the app
  currently polls instead.
- Free-tier projects pause when idle and have no backup SLA. Keep demo data synthetic and export SQL periodically.

## Security checklist before sharing the project

- [ ] Service-role key exists only as Edge Function environment (not in the app, repo, or `.env` committed).
- [ ] `MOCK_WEBHOOK_SECRET` is random and not reused.
- [ ] Email confirmation / password policy decided for your audience.
- [ ] `supabase/tests/payment_flow.test.sql` passes against the project's database (`psql "$DATABASE_URL" -f …`).
- [ ] You understand that `mock-bank-decision` is public by design in the simulation: anyone who knows a provider
  reference can "approve" a simulated payment. It must stay disabled outside demos.
