-- Database tests for the personal view links of people added by name.
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/member_links.test.sql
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
  g json; gid uuid; d json; m_alex uuid; m_john uuid; m_kingi uuid; tok text; tok2 text; v json;
begin
  set local role authenticated;
  perform pg_temp.as_user(alex);
  g := public.group_create('Weekend'); gid := (g ->> 'id')::uuid;
  m_alex := (public.group_detail(gid) ->> 'my_member_id')::uuid;
  perform pg_temp.as_user(john); perform public.group_join(g ->> 'invite_token');
  m_john := (public.group_detail(gid) ->> 'my_member_id')::uuid;
  perform pg_temp.as_user(alex);
  perform public.group_add_guest(gid, 'Kingi');
  select (x ->> 'id')::uuid into m_kingi from json_array_elements(public.group_detail(gid) -> 'members') x where x ->> 'display_name' = 'Kingi';
  perform public.group_add_expense(gid, 'Dinner', '', 'food', 9000, m_alex, 'equal',
          json_build_object(m_alex::text, 3000, m_john::text, 3000, m_kingi::text, 3000)::jsonb, now());

  -- link: stable, only for guests, members only
  tok := public.group_member_link(gid, m_kingi);
  assert char_length(tok) >= 20, 'token is long';
  assert public.group_member_link(gid, m_kingi) = tok, 'same link every time';
  begin perform public.group_member_link(gid, m_john); assert false; exception when others then assert sqlerrm like 'kerko:invalid_input%', sqlerrm; end;
  perform pg_temp.as_user(john);
  assert public.group_member_link(gid, m_kingi) = tok, 'any member can fetch it';
  perform pg_temp.as_user(eve);
  begin perform public.group_member_link(gid, m_kingi); assert false; exception when others then assert sqlerrm = 'kerko:not_found', sqlerrm; end;

  -- the public page: anyone with the token, only their own numbers
  set local role anon;
  v := public.public_member_view(tok);
  assert v ->> 'member_name' = 'Kingi' and v ->> 'group_name' = 'Weekend', 'names';
  assert (v ->> 'net_minor')::int = -3000, 'owes 30,00';
  assert json_array_length(v -> 'expenses') = 1 and (v -> 'expenses' -> 0 ->> 'share_minor')::int = 3000, 'share listed';
  assert v ->> 'owner_name' = 'Alex', 'who to ask';
  assert v::text not like '%John%', 'other members are not exposed';
  assert public.public_member_view('nope') is null, 'short token';
  assert public.public_member_view(repeat('x', 32)) is null, 'unknown token';
  begin perform public.group_member_link(gid, m_kingi); assert false; exception when insufficient_privilege then null; end;
  set local role authenticated;

  -- removed people lose the page
  perform pg_temp.as_user(alex);
  perform public.group_record_settlement(gid, m_kingi, m_alex, 3000, '');
  set local role anon;
  assert (public.public_member_view(tok) ->> 'net_minor')::int = 0, 'settled shows 0';
  set local role authenticated;
  perform pg_temp.as_user(alex);
  perform public.group_remove_member(gid, m_kingi);
  set local role anon;
  assert public.public_member_view(tok) is null, 'removed person has no page';
  raise notice 'member link checks passed';
end $$;
rollback;
