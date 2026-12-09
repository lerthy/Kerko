-- Kërko core schema.
-- Money is stored as integer minor units (EUR cents). Clients can READ their own data under RLS, but every
-- payment status change goes through SECURITY DEFINER functions that only the backend (service_role) can call.

create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;

-- ---------------------------------------------------------------------------
-- Types
-- ---------------------------------------------------------------------------
create type public.payment_status as enum
  ('created', 'awaiting_payer', 'pending', 'succeeded', 'failed', 'cancelled', 'expired', 'refunded');

create type public.attempt_status as enum
  ('awaiting_payer', 'pending', 'succeeded', 'failed', 'cancelled', 'expired');

create type public.payment_event_type as enum (
  'request_created', 'checkout_viewed', 'attempt_created', 'provider_event_accepted', 'provider_event_rejected',
  'duplicate_event_ignored', 'status_changed', 'request_cancelled', 'request_expired'
);

-- ---------------------------------------------------------------------------
-- profiles
-- ---------------------------------------------------------------------------
create table public.profiles (
  id           uuid primary key references auth.users (id) on delete cascade,
  display_name text not null check (char_length(display_name) between 1 and 60),
  email        text,
  created_at   timestamptz not null default now()
);

create function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id, display_name, email)
  values (
    new.id,
    left(coalesce(nullif(trim(new.raw_user_meta_data ->> 'display_name'), ''), split_part(new.email, '@', 1), 'User'), 60),
    new.email
  );
  return new;
end $$;

create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- ---------------------------------------------------------------------------
-- supported_banks (all simulations in this build)
-- ---------------------------------------------------------------------------
create table public.supported_banks (
  code          text primary key check (code ~ '^[A-Z0-9_]{3,40}$'),
  name          text not null,
  is_simulation boolean not null default true,
  is_active     boolean not null default true,
  created_at    timestamptz not null default now()
);

insert into public.supported_banks (code, name, is_simulation) values
  ('DEMO_DARDANIA', 'Demo Bank Dardania', true),
  ('DEMO_RUGOVA',   'Demo Bank Rugova',   true),
  ('DEMO_SHARRI',   'Demo Bank Sharri',   true);

-- ---------------------------------------------------------------------------
-- payment_requests
-- ---------------------------------------------------------------------------
create table public.payment_requests (
  id             uuid primary key default gen_random_uuid(),
  requester_id   uuid not null references public.profiles (id) on delete restrict,
  recipient_name text not null check (char_length(recipient_name) between 1 and 60),
  amount_minor   integer not null check (amount_minor between 50 and 100000),
  currency       char(3) not null default 'EUR' check (currency = 'EUR'),
  description    text not null default '' check (char_length(description) <= 140),
  reference      text not null unique,
  status         public.payment_status not null default 'created',
  -- Unguessable (192-bit) public token used in the payer link. Readable only by the owner via RLS;
  -- anonymous payers reach a request exclusively through get_public_checkout(token).
  public_token   text not null unique check (char_length(public_token) between 20 and 64),
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  expires_at     timestamptz not null,
  paid_at        timestamptz,
  check (expires_at > created_at)
);

create index payment_requests_requester_created_idx on public.payment_requests (requester_id, created_at desc);
create index payment_requests_open_expiry_idx on public.payment_requests (expires_at)
  where status in ('created', 'awaiting_payer', 'failed');

-- ---------------------------------------------------------------------------
-- payment_attempts
-- ---------------------------------------------------------------------------
create table public.payment_attempts (
  id                 uuid primary key default gen_random_uuid(),
  request_id         uuid not null references public.payment_requests (id) on delete restrict,
  provider           text not null,
  provider_reference text not null,
  bank_code          text not null references public.supported_banks (code),
  amount_minor       integer not null check (amount_minor > 0),
  status             public.attempt_status not null default 'awaiting_payer',
  authorization_url  text not null,
  idempotency_key    text not null check (char_length(idempotency_key) between 1 and 100),
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  unique (provider, provider_reference),
  unique (request_id, idempotency_key)
);

create index payment_attempts_request_idx on public.payment_attempts (request_id);

-- ---------------------------------------------------------------------------
-- payment_events: append-only audit trail
-- ---------------------------------------------------------------------------
create table public.payment_events (
  id          uuid primary key default gen_random_uuid(),
  request_id  uuid not null references public.payment_requests (id) on delete restrict,
  attempt_id  uuid references public.payment_attempts (id) on delete restrict,
  event_type  public.payment_event_type not null,
  from_status public.payment_status,
  to_status   public.payment_status,
  source      text not null check (source in ('requester', 'payer', 'provider', 'system')),
  detail      text not null default '',
  created_at  timestamptz not null default now()
);

create index payment_events_request_idx on public.payment_events (request_id, created_at);

create function public.reject_event_mutation() returns trigger language plpgsql as $$
begin
  raise exception 'payment_events is append-only';
end $$;

create trigger payment_events_append_only before update or delete on public.payment_events
  for each row execute function public.reject_event_mutation();

-- ---------------------------------------------------------------------------
-- processed_provider_events: duplicate-notification protection (idempotency)
-- ---------------------------------------------------------------------------
create table public.processed_provider_events (
  provider      text not null,
  event_id      text not null,
  payload_hash  text not null,
  received_at   timestamptz not null default now(),
  primary key (provider, event_id)
);

-- ---------------------------------------------------------------------------
-- Row Level Security
-- ---------------------------------------------------------------------------
alter table public.profiles                  enable row level security;
alter table public.supported_banks           enable row level security;
alter table public.payment_requests          enable row level security;
alter table public.payment_attempts          enable row level security;
alter table public.payment_events            enable row level security;
alter table public.processed_provider_events enable row level security;

-- Start from zero privileges, then grant the minimum.
revoke all on all tables in schema public from anon, authenticated;
revoke all on all functions in schema public from public, anon, authenticated;

grant select on public.profiles to authenticated;
grant update (display_name) on public.profiles to authenticated;
create policy profiles_select_own on public.profiles for select to authenticated using (id = auth.uid());
create policy profiles_update_own on public.profiles for update to authenticated
  using (id = auth.uid()) with check (id = auth.uid());

grant select on public.supported_banks to anon, authenticated;
create policy banks_select_active on public.supported_banks for select to anon, authenticated using (is_active);

-- Owners can READ their requests. There is deliberately NO insert/update/delete policy or grant:
-- creation and status changes only happen through the functions below.
grant select on public.payment_requests to authenticated;
create policy requests_select_own on public.payment_requests for select to authenticated using (requester_id = auth.uid());

grant select on public.payment_events to authenticated;
create policy events_select_own on public.payment_events for select to authenticated
  using (exists (select 1 from public.payment_requests r where r.id = request_id and r.requester_id = auth.uid()));

-- payment_attempts and processed_provider_events: no client access at all (service_role bypasses RLS).

-- Realtime (optional): lets the app subscribe to status changes of the owner's requests.
do $$ begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.payment_requests;
  end if;
end $$;
