-- Payment business rules. All functions are SECURITY DEFINER with a pinned search_path.
alter default privileges in schema public revoke execute on functions from public, anon, authenticated;

-- Keep the transition tables in sync with Kerko/Domain/PaymentStatus.swift and
-- supabase/functions/_shared/state-machine.ts.

-- ---------------------------------------------------------------------------
-- State machine
-- ---------------------------------------------------------------------------
create function public.kerko_can_transition(p_from public.payment_status, p_to public.payment_status)
returns boolean language sql immutable set search_path = '' as $$
  select case p_from
    when 'created'        then p_to in ('awaiting_payer', 'cancelled', 'expired')
    when 'awaiting_payer' then p_to in ('pending', 'succeeded', 'failed', 'cancelled', 'expired')
    when 'pending'        then p_to in ('succeeded', 'failed')
    when 'failed'         then p_to in ('awaiting_payer', 'cancelled', 'expired')
    when 'succeeded'      then p_to in ('refunded')
    else false
  end
$$;

create function public.kerko_can_attempt_transition(p_from public.attempt_status, p_to public.attempt_status)
returns boolean language sql immutable set search_path = '' as $$
  select case p_from
    when 'awaiting_payer' then p_to in ('pending', 'succeeded', 'failed', 'cancelled', 'expired')
    when 'pending'        then p_to in ('succeeded', 'failed')
    else false
  end
$$;

create function public.kerko_attempt_to_request_status(p_status public.attempt_status)
returns public.payment_status language sql immutable set search_path = '' as $$
  select p_status::text::public.payment_status
$$;

-- ---------------------------------------------------------------------------
-- Internal helpers (not callable by clients)
-- ---------------------------------------------------------------------------
create function public.kerko_log_event(
  p_request_id uuid, p_attempt_id uuid, p_type public.payment_event_type,
  p_from public.payment_status, p_to public.payment_status, p_source text, p_detail text
) returns void language sql security definer set search_path = '' as $$
  insert into public.payment_events (request_id, attempt_id, event_type, from_status, to_status, source, detail)
  values (p_request_id, p_attempt_id, p_type, p_from, p_to, p_source, p_detail);
$$;

-- Expires one overdue request (row must be locked by the caller). A request with a payment already
-- `pending` at the bank is never expired.
create function public.kerko_expire_if_overdue(p_request_id uuid) returns boolean
language plpgsql security definer set search_path = '' as $$
declare
  r public.payment_requests;
begin
  select * into r from public.payment_requests where id = p_request_id;
  if not found or r.status not in ('created', 'awaiting_payer', 'failed') or r.expires_at > now() then
    return false;
  end if;
  if exists (select 1 from public.payment_attempts where request_id = r.id and status = 'pending') then
    return false;
  end if;
  update public.payment_attempts set status = 'expired', updated_at = now()
    where request_id = r.id and status = 'awaiting_payer';
  update public.payment_requests set status = 'expired', updated_at = now() where id = r.id;
  perform public.kerko_log_event(r.id, null, 'request_expired', r.status, 'expired', 'system', 'Request passed its expiry time');
  return true;
end $$;

-- ---------------------------------------------------------------------------
-- Requester API (authenticated)
-- ---------------------------------------------------------------------------
create function public.create_payment_request(
  p_recipient_name text, p_amount_minor integer, p_description text, p_expires_in_days integer
) returns public.payment_requests
language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  v_name text := trim(coalesce(p_recipient_name, ''));
  v_desc text := trim(coalesce(p_description, ''));
  v_alphabet constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  v_ref text;
  v_token text;
  v_row public.payment_requests;
begin
  if v_uid is null then raise exception 'kerko:not_authenticated'; end if;
  if char_length(v_name) not between 1 and 60 then raise exception 'kerko:invalid_input:Enter the name the payer will see.'; end if;
  if char_length(v_desc) > 140 then raise exception 'kerko:invalid_input:Description is limited to 140 characters.'; end if;
  if p_amount_minor is null or p_amount_minor < 50 then raise exception 'kerko:invalid_input:The minimum amount is 0,50 EUR.'; end if;
  if p_amount_minor > 100000 then raise exception 'kerko:invalid_input:The maximum amount in this demo is 1.000 EUR.'; end if;
  if p_expires_in_days is null or p_expires_in_days not in (1, 3, 7, 14, 30) then raise exception 'kerko:invalid_input:Choose a valid expiry.'; end if;

  v_token := translate(encode(extensions.gen_random_bytes(24), 'base64'), '+/=', '-_');
  v_ref := 'KRK-';
  for i in 1..5 loop
    v_ref := v_ref || substr(v_alphabet, 1 + (get_byte(extensions.gen_random_bytes(1), 0) % 32), 1);
  end loop;

  insert into public.payment_requests (requester_id, recipient_name, amount_minor, description, reference, public_token, expires_at)
  values (v_uid, v_name, p_amount_minor, v_desc, v_ref, v_token, now() + make_interval(days => p_expires_in_days))
  returning * into v_row;

  perform public.kerko_log_event(v_row.id, null, 'request_created', null, 'created', 'requester',
                                 format('Request created for %s EUR', to_char(p_amount_minor / 100.0, 'FM999990.00')));
  return v_row;
end $$;

create function public.cancel_payment_request(p_request_id uuid) returns public.payment_requests
language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  v_prev public.payment_status;
  r public.payment_requests;
begin
  if v_uid is null then raise exception 'kerko:not_authenticated'; end if;
  select * into r from public.payment_requests where id = p_request_id and requester_id = v_uid for update;
  if not found then raise exception 'kerko:not_found'; end if;

  perform public.kerko_expire_if_overdue(r.id);
  select * into r from public.payment_requests where id = r.id;

  if not public.kerko_can_transition(r.status, 'cancelled') then
    raise exception 'kerko:not_payable:A % request cannot be cancelled.', r.status;
  end if;
  if exists (select 1 from public.payment_attempts where request_id = r.id and status = 'pending') then
    raise exception 'kerko:not_payable:A bank payment is already in progress and can''t be cancelled.';
  end if;

  update public.payment_attempts set status = 'cancelled', updated_at = now()
    where request_id = r.id and status = 'awaiting_payer';
  v_prev := r.status;
  update public.payment_requests set status = 'cancelled', updated_at = now() where id = r.id returning * into r;
  perform public.kerko_log_event(r.id, null, 'request_cancelled', v_prev, 'cancelled', 'requester', 'Cancelled by requester');
  return r;
end $$;

-- ---------------------------------------------------------------------------
-- Public payer API (anonymous, token scoped, minimal data)
-- ---------------------------------------------------------------------------
create function public.get_public_checkout(p_token text) returns json
language plpgsql security definer set search_path = '' as $$
declare
  r public.payment_requests;
begin
  if p_token is null or char_length(p_token) not between 20 and 64 then return null; end if;
  select * into r from public.payment_requests where public_token = p_token for update;
  if not found then return null; end if;
  perform public.kerko_expire_if_overdue(r.id);
  select * into r from public.payment_requests where id = r.id;
  return json_build_object(
    'recipient_name', r.recipient_name, 'amount_minor', r.amount_minor, 'description', r.description,
    'reference', r.reference, 'status', r.status, 'expires_at', r.expires_at
  );
end $$;

-- ---------------------------------------------------------------------------
-- Payment attempt lifecycle (service_role only; called by Edge Functions)
-- ---------------------------------------------------------------------------

-- Step 1: validate that the token may start a payment and return what the provider needs.
-- If an attempt already exists for this idempotency key it is returned unchanged.
create function public.prepare_payment_attempt(p_token text, p_bank_code text, p_idempotency_key text) returns json
language plpgsql security definer set search_path = '' as $$
declare
  r public.payment_requests;
  a public.payment_attempts;
begin
  if not exists (select 1 from public.supported_banks where code = p_bank_code and is_active) then
    raise exception 'kerko:invalid_input:Choose a bank from the list.';
  end if;
  if p_idempotency_key is null or char_length(p_idempotency_key) not between 1 and 100 then
    raise exception 'kerko:invalid_input:Missing idempotency key.';
  end if;
  select * into r from public.payment_requests where public_token = p_token for update;
  if not found then raise exception 'kerko:not_found'; end if;

  select * into a from public.payment_attempts where request_id = r.id and idempotency_key = p_idempotency_key;
  if found then
    return json_build_object('existing', true, 'attempt_id', a.id, 'provider_reference', a.provider_reference,
                             'bank_code', a.bank_code, 'authorization_url', a.authorization_url);
  end if;

  perform public.kerko_expire_if_overdue(r.id);
  select * into r from public.payment_requests where id = r.id;
  if r.status not in ('created', 'awaiting_payer', 'failed') then
    raise exception 'kerko:not_payable:%', case r.status
      when 'succeeded' then 'This request has already been paid.'
      when 'pending'   then 'A payment for this request is already in progress.'
      when 'cancelled' then 'This request was cancelled by the requester.'
      when 'expired'   then 'This request has expired.'
      else 'This request can''t be paid right now.' end;
  end if;
  return json_build_object('existing', false, 'request_id', r.id, 'amount_minor', r.amount_minor,
                           'reference', r.reference, 'recipient_name', r.recipient_name);
end $$;

-- Step 3: store the provider-accepted session as an attempt and move the request to awaiting_payer.
create function public.record_payment_attempt(
  p_request_id uuid, p_bank_code text, p_provider text, p_provider_reference text,
  p_authorization_url text, p_idempotency_key text
) returns json
language plpgsql security definer set search_path = '' as $$
declare
  r public.payment_requests;
  a public.payment_attempts;
begin
  select * into r from public.payment_requests where id = p_request_id for update;
  if not found then raise exception 'kerko:not_found'; end if;

  select * into a from public.payment_attempts where request_id = r.id and idempotency_key = p_idempotency_key;
  if not found then
    if r.status not in ('created', 'awaiting_payer', 'failed') then
      raise exception 'kerko:not_payable:This request can''t be paid right now.';
    end if;
    update public.payment_attempts set status = 'cancelled', updated_at = now()
      where request_id = r.id and status = 'awaiting_payer';
    insert into public.payment_attempts (request_id, provider, provider_reference, bank_code, amount_minor, authorization_url, idempotency_key)
    values (r.id, p_provider, p_provider_reference, p_bank_code, r.amount_minor, p_authorization_url, p_idempotency_key)
    returning * into a;
    perform public.kerko_log_event(r.id, a.id, 'attempt_created', null, null, 'payer',
                                   format('Payment attempt started with %s via %s', p_bank_code, p_provider));
    if r.status <> 'awaiting_payer' then
      update public.payment_requests set status = 'awaiting_payer', updated_at = now() where id = r.id;
      perform public.kerko_log_event(r.id, a.id, 'status_changed', r.status, 'awaiting_payer', 'system', 'Awaiting payer authorization');
    end if;
  end if;
  return json_build_object('attempt_id', a.id, 'provider_reference', a.provider_reference,
                           'bank_code', a.bank_code, 'authorization_url', a.authorization_url);
end $$;

-- Applies a VERIFIED provider event. The Edge Function must have verified the signature first.
-- Idempotent (duplicate event ids are ignored), order tolerant, and the only path that can mark a request paid.
create function public.apply_provider_event(
  p_provider text, p_event_id text, p_provider_reference text, p_state text,
  p_amount_minor integer, p_currency text, p_payload_hash text, p_occurred_at timestamptz
) returns json
language plpgsql security definer set search_path = '' as $$
declare
  a public.payment_attempts;
  r public.payment_requests;
  v_target public.attempt_status;
  v_next public.payment_status;
  v_prev public.payment_status;
  v_inserted integer;
begin
  select * into a from public.payment_attempts where provider = p_provider and provider_reference = p_provider_reference for update;
  if not found then return json_build_object('outcome', 'unknown_reference'); end if;
  select * into r from public.payment_requests where id = a.request_id for update;

  if exists (select 1 from public.processed_provider_events where provider = p_provider and event_id = p_event_id) then
    perform public.kerko_log_event(r.id, a.id, 'duplicate_event_ignored', null, null, 'provider', format('Duplicate notification %s… ignored', left(p_event_id, 12)));
    return json_build_object('outcome', 'duplicate', 'status', r.status);
  end if;

  if p_amount_minor is distinct from a.amount_minor or p_currency is distinct from 'EUR' then
    perform public.kerko_log_event(r.id, a.id, 'provider_event_rejected', null, null, 'provider',
      format('Amount mismatch: provider reported %s %s, expected %s EUR. Needs reconciliation.', p_amount_minor, p_currency, a.amount_minor));
    return json_build_object('outcome', 'rejected_amount_mismatch', 'status', r.status);
  end if;

  v_target := case p_state
    when 'awaiting_authorization' then 'awaiting_payer' when 'pending' then 'pending'
    when 'succeeded' then 'succeeded' when 'failed' then 'failed' when 'cancelled' then 'cancelled'
    else null end;
  if v_target is null then
    perform public.kerko_log_event(r.id, a.id, 'provider_event_rejected', null, null, 'provider', format('Unknown provider state %s', p_state));
    return json_build_object('outcome', 'rejected_unknown_state', 'status', r.status);
  end if;

  insert into public.processed_provider_events (provider, event_id, payload_hash)
  values (p_provider, p_event_id, p_payload_hash) on conflict do nothing;
  get diagnostics v_inserted = row_count;
  if v_inserted = 0 then
    return json_build_object('outcome', 'duplicate', 'status', r.status);
  end if;

  if a.status = v_target or not public.kerko_can_attempt_transition(a.status, v_target) then
    if a.status in ('cancelled', 'expired') and v_target = 'succeeded' then
      perform public.kerko_log_event(r.id, a.id, 'provider_event_rejected', null, null, 'provider',
        format('Payment reported as succeeded after the attempt was %s. RECONCILIATION REQUIRED.', a.status));
    else
      perform public.kerko_log_event(r.id, a.id, 'duplicate_event_ignored', null, null, 'provider',
        format('Stale notification (%s) ignored; attempt is %s', p_state, a.status));
    end if;
    return json_build_object('outcome', 'ignored_stale', 'status', r.status);
  end if;

  update public.payment_attempts set status = v_target, updated_at = now() where id = a.id;
  perform public.kerko_log_event(r.id, a.id, 'provider_event_accepted', null, null, 'provider', format('Provider notification verified: %s', p_state));

  v_next := public.kerko_attempt_to_request_status(v_target);
  v_prev := r.status;
  if not public.kerko_can_transition(v_prev, v_next) then
    perform public.kerko_log_event(r.id, a.id, 'provider_event_rejected', v_prev, v_next, 'system',
      format('Request is %s; cannot become %s. RECONCILIATION REQUIRED.', v_prev, v_next));
    return json_build_object('outcome', 'ignored_stale', 'status', r.status);
  end if;

  update public.payment_requests
     set status = v_next, updated_at = now(),
         paid_at = case when v_next = 'succeeded' then coalesce(p_occurred_at, now()) else paid_at end
   where id = r.id;
  perform public.kerko_log_event(r.id, a.id, 'status_changed', v_prev, v_next, 'provider', format('Request is now %s', v_next));
  return json_build_object('outcome', 'applied', 'status', v_next);
end $$;

-- Periodic sweep (schedule with pg_cron or a Supabase scheduled function; reads also expire lazily).
create function public.expire_overdue_requests() returns integer
language plpgsql security definer set search_path = '' as $$
declare
  v_count integer := 0;
  v_id uuid;
begin
  for v_id in select id from public.payment_requests
              where status in ('created', 'awaiting_payer', 'failed') and expires_at <= now()
              for update skip locked loop
    if public.kerko_expire_if_overdue(v_id) then v_count := v_count + 1; end if;
  end loop;
  return v_count;
end $$;

-- ---------------------------------------------------------------------------
-- Function privileges: nothing is callable unless granted below.
-- ---------------------------------------------------------------------------
revoke all on all functions in schema public from public, anon, authenticated;
grant execute on function public.create_payment_request(text, integer, text, integer) to authenticated;
grant execute on function public.cancel_payment_request(uuid) to authenticated;
grant execute on function public.get_public_checkout(text) to anon, authenticated;

-- service_role only (everything else stays revoked from public/anon/authenticated):
grant execute on function public.prepare_payment_attempt(text, text, text) to service_role;
grant execute on function public.record_payment_attempt(uuid, text, text, text, text, text) to service_role;
grant execute on function public.apply_provider_event(text, text, text, text, integer, text, text, timestamptz) to service_role;
grant execute on function public.expire_overdue_requests() to service_role;
