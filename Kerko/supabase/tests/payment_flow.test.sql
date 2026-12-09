-- Database tests for RLS and the payment functions.
-- Run against a database that has the migrations applied and Supabase-style roles:
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/payment_flow.test.sql
-- Everything runs in one transaction that is rolled back, so it leaves no data behind.
-- Requires the ability to `set role` and to insert into auth.users (true for the postgres/superuser role).

begin;

-- Helper: run as a given role / user the way PostgREST does.
create function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', p_uid::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid)::text, true);
end $$;

-- Two users (the on_auth_user_created trigger creates their profiles).
insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-0000-0000-00000000000a', 'alice@example.com', '{"display_name":"Alice"}'),
  ('00000000-0000-0000-0000-00000000000b', 'bob@example.com',   '{"display_name":"Bob"}');

do $$
declare
  alice constant uuid := '00000000-0000-0000-0000-00000000000a';
  bob   constant uuid := '00000000-0000-0000-0000-00000000000b';
  r public.payment_requests;
  prep json; rec json; res json;
  n integer;
  tok text;
begin
  assert (select count(*) from public.profiles) = 2, 'profiles are created by trigger';

  -- ===== Alice creates a request as `authenticated` =====
  set local role authenticated;
  perform pg_temp.as_user(alice);
  r := public.create_payment_request('Alice', 2500, 'Dinner', 7);
  assert r.status = 'created' and r.amount_minor = 2500 and r.requester_id = alice, 'request created by alice';
  assert char_length(r.public_token) = 32, 'token is 32 chars';
  assert r.reference ~ '^KRK-[A-Z2-9]{5}$', 'reference format';
  tok := r.public_token;

  -- Validation
  begin perform public.create_payment_request('Alice', 10, '', 7); assert false, 'too small'; exception when others then assert sqlerrm like 'kerko:invalid_input%', sqlerrm; end;
  begin perform public.create_payment_request('Alice', 100001, '', 7); assert false, 'too big'; exception when others then assert sqlerrm like 'kerko:invalid_input%', sqlerrm; end;
  begin perform public.create_payment_request(' ', 500, '', 7); assert false, 'blank name'; exception when others then assert sqlerrm like 'kerko:invalid_input%', sqlerrm; end;
  begin perform public.create_payment_request('A', 500, '', 5); assert false, 'bad expiry'; exception when others then assert sqlerrm like 'kerko:invalid_input%', sqlerrm; end;

  -- ===== RLS isolation =====
  assert (select count(*) from public.payment_requests) = 1, 'alice sees her request';
  assert (select count(*) from public.payment_events) = 1, 'alice sees her events';
  perform pg_temp.as_user(bob);
  assert (select count(*) from public.payment_requests) = 0, 'bob cannot see alice requests';
  assert (select count(*) from public.payment_events) = 0, 'bob cannot see alice events';
  assert (select count(*) from public.profiles) = 1, 'bob sees only his own profile';
  begin perform public.cancel_payment_request(r.id); assert false, 'bob cancels alice request'; exception when others then assert sqlerrm = 'kerko:not_found', sqlerrm; end;

  -- Clients cannot write directly or change status.
  perform pg_temp.as_user(alice);
  begin update public.payment_requests set status = 'succeeded' where id = r.id; assert false, 'direct update'; exception when insufficient_privilege then null; end;
  begin insert into public.payment_requests (requester_id, recipient_name, amount_minor, reference, public_token, expires_at)
        values (alice, 'x', 500, 'KRK-AAAAA', repeat('a', 32), now() + interval '1 day'); assert false, 'direct insert'; exception when insufficient_privilege then null; end;
  begin delete from public.payment_events; assert false, 'delete events'; exception when insufficient_privilege then null; end;
  begin perform public.apply_provider_event('mock', 'e', 'x', 'succeeded', 1, 'EUR', 'h', now()); assert false, 'client calls apply'; exception when insufficient_privilege then null; end;
  begin perform public.prepare_payment_attempt(tok, 'DEMO_RUGOVA', 'k'); assert false, 'client calls prepare'; exception when insufficient_privilege then null; end;
  begin perform public.kerko_log_event(r.id, null, 'status_changed', null, null, 'system', 'forged'); assert false, 'client logs event'; exception when insufficient_privilege then null; end;
  begin perform 1 from public.payment_attempts; assert false, 'attempts readable'; exception when insufficient_privilege then null; end;
  begin perform 1 from public.processed_provider_events; assert false, 'processed events readable'; exception when insufficient_privilege then null; end;
  begin update public.profiles set email = 'evil@example.com' where id = alice; assert false, 'profile email update'; exception when insufficient_privilege then null; end;
  update public.profiles set display_name = 'Alice K' where id = alice;
  assert (select display_name from public.profiles where id = alice) = 'Alice K', 'display name updatable';

  -- ===== Anonymous payer =====
  reset role; set local role anon;
  assert (select count(*) from public.supported_banks) = 3, 'anon sees banks';
  begin perform 1 from public.payment_requests; assert false, 'anon reads requests'; exception when insufficient_privilege then null; end;
  res := public.get_public_checkout(tok);
  assert (res ->> 'recipient_name') = 'Alice' and (res ->> 'amount_minor')::int = 2500 and (res ->> 'status') = 'created', 'public checkout';
  assert not (res::jsonb ? 'requester_id') and not (res::jsonb ? 'public_token'), 'public checkout leaks nothing extra';
  assert public.get_public_checkout('not-a-token') is null and public.get_public_checkout(repeat('z', 32)) is null, 'unknown tokens';
  begin perform public.prepare_payment_attempt(tok, 'DEMO_RUGOVA', 'k'); assert false, 'anon prepare'; exception when insufficient_privilege then null; end;

  -- ===== Backend (service_role): initiate, idempotency =====
  reset role; set local role service_role;
  prep := public.prepare_payment_attempt(tok, 'DEMO_RUGOVA', 'key-1');
  assert (prep ->> 'existing')::boolean = false and (prep ->> 'amount_minor')::int = 2500, 'prepare';
  rec := public.record_payment_attempt((prep ->> 'request_id')::uuid, 'DEMO_RUGOVA', 'mock', 'mock_ref_1', 'kerko-mock://bank/DEMO_RUGOVA/mock_ref_1', 'key-1');
  assert (rec ->> 'provider_reference') = 'mock_ref_1', 'attempt recorded';
  prep := public.prepare_payment_attempt(tok, 'DEMO_RUGOVA', 'key-1');
  assert (prep ->> 'existing')::boolean, 'same key returns existing attempt';
  rec := public.record_payment_attempt(r.id, 'DEMO_RUGOVA', 'mock', 'mock_ref_1', 'kerko-mock://x', 'key-1');
  assert (select count(*) from public.payment_attempts) = 1, 'no duplicate attempts';
  assert (select status from public.payment_requests where id = r.id) = 'awaiting_payer', 'request awaiting payer';
  begin perform public.prepare_payment_attempt(tok, 'NOT_A_BANK', 'key-x'); assert false, 'bad bank'; exception when others then assert sqlerrm like 'kerko:invalid_input%', sqlerrm; end;

  -- ===== Provider events =====
  res := public.apply_provider_event('mock', 'evt-0', 'unknown_ref', 'succeeded', 2500, 'EUR', 'h', now());
  assert (res ->> 'outcome') = 'unknown_reference', 'unknown reference';
  res := public.apply_provider_event('mock', 'evt-bad', 'mock_ref_1', 'succeeded', 1, 'EUR', 'h', now());
  assert (res ->> 'outcome') = 'rejected_amount_mismatch', 'amount mismatch rejected';
  assert (select status from public.payment_requests where id = r.id) = 'awaiting_payer', 'mismatch changes nothing';
  res := public.apply_provider_event('mock', 'evt-1', 'mock_ref_1', 'pending', 2500, 'EUR', 'h', now());
  assert (res ->> 'outcome') = 'applied' and (res ->> 'status') = 'pending', 'pending applied';
  begin perform public.cancel_payment_request(r.id); exception when others then null; end;
  res := public.apply_provider_event('mock', 'evt-2', 'mock_ref_1', 'succeeded', 2500, 'EUR', 'h', now());
  assert (res ->> 'outcome') = 'applied' and (res ->> 'status') = 'succeeded', 'succeeded applied';
  res := public.apply_provider_event('mock', 'evt-2', 'mock_ref_1', 'succeeded', 2500, 'EUR', 'h', now());
  assert (res ->> 'outcome') = 'duplicate', 'duplicate ignored';
  res := public.apply_provider_event('mock', 'evt-3', 'mock_ref_1', 'pending', 2500, 'EUR', 'h', now());
  assert (res ->> 'outcome') = 'ignored_stale', 'stale ignored';
  res := public.apply_provider_event('mock', 'evt-4', 'mock_ref_1', 'failed', 2500, 'EUR', 'h', now());
  assert (res ->> 'outcome') = 'ignored_stale', 'success is never undone by a later failure';
  select count(*) into n from public.payment_events where request_id = r.id and event_type = 'status_changed' and to_status = 'succeeded';
  assert n = 1, 'exactly one succeeded transition';
  assert (select paid_at is not null from public.payment_requests where id = r.id), 'paid_at set';

  begin perform public.prepare_payment_attempt(tok, 'DEMO_RUGOVA', 'key-2'); assert false, 'paid request payable'; exception when others then assert sqlerrm like 'kerko:not_payable%', sqlerrm; end;

  -- Append-only audit trail (even for service_role).
  begin update public.payment_events set detail = 'tampered'; assert false, 'update events'; exception when others then assert sqlerrm like '%append-only%', sqlerrm; end;
  begin delete from public.payment_events; assert false, 'delete events'; exception when others then assert sqlerrm like '%append-only%', sqlerrm; end;

  -- ===== Failure + retry, cancel, expiry =====
  reset role; set local role authenticated; perform pg_temp.as_user(alice);
  r := public.create_payment_request('Alice', 1000, '', 1);
  tok := r.public_token;
  reset role; set local role service_role;
  prep := public.prepare_payment_attempt(tok, 'DEMO_SHARRI', 'k-a');
  perform public.record_payment_attempt(r.id, 'DEMO_SHARRI', 'mock', 'mock_ref_2', 'u', 'k-a');
  res := public.apply_provider_event('mock', 'evt-f', 'mock_ref_2', 'failed', 1000, 'EUR', 'h', now());
  assert (res ->> 'status') = 'failed', 'failed';
  prep := public.prepare_payment_attempt(tok, 'DEMO_SHARRI', 'k-b');
  perform public.record_payment_attempt(r.id, 'DEMO_SHARRI', 'mock', 'mock_ref_3', 'u', 'k-b');
  assert (select status from public.payment_requests where id = r.id) = 'awaiting_payer', 'retry after failure';

  -- Late success after cancellation requires reconciliation and does not revive the request.
  reset role; set local role authenticated; perform pg_temp.as_user(alice);
  r := public.cancel_payment_request(r.id);
  assert r.status = 'cancelled', 'cancelled';
  reset role; set local role service_role;
  res := public.apply_provider_event('mock', 'evt-late', 'mock_ref_3', 'succeeded', 1000, 'EUR', 'h', now());
  assert (res ->> 'outcome') = 'ignored_stale' and (select status from public.payment_requests where id = r.id) = 'cancelled', 'late success ignored';
  assert exists (select 1 from public.payment_events where request_id = r.id and detail like '%RECONCILIATION REQUIRED%'), 'reconciliation flagged';
  begin perform public.prepare_payment_attempt(tok, 'DEMO_SHARRI', 'k-c'); assert false, 'cancelled payable'; exception when others then assert sqlerrm like 'kerko:not_payable%', sqlerrm; end;

  -- Expiry (move the clock by editing expires_at as the table owner).
  reset role;
  set local role authenticated; perform pg_temp.as_user(alice);
  r := public.create_payment_request('Alice', 700, '', 1);
  reset role;
  alter table public.payment_requests disable trigger all;
  update public.payment_requests set expires_at = now() - interval '1 minute', created_at = now() - interval '2 days' where id = r.id;
  alter table public.payment_requests enable trigger all;
  set local role anon;
  res := public.get_public_checkout(r.public_token);
  assert (res ->> 'status') = 'expired', 'expired lazily on read';
  reset role; set local role service_role;
  begin perform public.prepare_payment_attempt(r.public_token, 'DEMO_SHARRI', 'k-d'); assert false, 'expired payable'; exception when others then assert sqlerrm like 'kerko:not_payable%', sqlerrm; end;

  reset role;
  raise notice 'ALL DATABASE TESTS PASSED';
end $$;

rollback;
