-- Receipts: an optional photo on a payment request or a group expense.
-- The photo lives in a PRIVATE Storage bucket. This file only stores its path and decides who may attach/read it.
--  * requester: attaches to their own request; the payer sees it only through the `receipt-url` Edge Function (token-scoped, 2-minute link).
--  * group expense: any member who created it (or an admin) attaches; every active member of the group may read it.
-- Photos are people's own uploads. Kerko does not verify them.

alter table public.payment_requests add column receipt_path text check (receipt_path is null or char_length(receipt_path) <= 120);
alter table public.group_expenses   add column receipt_path text check (receipt_path is null or char_length(receipt_path) <= 120);

-- A path is valid only as "<my user id>/<file>.jpg" so nobody can point a record at another user's file.
create function public.kerko_receipt_path_ok(p_path text) returns boolean
language sql stable set search_path = '' as $$
  select p_path ~ ('^' || auth.uid()::text || '/[A-Za-z0-9_-]{8,64}[.]jpg$')
$$;

create function public.attach_request_receipt(p_request uuid, p_path text) returns void
language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'kerko:not_authenticated'; end if;
  if p_path is not null and not public.kerko_receipt_path_ok(p_path) then raise exception 'kerko:invalid_input:Invalid photo.'; end if;
  update public.payment_requests set receipt_path = p_path where id = p_request and requester_id = v_uid;
  if not found then raise exception 'kerko:not_found'; end if;
end $$;

create function public.attach_expense_receipt(p_expense uuid, p_path text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  ex public.group_expenses;
  me public.group_members;
begin
  if auth.uid() is null then raise exception 'kerko:not_authenticated'; end if;
  select * into ex from public.group_expenses where id = p_expense and not is_deleted;
  if ex.id is null then raise exception 'kerko:not_found'; end if;
  me := public.kerko_group_me(ex.group_id, true);  -- member of an active (not archived) group, else not_found/conflict
  if ex.created_by <> me.id and me.role = 'member' then raise exception 'kerko:forbidden:Only the person who added it or an admin can change the photo.'; end if;
  if p_path is not null and not public.kerko_receipt_path_ok(p_path) then raise exception 'kerko:invalid_input:Invalid photo.'; end if;
  update public.group_expenses set receipt_path = p_path where id = p_expense;
end $$;

-- Used by the storage read policy: active members of the expense's group may read its photo.
create function public.kerko_can_read_receipt(p_name text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.group_expenses e
    join public.group_members m on m.group_id = e.group_id
    where e.receipt_path = p_name and m.user_id = auth.uid() and not m.is_removed)
$$;

-- Edge Function (service role) asks for the photo of the request behind a payer token.
create function public.public_receipt_path(p_token text) returns text
language sql stable security definer set search_path = '' as $$
  select receipt_path from public.payment_requests
  where public_token = p_token and status <> 'cancelled'
$$;

create or replace function public.get_public_checkout(p_token text) returns json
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
    'reference', r.reference, 'status', r.status, 'expires_at', r.expires_at, 'has_receipt', r.receipt_path is not null
  );
end $$;

create or replace function public.group_detail(p_group uuid) returns json
language plpgsql security definer set search_path = '' as $$
declare
  me public.group_members := public.kerko_group_me(p_group, false);
  g public.expense_groups;
begin
  select * into g from public.expense_groups where id = p_group;
  return json_build_object(
    'group', public.kerko_group_json(g),
    'my_member_id', me.id, 'my_role', me.role,
    'members', coalesce((select json_agg(json_build_object('id', x.id, 'group_id', x.group_id, 'user_id', x.user_id, 'display_name', x.display_name,
                          'role', x.role, 'joined_at', x.joined_at, 'is_removed', x.is_removed) order by x.joined_at) from public.group_members x where x.group_id = p_group), '[]'::json),
    'expenses', coalesce((select json_agg(json_build_object('id', e.id, 'group_id', e.group_id, 'title', e.title, 'note', e.note, 'category', e.category,
                          'total_minor', e.total_minor, 'paid_by', e.paid_by, 'split_method', e.split_method, 'shares', e.shares,
                          'created_by', e.created_by, 'expense_date', e.expense_date, 'created_at', e.created_at, 'receipt_path', e.receipt_path)
                          order by e.expense_date desc, e.created_at desc) from public.group_expenses e where e.group_id = p_group and not e.is_deleted), '[]'::json),
    'settlements', coalesce((select json_agg(json_build_object('id', s.id, 'group_id', s.group_id, 'from_member', s.from_member, 'to_member', s.to_member,
                          'amount_minor', s.amount_minor, 'note', s.note, 'status', s.status, 'created_by', s.created_by,
                          'created_at', s.created_at, 'resolved_at', s.resolved_at) order by s.created_at desc) from public.group_settlements s where s.group_id = p_group), '[]'::json),
    'events', coalesce((select json_agg(json_build_object('id', v.id, 'group_id', v.group_id, 'type', v.type, 'actor_member_id', v.actor_member_id,
                          'detail', v.detail, 'args', v.args, 'created_at', v.created_at) order by v.created_at desc) from public.group_events v where v.group_id = p_group), '[]'::json)
  );
end $$;

-- New functions are executable by PUBLIC by default: close them first, then open only what is needed.
revoke all on function public.kerko_receipt_path_ok(text), public.attach_request_receipt(uuid, text), public.attach_expense_receipt(uuid, text),
  public.kerko_can_read_receipt(text), public.public_receipt_path(text) from public, anon, authenticated;
grant execute on function public.attach_request_receipt(uuid, text) to authenticated;
grant execute on function public.attach_expense_receipt(uuid, text) to authenticated;
grant execute on function public.kerko_receipt_path_ok(text) to authenticated;
grant execute on function public.kerko_can_read_receipt(text) to authenticated;
grant execute on function public.public_receipt_path(text) to service_role;

-- Storage (hosted Supabase only; skipped where there is no storage schema, e.g. the throwaway test database).
do $storage$
begin
  if to_regnamespace('storage') is null then return; end if;
  insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
  values ('receipts', 'receipts', false, 2097152, array['image/jpeg'])
  on conflict (id) do update set public = false, file_size_limit = 2097152, allowed_mime_types = array['image/jpeg'];
  execute $p$create policy receipts_insert on storage.objects for insert to authenticated
    with check (bucket_id = 'receipts' and (storage.foldername(name))[1] = auth.uid()::text)$p$;
  execute $p$create policy receipts_select on storage.objects for select to authenticated
    using (bucket_id = 'receipts' and ((storage.foldername(name))[1] = auth.uid()::text or public.kerko_can_read_receipt(name)))$p$;
  execute $p$create policy receipts_delete on storage.objects for delete to authenticated
    using (bucket_id = 'receipts' and (storage.foldername(name))[1] = auth.uid()::text)$p$;
end
$storage$;
