-- SIMULATION ONLY: state for the mock payment provider (stands in for a licensed PISP).
-- Edge Functions are stateless, so the mock keeps its "bank side" session state here.
-- Drop this table (and the mock Edge Functions) in production environments.

create table public.mock_provider_sessions (
  provider_reference text primary key,
  amount_minor       integer not null check (amount_minor > 0),
  state              text not null default 'awaiting_authorization'
                       check (state in ('awaiting_authorization', 'pending', 'succeeded', 'failed', 'cancelled')),
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now()
);

-- No client access whatsoever; only service_role (which bypasses RLS) uses it.
alter table public.mock_provider_sessions enable row level security;
revoke all on public.mock_provider_sessions from anon, authenticated;
