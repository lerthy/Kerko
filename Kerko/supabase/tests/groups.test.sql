-- Database tests for groups, expenses and settlements (server twin of GroupEngine).
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/groups.test.sql
-- One transaction, rolled back at the end.
begin;

create function pg_temp.as_user(p_uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', p_uid::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid)::text, true);
end $$;

-- Internal helpers are closed to clients, so the test reads balances through a superuser-owned wrapper.
create function pg_temp.net(p_group uuid, p_member uuid) returns bigint language sql security definer as $$
  select net from public.kerko_group_balances(p_group) where member_id = p_member $$;
create function pg_temp.nonzero(p_group uuid) returns bigint language sql security definer as $$
  select count(*) from public.kerko_group_balances(p_group) where net <> 0 $$;

create function pg_temp.sstatus(p_id uuid) returns text language sql security definer as $$
  select status from public.group_settlements where id = p_id $$;

insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-0000-0000-0000000000a1', 'alex@example.com', '{"display_name":"Alex"}'),
  ('00000000-0000-0000-0000-0000000000b2', 'john@example.com', '{"display_name":"John"}'),
  ('00000000-0000-0000-0000-0000000000c3', 'sara@example.com', '{"display_name":"Sara"}'),
  ('00000000-0000-0000-0000-0000000000d4', 'eve@example.com',  '{"display_name":"Eve"}');

do $$
declare
  alex constant uuid := '00000000-0000-0000-0000-0000000000a1';
  john constant uuid := '00000000-0000-0000-0000-0000000000b2';
  sara constant uuid := '00000000-0000-0000-0000-0000000000c3';
  eve  constant uuid := '00000000-0000-0000-0000-0000000000d4';
  g json; gid uuid; tok text; d json;
  m_alex uuid; m_john uuid; m_sara uuid; m_guest uuid;
  e1 uuid; e2 uuid; s1 uuid; s2 uuid;
  net_a bigint; net_j bigint; net_s bigint;
begin
  set local role authenticated;

  -- ===== create, validation =====
  perform pg_temp.as_user(alex);
  begin perform public.group_create('  '); assert false; exception when others then assert sqlerrm like 'kerko:invalid_input%', sqlerrm; end;
  begin perform public.group_create(repeat('x', 51)); assert false; exception when others then assert sqlerrm like 'kerko:invalid_input%', sqlerrm; end;
  g := public.group_create('Trip');
  gid := (g ->> 'id')::uuid; tok := g ->> 'invite_token';
  assert char_length(tok) = 32, 'invite token is 32 chars';
  d := public.group_detail(gid);
  assert d ->> 'my_role' = 'owner', 'creator is owner';
  m_alex := (d ->> 'my_member_id')::uuid;
  assert json_array_length(d -> 'events') = 1, 'creation is logged';

  -- ===== isolation: outsiders see nothing =====
  perform pg_temp.as_user(eve);
  begin perform public.group_detail(gid); assert false; exception when others then assert sqlerrm = 'kerko:not_found', sqlerrm; end;
  assert json_array_length(public.group_list()) = 0, 'eve has no groups';
  begin perform public.group_add_expense(gid, 'x', '', 'food', 100, m_alex, 'equal', json_build_object(m_alex::text, 100)::jsonb, now()); assert false; exception when others then assert sqlerrm = 'kerko:not_found', sqlerrm; end;
  begin perform public.group_join('short'); assert false; exception when others then assert sqlerrm = 'kerko:not_found', sqlerrm; end;
  -- tables are closed to clients
  begin perform count(*) from public.group_members; assert false; exception when insufficient_privilege then null; end;
  begin insert into public.expense_groups (name, owner_user_id, invite_token) values ('x', eve, repeat('a', 32)); assert false; exception when insufficient_privilege then null; end;
  -- anonymous users cannot call anything
  set local role anon;
  begin perform public.group_list(); assert false; exception when insufficient_privilege then null; end;
  begin perform public.group_join(tok); assert false; exception when insufficient_privilege then null; end;
  set local role authenticated;

  -- ===== join via invite link =====
  perform pg_temp.as_user(john);
  perform public.group_join(tok);
  perform public.group_join(tok); -- idempotent
  perform pg_temp.as_user(sara);
  perform public.group_join(tok);
  d := public.group_detail(gid);
  assert d ->> 'my_role' = 'member', 'joiner is member';
  m_sara := (d ->> 'my_member_id')::uuid;
  assert (select count(*) from json_array_elements(d -> 'members')) = 3, 'three members';
  select (x ->> 'id')::uuid into m_john from json_array_elements(d -> 'members') x where x ->> 'display_name' = 'John';

  -- ===== guests: admins only =====
  begin perform public.group_add_guest(gid, 'Mira'); assert false; exception when others then assert sqlerrm like 'kerko:forbidden%', sqlerrm; end;
  perform pg_temp.as_user(alex);
  perform public.group_add_guest(gid, 'Mira');
  begin perform public.group_add_guest(gid, 'mira'); assert false; exception when others then assert sqlerrm like 'kerko:conflict%', sqlerrm; end;
  select (x ->> 'id')::uuid into m_guest from json_array_elements(public.group_detail(gid) -> 'members') x where x ->> 'display_name' = 'Mira';
  assert (select x ->> 'user_id' from json_array_elements(public.group_detail(gid) -> 'members') x where x ->> 'display_name' = 'Mira') is null, 'guest has no account';

  -- ===== expenses: spec example. Alex pays 60, John 30, three people share 30 each =====
  e1 := public.group_add_expense(gid, 'Hotel', '', 'stay', 6000, m_alex, 'equal',
        jsonb_build_object(m_alex::text, 2000, m_john::text, 2000, m_sara::text, 2000), now());
  perform pg_temp.as_user(john);
  e2 := public.group_add_expense(gid, 'Dinner', 'nice', 'food', 3000, m_john, 'equal',
        jsonb_build_object(m_alex::text, 1000, m_john::text, 1000, m_sara::text, 1000), now());
  net_a := pg_temp.net(gid, m_alex);
  net_j := pg_temp.net(gid, m_john);
  net_s := pg_temp.net(gid, m_sara);
  assert net_a = 3000 and net_j = 0 and net_s = -3000 and net_a + net_j + net_s = 0, format('balances %s %s %s', net_a, net_j, net_s);

  -- validation
  begin perform public.group_add_expense(gid, 'Bad', '', 'food', 1000, m_john, 'amounts', jsonb_build_object(m_john::text, 900), now()); assert false, 'sum'; exception when others then assert sqlerrm like 'kerko:invalid_input%add up%', sqlerrm; end;
  begin perform public.group_add_expense(gid, 'Bad', '', 'food', 1000, m_john, 'equal', jsonb_build_object(m_john::text, 700, m_sara::text, 300), now()); assert false, 'unequal equal'; exception when others then assert sqlerrm like 'kerko:invalid_input%', sqlerrm; end;
  begin perform public.group_add_expense(gid, 'Bad', '', 'food', 1000, m_john, 'amounts', jsonb_build_object(gen_random_uuid()::text, 1000), now()); assert false, 'stranger'; exception when others then assert sqlerrm like 'kerko:invalid_input%', sqlerrm; end;
  begin perform public.group_add_expense(gid, 'Bad', '', 'food', 1000, gen_random_uuid(), 'amounts', jsonb_build_object(m_john::text, 1000), now()); assert false, 'payer'; exception when others then assert sqlerrm like 'kerko:invalid_input%', sqlerrm; end;
  begin perform public.group_add_expense(gid, 'Bad', '', 'food', 0, m_john, 'amounts', jsonb_build_object(m_john::text, 1), now()); assert false, 'zero'; exception when others then assert sqlerrm like 'kerko:invalid_input%', sqlerrm; end;
  begin perform public.group_add_expense(gid, 'Bad', '', 'food', 1000001, m_john, 'amounts', jsonb_build_object(m_john::text, 1000001), now()); assert false, 'too big'; exception when others then assert sqlerrm like 'kerko:invalid_input%', sqlerrm; end;
  begin perform public.group_add_expense(gid, ' ', '', 'food', 1000, m_john, 'amounts', jsonb_build_object(m_john::text, 1000), now()); assert false, 'title'; exception when others then assert sqlerrm like 'kerko:invalid_input%', sqlerrm; end;
  begin perform public.group_add_expense(gid, 'Bad', '', 'nope', 1000, m_john, 'amounts', jsonb_build_object(m_john::text, 1000), now()); assert false, 'category'; exception when others then assert sqlerrm like 'kerko:invalid_input%', sqlerrm; end;
  begin perform public.group_add_expense(gid, 'Bad', '', 'food', 1000, m_john, 'amounts', jsonb_build_object(m_john::text, -5, m_sara::text, 1005), now()); assert false, 'negative'; exception when others then assert sqlerrm like 'kerko:invalid_input%', sqlerrm; end;

  -- edit/delete permissions: creator or admin
  perform pg_temp.as_user(sara);
  begin perform public.group_delete_expense(e1); assert false; exception when others then assert sqlerrm like 'kerko:forbidden%', sqlerrm; end;
  begin perform public.group_update_expense(e1, 'Hotel', '', 'stay', 6000, m_alex, 'amounts', jsonb_build_object(m_alex::text, 6000), now()); assert false; exception when others then assert sqlerrm like 'kerko:forbidden%', sqlerrm; end;

  -- ===== settlements =====
  begin perform public.group_record_settlement(gid, m_sara, m_alex, 4000, ''); assert false, 'overpay'; exception when others then assert sqlerrm like 'kerko:invalid_input%only owes%', sqlerrm; end;
  begin perform public.group_record_settlement(gid, m_alex, m_sara, 100, ''); assert false, 'wrong direction'; exception when others then assert sqlerrm like 'kerko:invalid_input%', sqlerrm; end;
  begin perform public.group_record_settlement(gid, m_sara, m_sara, 100, ''); assert false, 'self'; exception when others then assert sqlerrm like 'kerko:invalid_input%', sqlerrm; end;
  begin perform public.group_record_settlement(gid, m_john, m_alex, 100, ''); assert false, 'not mine'; exception when others then assert sqlerrm like 'kerko:forbidden%', sqlerrm; end;
  s1 := public.group_record_settlement(gid, m_sara, m_alex, 2000, 'cash');
  assert pg_temp.sstatus(s1) = 'pending', 'payer records pending';
  net_s := pg_temp.net(gid, m_sara);
  assert net_s = -3000, 'pending does not change balances';
  -- a second pending payment cannot overpay: only 1000 of Sara's debt is still free
  begin perform public.group_record_settlement(gid, m_sara, m_alex, 1500, ''); assert false, 'double pending'; exception when others then assert sqlerrm like 'kerko:invalid_input%only owes%', sqlerrm; end;
  -- Sara cannot confirm her own payment; Alex confirms
  begin perform public.group_resolve_settlement(s1, true); assert false; exception when others then assert sqlerrm like 'kerko:forbidden%', sqlerrm; end;
  perform pg_temp.as_user(alex);
  perform public.group_resolve_settlement(s1, true);
  begin perform public.group_resolve_settlement(s1, true); assert false; exception when others then assert sqlerrm like 'kerko:conflict%already%', sqlerrm; end;
  net_s := pg_temp.net(gid, m_sara);
  net_a := pg_temp.net(gid, m_alex);
  assert net_s = -1000 and net_a = 1000, 'confirmed settlement moves balances';
  -- receiver recording "I received it" is confirmed at once
  s2 := public.group_record_settlement(gid, m_sara, m_alex, 1000, '');
  assert pg_temp.sstatus(s2) = 'confirmed', 'receiver confirms immediately';
  assert pg_temp.nonzero(gid) = 0, 'everyone settled';

  -- payer cancels own pending payment: build one with a new debt first
  perform pg_temp.as_user(sara);
  e1 := public.group_add_expense(gid, 'Taxi', '', 'transport', 1000, m_alex, 'equal', jsonb_build_object(m_alex::text, 500, m_sara::text, 500), now());
  s1 := public.group_record_settlement(gid, m_sara, m_alex, 500, '');
  perform public.group_resolve_settlement(s1, false);
  assert pg_temp.sstatus(s1) = 'cancelled', 'payer cancel';

  -- ===== roles, removal, archive =====
  begin perform public.group_set_admin(gid, m_john, true); assert false; exception when others then assert sqlerrm like 'kerko:forbidden%', sqlerrm; end;
  begin perform public.group_remove_member(gid, m_john); assert false; exception when others then assert sqlerrm like 'kerko:forbidden%', sqlerrm; end;
  perform pg_temp.as_user(alex);
  perform public.group_set_admin(gid, m_john, true);
  begin perform public.group_remove_member(gid, m_alex); assert false, 'owner'; exception when others then assert sqlerrm like 'kerko:forbidden%', sqlerrm; end;
  begin perform public.group_remove_member(gid, m_sara); assert false, 'unsettled'; exception when others then assert sqlerrm like 'kerko:conflict%unsettled%', sqlerrm; end;
  perform public.group_remove_member(gid, m_guest); -- zero balance guest
  begin perform public.group_archive(gid, false); assert false, 'unsettled archive'; exception when others then assert sqlerrm like 'kerko:conflict%', sqlerrm; end;
  perform pg_temp.as_user(john);
  begin perform public.group_archive(gid, true); assert false, 'admin cannot archive'; exception when others then assert sqlerrm like 'kerko:forbidden%', sqlerrm; end;
  perform pg_temp.as_user(alex);
  perform public.group_archive(gid, true);
  begin perform public.group_add_expense(gid, 'Late', '', 'food', 100, m_alex, 'equal', jsonb_build_object(m_alex::text, 100), now()); assert false; exception when others then assert sqlerrm like 'kerko:conflict%read-only%', sqlerrm; end;
  perform pg_temp.as_user(eve);
  begin perform public.group_join(tok); assert false, 'archived invite'; exception when others then assert sqlerrm like 'kerko:conflict%archived%', sqlerrm; end;

  -- ===== listing and activity =====
  perform pg_temp.as_user(alex);
  d := public.group_list() -> 0;
  assert d -> 'group' ->> 'name' = 'Trip' and (d ->> 'active_member_count')::int = 3, 'list row';
  assert (d ->> 'total_spent_minor')::int = 10000, 'total spent ignores nothing deleted';
  assert json_array_length(public.group_recent_activity(5)) = 5, 'activity limit';
  assert (select count(*) from json_array_elements(public.group_recent_activity(500))) > 5, 'activity lists events';
  assert (public.group_recent_activity(3) -> 0 ->> 'group_name') = 'Trip', 'activity carries the group name';
  -- amounts in event args use the #cents convention
  assert exists (select 1 from json_array_elements(public.group_recent_activity(200)) x where x -> 'args' ->> 1 = '#6000'), 'amount arg';
end $$;

rollback;
select 'groups tests passed' as result;
