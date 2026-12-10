-- Database tests for receipt attachments (payment requests and group expenses).
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/receipts.test.sql
begin;

create function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', p_uid::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid)::text, true);
end $$;

insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-0000-0000-0000000000a1', 'alex@example.com', '{"display_name":"Alex"}'),
  ('00000000-0000-0000-0000-0000000000b2', 'john@example.com', '{"display_name":"John"}'),
  ('00000000-0000-0000-0000-0000000000d4', 'eve@example.com',  '{"display_name":"Eve"}');

do $$
declare
  alex constant uuid := '00000000-0000-0000-0000-0000000000a1';
  john constant uuid := '00000000-0000-0000-0000-0000000000b2';
  eve  constant uuid := '00000000-0000-0000-0000-0000000000d4';
  p_alex constant text := '00000000-0000-0000-0000-0000000000a1/abcdefgh12345678.jpg';
  r public.payment_requests; tok text; c json; g json; gid uuid; d json; m_alex uuid; m_john uuid; ex uuid;
begin
  set local role authenticated;

  -- ===== payment request =====
  perform pg_temp.as_user(alex);
  r := public.create_payment_request('Alex', 1000, 'Dinner', 7);
  tok := r.public_token;
  c := public.get_public_checkout(tok);
  assert (c ->> 'has_receipt')::boolean = false, 'no receipt yet';
  begin perform public.attach_request_receipt(r.id, '00000000-0000-0000-0000-0000000000d4/abcdefgh12345678.jpg'); assert false; exception when others then assert sqlerrm like 'kerko:invalid_input%', 'other user path: ' || sqlerrm; end;
  begin perform public.attach_request_receipt(r.id, p_alex || '/../x.jpg'); assert false; exception when others then assert sqlerrm like 'kerko:invalid_input%', sqlerrm; end;
  begin perform public.attach_request_receipt(r.id, '00000000-0000-0000-0000-0000000000a1/x.png'); assert false; exception when others then assert sqlerrm like 'kerko:invalid_input%', sqlerrm; end;
  perform public.attach_request_receipt(r.id, p_alex);
  assert (public.get_public_checkout(tok) ->> 'has_receipt')::boolean, 'receipt visible as a flag';
  assert (public.get_public_checkout(tok)::jsonb ? 'receipt_path') = false, 'path itself is never public';
  -- only the owner can attach
  perform pg_temp.as_user(eve);
  begin perform public.attach_request_receipt(r.id, '00000000-0000-0000-0000-0000000000d4/abcdefgh12345678.jpg'); assert false; exception when others then assert sqlerrm = 'kerko:not_found', sqlerrm; end;
  -- clients cannot read the path lookup meant for the Edge Function
  begin perform public.public_receipt_path(tok); assert false; exception when insufficient_privilege then null; end;
  set local role anon;
  begin perform public.attach_request_receipt(r.id, p_alex); assert false; exception when insufficient_privilege then null; end;
  set local role authenticated;
  -- owner can remove it
  perform pg_temp.as_user(alex);
  perform public.attach_request_receipt(r.id, null);
  assert (public.get_public_checkout(tok) ->> 'has_receipt')::boolean = false, 'removed';

  -- ===== group expense =====
  g := public.group_create('Trip'); gid := (g ->> 'id')::uuid;
  d := public.group_detail(gid); m_alex := (d ->> 'my_member_id')::uuid;
  perform pg_temp.as_user(john); perform public.group_join(g ->> 'invite_token');
  m_john := (public.group_detail(gid) ->> 'my_member_id')::uuid;
  perform pg_temp.as_user(alex);
  ex := public.group_add_expense(gid, 'Fuel', '', 'transport', 4000, m_alex, 'equal',
          json_build_object(m_alex::text, 2000, m_john::text, 2000)::jsonb, now());
  perform public.attach_expense_receipt(ex, p_alex);
  d := public.group_detail(gid);
  assert d -> 'expenses' -> 0 ->> 'receipt_path' = p_alex, 'members see the path';
  -- John did not add it and is a plain member: cannot change it
  perform pg_temp.as_user(john);
  begin perform public.attach_expense_receipt(ex, '00000000-0000-0000-0000-0000000000b2/abcdefgh12345678.jpg'); assert false; exception when others then assert sqlerrm like 'kerko:forbidden%', sqlerrm; end;
  assert public.group_detail(gid) -> 'expenses' -> 0 ->> 'receipt_path' = p_alex, 'john can read it';
  -- outsider
  perform pg_temp.as_user(eve);
  begin perform public.attach_expense_receipt(ex, '00000000-0000-0000-0000-0000000000d4/abcdefgh12345678.jpg'); assert false; exception when others then assert sqlerrm = 'kerko:not_found', sqlerrm; end;
  -- creator can remove; archived group is read-only
  perform pg_temp.as_user(alex);
  perform public.attach_expense_receipt(ex, null);
  perform public.attach_expense_receipt(ex, p_alex);
  perform public.group_archive(gid, true);
  begin perform public.attach_expense_receipt(ex, null); assert false; exception when others then assert sqlerrm like 'kerko:conflict%', sqlerrm; end;
end $$;

rollback;
select 'receipts tests passed' as result;
