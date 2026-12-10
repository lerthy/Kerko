-- Groups, shared expenses and settlements: the server twin of Kerko/Domain/GroupEngine.swift.
--
-- Trust model: tables are closed to clients (RLS on, no policies, no grants). Everything goes through SECURITY DEFINER
-- functions that check who the caller is (auth.uid()) and enforce the same rules as GroupEngine: membership, roles,
-- archived groups are read-only, expense limits, "shares add up to the total", and settlement amounts against balances.
-- The app still computes the split itself (equal/amounts/percent rounding) and the minimum-transfer suggestions; the
-- server only accepts a split that is structurally valid. Settlements are records made by people, not verified payments.

create table public.expense_groups (
  id            uuid primary key default gen_random_uuid(),
  name          text not null check (char_length(name) between 1 and 50),
  owner_user_id uuid not null references public.profiles (id) on delete restrict,
  invite_token  text not null unique,
  created_at    timestamptz not null default now(),
  archived_at   timestamptz
);

create table public.group_members (
  id           uuid primary key default gen_random_uuid(),
  group_id     uuid not null references public.expense_groups (id) on delete cascade,
  user_id      uuid references public.profiles (id) on delete set null, -- null = guest (added by name) or erased user
  display_name text not null check (char_length(display_name) between 1 and 60),
  role         text not null check (role in ('owner', 'admin', 'member')),
  joined_at    timestamptz not null default now(),
  is_removed   boolean not null default false
);
create unique index group_members_one_per_user on public.group_members (group_id, user_id) where user_id is not null;
create index group_members_by_user on public.group_members (user_id) where user_id is not null;

create table public.group_expenses (
  id           uuid primary key default gen_random_uuid(),
  group_id     uuid not null references public.expense_groups (id) on delete cascade,
  title        text not null check (char_length(title) between 1 and 80),
  note         text not null default '' check (char_length(note) <= 300),
  category     text not null check (category in ('general','food','groceries','transport','stay','entertainment','utilities','other')),
  total_minor  integer not null check (total_minor between 1 and 1000000),
  paid_by      uuid not null references public.group_members (id),
  split_method text not null check (split_method in ('equal', 'amounts', 'percentages')),
  shares       jsonb not null,  -- { "<member id>": cents }, validated to add up to total_minor
  created_by   uuid not null references public.group_members (id),
  expense_date timestamptz not null,
  created_at   timestamptz not null default now(),
  is_deleted   boolean not null default false
);
create index group_expenses_by_group on public.group_expenses (group_id);

create table public.group_settlements (
  id           uuid primary key default gen_random_uuid(),
  group_id     uuid not null references public.expense_groups (id) on delete cascade,
  from_member  uuid not null references public.group_members (id),
  to_member    uuid not null references public.group_members (id),
  amount_minor integer not null check (amount_minor > 0),
  note         text not null default '' check (char_length(note) <= 140),
  status       text not null check (status in ('pending', 'confirmed', 'rejected', 'cancelled')),
  created_by   uuid not null references public.group_members (id),
  created_at   timestamptz not null default now(),
  resolved_at  timestamptz,
  check (from_member <> to_member)
);
create index group_settlements_by_group on public.group_settlements (group_id);

create table public.group_events (
  id              uuid primary key default gen_random_uuid(),
  group_id        uuid not null references public.expense_groups (id) on delete cascade,
  actor_member_id uuid references public.group_members (id),
  type            text not null,
  detail          text not null,
  -- Pieces of the sentence. An amount is stored as "#<cents>" so each client can format it in its own locale.
  args            jsonb not null default '[]',
  created_at      timestamptz not null default now()
);
create index group_events_by_group on public.group_events (group_id, created_at desc);

alter table public.expense_groups   enable row level security;
alter table public.group_members    enable row level security;
alter table public.group_expenses   enable row level security;
alter table public.group_settlements enable row level security;
alter table public.group_events     enable row level security;
revoke all on public.expense_groups, public.group_members, public.group_expenses, public.group_settlements, public.group_events
  from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Internal helpers (not callable by clients)
-- ---------------------------------------------------------------------------

create function public.kerko_group_log(p_group uuid, p_actor uuid, p_type text, p_detail text, p_args jsonb default '[]')
returns void language sql security definer set search_path = '' as $$
  insert into public.group_events (group_id, actor_member_id, type, detail, args) values (p_group, p_actor, p_type, p_detail, p_args);
$$;

-- The caller's active membership in a group. `p_write` also locks the group row and rejects archived groups.
create function public.kerko_group_me(p_group uuid, p_write boolean) returns public.group_members
language plpgsql security definer set search_path = '' as $$
declare
  g public.expense_groups;
  m public.group_members;
begin
  if auth.uid() is null then raise exception 'kerko:not_authenticated'; end if;
  if p_write then
    select * into g from public.expense_groups where id = p_group for update;
  else
    select * into g from public.expense_groups where id = p_group;
  end if;
  select * into m from public.group_members where group_id = p_group and user_id = auth.uid() and not is_removed;
  if g.id is null or m.id is null then raise exception 'kerko:not_found'; end if;
  if p_write and g.archived_at is not null then raise exception 'kerko:conflict:This group is archived and read-only.'; end if;
  return m;
end $$;

-- net = paid - share + confirmed settlements sent - confirmed settlements received (same as SettlementEngine).
create function public.kerko_group_balances(p_group uuid) returns table (member_id uuid, net bigint)
language sql stable security definer set search_path = '' as $$
  select m.id,
    coalesce((select sum(e.total_minor) from public.group_expenses e where e.group_id = p_group and not e.is_deleted and e.paid_by = m.id), 0)
  - coalesce((select sum((e.shares ->> m.id::text)::bigint) from public.group_expenses e where e.group_id = p_group and not e.is_deleted and e.shares ? m.id::text), 0)
  + coalesce((select sum(s.amount_minor) from public.group_settlements s where s.group_id = p_group and s.status = 'confirmed' and s.from_member = m.id), 0)
  - coalesce((select sum(s.amount_minor) from public.group_settlements s where s.group_id = p_group and s.status = 'confirmed' and s.to_member = m.id), 0)
  from public.group_members m where m.group_id = p_group;
$$;

create function public.kerko_group_name(p_member uuid) returns text
language sql stable security definer set search_path = '' as $$
  select coalesce((select display_name from public.group_members where id = p_member), 'Someone');
$$;

create function public.kerko_group_money(p_cents integer) returns text
language sql immutable set search_path = '' as $$
  select to_char(p_cents / 100.0, 'FM999990.00') || ' EUR';
$$;

create function public.kerko_group_json(g public.expense_groups) returns json
language sql stable set search_path = '' as $$
  select json_build_object('id', g.id, 'name', g.name, 'owner_user_id', g.owner_user_id, 'invite_token', g.invite_token,
                           'created_at', g.created_at, 'archived_at', g.archived_at);
$$;

-- Validates an expense and its split. The app computes the shares; the server checks they are legitimate.
create function public.kerko_group_check_expense(
  p_group uuid, p_title text, p_note text, p_category text, p_total integer, p_paid_by uuid, p_method text, p_shares jsonb
) returns void language plpgsql security definer set search_path = '' as $$
declare
  v_title text := trim(coalesce(p_title, ''));
  v_note text := trim(coalesce(p_note, ''));
  v_sum bigint := 0;
  v_min bigint; v_max bigint;
  k text; v jsonb;
begin
  if char_length(v_title) not between 1 and 80 then raise exception 'kerko:invalid_input:Add a short title (up to 80 characters).'; end if;
  if char_length(v_note) > 300 then raise exception 'kerko:invalid_input:Notes are limited to 300 characters.'; end if;
  if p_total is null or p_total not between 1 and 1000000 then raise exception 'kerko:invalid_input:The amount must be between 0.01 EUR and 10000.00 EUR.'; end if;
  if p_category is null or p_category not in ('general','food','groceries','transport','stay','entertainment','utilities','other') then
    raise exception 'kerko:invalid_input:Choose a category.';
  end if;
  if p_method is null or p_method not in ('equal', 'amounts', 'percentages') then raise exception 'kerko:invalid_input:Choose how to split.'; end if;
  if not exists (select 1 from public.group_members where id = p_paid_by and group_id = p_group and not is_removed) then
    raise exception 'kerko:invalid_input:Choose who paid from the group''s members.';
  end if;
  if p_shares is null or jsonb_typeof(p_shares) <> 'object' or p_shares = '{}'::jsonb then
    raise exception 'kerko:invalid_input:Choose at least one person to share it.';
  end if;
  for k, v in select * from jsonb_each(p_shares) loop
    if jsonb_typeof(v) <> 'number' or (v #>> '{}') !~ '^[0-9]+$' or (v #>> '{}')::bigint < 1 then
      raise exception 'kerko:invalid_input:Each share must be a whole number of cents above zero.';
    end if;
    if k !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
       or not exists (select 1 from public.group_members where id = k::uuid and group_id = p_group and not is_removed) then
      raise exception 'kerko:invalid_input:Only current members can share an expense.';
    end if;
    v_sum := v_sum + (v #>> '{}')::bigint;
  end loop;
  if v_sum <> p_total then raise exception 'kerko:invalid_input:The shares must add up to the total.'; end if;
  if p_method = 'equal' then
    select min((value #>> '{}')::bigint), max((value #>> '{}')::bigint) into v_min, v_max from jsonb_each(p_shares);
    if v_max - v_min > 1 then raise exception 'kerko:invalid_input:An equal split can differ by at most one cent.'; end if;
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- Client API (authenticated only)
-- ---------------------------------------------------------------------------

create function public.group_create(p_name text) returns json
language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  v_name text := trim(coalesce(p_name, ''));
  v_profile text;
  g public.expense_groups;
  m public.group_members;
begin
  if v_uid is null then raise exception 'kerko:not_authenticated'; end if;
  if char_length(v_name) not between 1 and 50 then raise exception 'kerko:invalid_input:Give the group a name (up to 50 characters).'; end if;
  select display_name into v_profile from public.profiles where id = v_uid;
  if v_profile is null then raise exception 'kerko:not_authenticated'; end if;
  insert into public.expense_groups (name, owner_user_id, invite_token)
  values (v_name, v_uid, translate(encode(extensions.gen_random_bytes(24), 'base64'), '+/=', '-_')) returning * into g;
  insert into public.group_members (group_id, user_id, display_name, role) values (g.id, v_uid, v_profile, 'owner') returning * into m;
  perform public.kerko_group_log(g.id, m.id, 'group_created', 'Created the group');
  return public.kerko_group_json(g);
end $$;

create function public.group_join(p_token text) returns json
language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  v_profile text;
  g public.expense_groups;
  m public.group_members;
begin
  if v_uid is null then raise exception 'kerko:not_authenticated'; end if;
  if p_token is null or char_length(p_token) not between 20 and 64 then raise exception 'kerko:not_found'; end if;
  select * into g from public.expense_groups where invite_token = p_token for update;
  if g.id is null then raise exception 'kerko:not_found'; end if;
  if g.archived_at is not null then raise exception 'kerko:conflict:This group has been archived and no longer accepts new members.'; end if;
  select display_name into v_profile from public.profiles where id = v_uid;
  select * into m from public.group_members where group_id = g.id and user_id = v_uid;
  if m.id is not null and not m.is_removed then return public.kerko_group_json(g); end if;
  if (select count(*) from public.group_members where group_id = g.id and not is_removed) >= 50 then
    raise exception 'kerko:conflict:A group can have up to 50 people.';
  end if;
  if m.id is not null then
    update public.group_members set is_removed = false where id = m.id returning * into m;
    perform public.kerko_group_log(g.id, m.id, 'member_joined', m.display_name || ' rejoined', jsonb_build_array(m.display_name));
  else
    insert into public.group_members (group_id, user_id, display_name, role) values (g.id, v_uid, v_profile, 'member') returning * into m;
    perform public.kerko_group_log(g.id, m.id, 'member_joined', m.display_name || ' joined', jsonb_build_array(m.display_name));
  end if;
  return public.kerko_group_json(g);
end $$;

create function public.group_list() returns json
language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'kerko:not_authenticated'; end if;
  return coalesce((
    select json_agg(row_to_json(t) order by (t."group" ->> 'archived_at') is not null, (t."group" ->> 'created_at') desc) from (
      select public.kerko_group_json(g) as "group",
             (select count(*) from public.group_members x where x.group_id = g.id and not x.is_removed) as active_member_count,
             coalesce((select b.net from public.kerko_group_balances(g.id) b where b.member_id = me.id), 0) as my_net,
             coalesce((select sum(e.total_minor) from public.group_expenses e where e.group_id = g.id and not e.is_deleted), 0) as total_spent_minor
      from public.expense_groups g join public.group_members me on me.group_id = g.id and me.user_id = v_uid and not me.is_removed
    ) t), '[]'::json);
end $$;

create function public.group_detail(p_group uuid) returns json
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
                          'created_by', e.created_by, 'expense_date', e.expense_date, 'created_at', e.created_at)
                          order by e.expense_date desc, e.created_at desc) from public.group_expenses e where e.group_id = p_group and not e.is_deleted), '[]'::json),
    'settlements', coalesce((select json_agg(json_build_object('id', s.id, 'group_id', s.group_id, 'from_member', s.from_member, 'to_member', s.to_member,
                          'amount_minor', s.amount_minor, 'note', s.note, 'status', s.status, 'created_by', s.created_by,
                          'created_at', s.created_at, 'resolved_at', s.resolved_at) order by s.created_at desc) from public.group_settlements s where s.group_id = p_group), '[]'::json),
    'events', coalesce((select json_agg(json_build_object('id', v.id, 'group_id', v.group_id, 'type', v.type, 'actor_member_id', v.actor_member_id,
                          'detail', v.detail, 'args', v.args, 'created_at', v.created_at) order by v.created_at desc) from public.group_events v where v.group_id = p_group), '[]'::json)
  );
end $$;

create function public.group_add_guest(p_group uuid, p_name text) returns void
language plpgsql security definer set search_path = '' as $$
declare
  me public.group_members := public.kerko_group_me(p_group, true);
  v_name text := trim(coalesce(p_name, ''));
begin
  if me.role = 'member' then raise exception 'kerko:forbidden:Only admins can add people by name.'; end if;
  if char_length(v_name) not between 1 and 40 then raise exception 'kerko:invalid_input:Enter a name (up to 40 characters).'; end if;
  if exists (select 1 from public.group_members where group_id = p_group and not is_removed and lower(display_name) = lower(v_name)) then
    raise exception 'kerko:conflict:Someone named % is already in this group.', v_name;
  end if;
  if (select count(*) from public.group_members where group_id = p_group and not is_removed) >= 50 then
    raise exception 'kerko:conflict:A group can have up to 50 people.';
  end if;
  insert into public.group_members (group_id, user_id, display_name, role) values (p_group, null, v_name, 'member');
  perform public.kerko_group_log(p_group, me.id, 'member_added', 'Added ' || v_name, jsonb_build_array(v_name));
end $$;

create function public.group_remove_member(p_group uuid, p_member uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  me public.group_members := public.kerko_group_me(p_group, true);
  t public.group_members;
begin
  select * into t from public.group_members where id = p_member and group_id = p_group and not is_removed;
  if t.id is null then raise exception 'kerko:not_found'; end if;
  if t.role = 'owner' then raise exception 'kerko:forbidden:The owner can''t be removed. Archive the group instead.'; end if;
  if me.id <> t.id and me.role = 'member' then raise exception 'kerko:forbidden:Only admins can remove other members.'; end if;
  if t.role = 'admin' and me.role <> 'owner' and me.id <> t.id then raise exception 'kerko:forbidden:Only the owner can remove an admin.'; end if;
  if coalesce((select b.net from public.kerko_group_balances(p_group) b where b.member_id = t.id), 0) <> 0 then
    raise exception 'kerko:conflict:% still has an unsettled balance. Settle up before removing them.', t.display_name;
  end if;
  if exists (select 1 from public.group_settlements where group_id = p_group and status = 'pending' and (from_member = t.id or to_member = t.id)) then
    raise exception 'kerko:conflict:% has a settlement waiting for confirmation.', t.display_name;
  end if;
  update public.group_members set is_removed = true where id = t.id;
  perform public.kerko_group_log(p_group, me.id, case when me.id = t.id then 'member_left' else 'member_removed' end,
    case when me.id = t.id then t.display_name || ' left' else 'Removed ' || t.display_name end, jsonb_build_array(t.display_name));
end $$;

create function public.group_set_admin(p_group uuid, p_member uuid, p_is_admin boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare
  me public.group_members := public.kerko_group_me(p_group, true);
begin
  if me.role <> 'owner' then raise exception 'kerko:forbidden:Only the owner can change roles.'; end if;
  update public.group_members set role = case when p_is_admin then 'admin' else 'member' end
   where id = p_member and group_id = p_group and not is_removed and role <> 'owner';
  if not found then raise exception 'kerko:not_found'; end if;
end $$;

create function public.group_archive(p_group uuid, p_force boolean default false) returns void
language plpgsql security definer set search_path = '' as $$
declare
  me public.group_members := public.kerko_group_me(p_group, true);
begin
  if me.role <> 'owner' then raise exception 'kerko:forbidden:Only the owner can archive the group.'; end if;
  if not coalesce(p_force, false) and exists (select 1 from public.kerko_group_balances(p_group) b where b.net <> 0) then
    raise exception 'kerko:conflict:Some balances aren''t settled yet.';
  end if;
  update public.expense_groups set archived_at = now() where id = p_group;
  perform public.kerko_group_log(p_group, me.id, 'group_archived', 'Archived the group');
end $$;

create function public.group_add_expense(
  p_group uuid, p_title text, p_note text, p_category text, p_total integer, p_paid_by uuid, p_method text, p_shares jsonb, p_date timestamptz
) returns uuid language plpgsql security definer set search_path = '' as $$
declare
  me public.group_members := public.kerko_group_me(p_group, true);
  v_id uuid;
begin
  perform public.kerko_group_check_expense(p_group, p_title, p_note, p_category, p_total, p_paid_by, p_method, p_shares);
  insert into public.group_expenses (group_id, title, note, category, total_minor, paid_by, split_method, shares, created_by, expense_date)
  values (p_group, trim(p_title), trim(coalesce(p_note, '')), p_category, p_total, p_paid_by, p_method, p_shares, me.id, coalesce(p_date, now()))
  returning id into v_id;
  perform public.kerko_group_log(p_group, me.id, 'expense_added',
    public.kerko_group_name(p_paid_by) || ' paid ' || public.kerko_group_money(p_total) || ' for ' || trim(p_title),
    jsonb_build_array(public.kerko_group_name(p_paid_by), '#' || p_total, trim(p_title)));
  return v_id;
end $$;

create function public.group_update_expense(
  p_expense uuid, p_title text, p_note text, p_category text, p_total integer, p_paid_by uuid, p_method text, p_shares jsonb, p_date timestamptz
) returns void language plpgsql security definer set search_path = '' as $$
declare
  ex public.group_expenses;
  me public.group_members;
begin
  select * into ex from public.group_expenses where id = p_expense and not is_deleted;
  if ex.id is null then raise exception 'kerko:not_found'; end if;
  me := public.kerko_group_me(ex.group_id, true);
  if me.id <> ex.created_by and me.role = 'member' then
    raise exception 'kerko:forbidden:Only the person who added it, or an admin, can edit an expense.';
  end if;
  perform public.kerko_group_check_expense(ex.group_id, p_title, p_note, p_category, p_total, p_paid_by, p_method, p_shares);
  update public.group_expenses set title = trim(p_title), note = trim(coalesce(p_note, '')), category = p_category, total_minor = p_total,
         paid_by = p_paid_by, split_method = p_method, shares = p_shares, expense_date = coalesce(p_date, expense_date)
   where id = p_expense;
  perform public.kerko_group_log(ex.group_id, me.id, 'expense_edited', 'Edited ' || trim(p_title), jsonb_build_array(trim(p_title)));
end $$;

create function public.group_delete_expense(p_expense uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  ex public.group_expenses;
  me public.group_members;
begin
  select * into ex from public.group_expenses where id = p_expense and not is_deleted;
  if ex.id is null then raise exception 'kerko:not_found'; end if;
  me := public.kerko_group_me(ex.group_id, true);
  if me.id <> ex.created_by and me.role = 'member' then
    raise exception 'kerko:forbidden:Only the person who added it, or an admin, can delete an expense.';
  end if;
  update public.group_expenses set is_deleted = true where id = p_expense;
  perform public.kerko_group_log(ex.group_id, me.id, 'expense_deleted', 'Deleted ' || ex.title, jsonb_build_array(ex.title));
end $$;

-- Amount must not exceed what `from` owes or what `to` is owed, counting other pending payments so two pending
-- payments can't together overpay (same rule as GroupEngine.validateSettlementAmount).
create function public.kerko_group_check_settlement(p_group uuid, p_from uuid, p_to uuid, p_amount integer, p_excluding uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_from_net bigint := coalesce((select b.net from public.kerko_group_balances(p_group) b where b.member_id = p_from), 0);
  v_to_net bigint := coalesce((select b.net from public.kerko_group_balances(p_group) b where b.member_id = p_to), 0);
  v_out bigint := coalesce((select sum(amount_minor) from public.group_settlements where group_id = p_group and status = 'pending' and from_member = p_from and id is distinct from p_excluding), 0);
  v_in bigint := coalesce((select sum(amount_minor) from public.group_settlements where group_id = p_group and status = 'pending' and to_member = p_to and id is distinct from p_excluding), 0);
  v_debt bigint := greatest(0, -v_from_net) - v_out;
  v_credit bigint := greatest(0, v_to_net) - v_in;
begin
  if p_amount > v_debt then
    raise exception 'kerko:invalid_input:% only owes % right now.', public.kerko_group_name(p_from), public.kerko_group_money(greatest(0, v_debt)::integer);
  end if;
  if p_amount > v_credit then
    raise exception 'kerko:invalid_input:% is only owed % right now.', public.kerko_group_name(p_to), public.kerko_group_money(greatest(0, v_credit)::integer);
  end if;
end $$;

create function public.group_record_settlement(p_group uuid, p_from uuid, p_to uuid, p_amount integer, p_note text default '') returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  me public.group_members := public.kerko_group_me(p_group, true);
  v_to public.group_members;
  v_confirmed boolean;
  v_id uuid;
begin
  if p_from = p_to then raise exception 'kerko:invalid_input:A payment needs two different people.'; end if;
  if (select count(*) from public.group_members where group_id = p_group and not is_removed and id in (p_from, p_to)) <> 2 then
    raise exception 'kerko:invalid_input:Both people must be group members.';
  end if;
  if me.id not in (p_from, p_to) and me.role = 'member' then raise exception 'kerko:forbidden:You can only record payments you made or received.'; end if;
  if p_amount is null or p_amount < 1 then raise exception 'kerko:invalid_input:Enter an amount greater than zero.'; end if;
  perform public.kerko_group_check_settlement(p_group, p_from, p_to, p_amount, null);
  select * into v_to from public.group_members where id = p_to;
  v_confirmed := me.id = p_to or (v_to.user_id is null and me.role <> 'member' and me.id <> p_from);
  insert into public.group_settlements (group_id, from_member, to_member, amount_minor, note, status, created_by, resolved_at)
  values (p_group, p_from, p_to, p_amount, left(trim(coalesce(p_note, '')), 140), case when v_confirmed then 'confirmed' else 'pending' end, me.id,
          case when v_confirmed then now() end)
  returning id into v_id;
  perform public.kerko_group_log(p_group, me.id, case when v_confirmed then 'settlement_confirmed' else 'settlement_recorded' end,
    public.kerko_group_name(p_from) || ' paid ' || public.kerko_group_name(p_to) || ' ' || public.kerko_group_money(p_amount)
      || case when v_confirmed then '' else ' - waiting for confirmation' end,
    case when v_confirmed then jsonb_build_array(public.kerko_group_name(p_to), '#' || p_amount, public.kerko_group_name(p_from))
         else jsonb_build_array(public.kerko_group_name(p_from), public.kerko_group_name(p_to), '#' || p_amount) end);
  return v_id;
end $$;

create function public.group_resolve_settlement(p_settlement uuid, p_confirm boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare
  s public.group_settlements;
  me public.group_members;
  v_receiver public.group_members;
  v_can boolean;
  v_status text;
begin
  select * into s from public.group_settlements where id = p_settlement for update;
  if s.id is null then raise exception 'kerko:not_found'; end if;
  me := public.kerko_group_me(s.group_id, true);
  if s.status <> 'pending' then raise exception 'kerko:conflict:This payment was already %.', s.status; end if;
  select * into v_receiver from public.group_members where id = s.to_member;
  v_can := me.id = s.to_member or (v_receiver.user_id is null and me.role <> 'member');
  if p_confirm then
    if not v_can then raise exception 'kerko:forbidden:Only the person receiving the money can confirm it.'; end if;
    perform public.kerko_group_check_settlement(s.group_id, s.from_member, s.to_member, s.amount_minor, s.id);
    v_status := 'confirmed';
    perform public.kerko_group_log(s.group_id, me.id, 'settlement_confirmed',
      public.kerko_group_name(s.to_member) || ' confirmed ' || public.kerko_group_money(s.amount_minor) || ' from ' || public.kerko_group_name(s.from_member),
      jsonb_build_array(public.kerko_group_name(s.to_member), '#' || s.amount_minor, public.kerko_group_name(s.from_member)));
  else
    if not (v_can or me.id = s.from_member) then raise exception 'kerko:forbidden:You can''t change this payment.'; end if;
    v_status := case when me.id = s.from_member then 'cancelled' else 'rejected' end;
    perform public.kerko_group_log(s.group_id, me.id, 'settlement_' || v_status,
      case when v_status = 'cancelled' then 'Cancelled ' else 'Rejected ' end || public.kerko_group_money(s.amount_minor) || ' from ' || public.kerko_group_name(s.from_member),
      jsonb_build_array('#' || s.amount_minor, public.kerko_group_name(s.from_member)));
  end if;
  update public.group_settlements set status = v_status, resolved_at = now() where id = s.id;
end $$;

create function public.group_recent_activity(p_limit integer default 50) returns json
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'kerko:not_authenticated'; end if;
  return coalesce((
    select json_agg(json_build_object('id', v.id, 'group_id', v.group_id, 'group_name', g.name, 'type', v.type, 'actor_member_id', v.actor_member_id,
                    'detail', v.detail, 'args', v.args, 'created_at', v.created_at) order by v.created_at desc)
    from (select e.* from public.group_events e
           where e.group_id in (select gm.group_id from public.group_members gm where gm.user_id = auth.uid() and not gm.is_removed)
           order by e.created_at desc limit least(greatest(coalesce(p_limit, 50), 1), 200)) v
    join public.expense_groups g on g.id = v.group_id), '[]'::json);
end $$;

-- ---------------------------------------------------------------------------
-- Privileges: helpers (kerko_group_*) are internal; group_* are callable by signed-in users only.
-- ---------------------------------------------------------------------------
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname = 'public' and (p.proname like 'group\_%' or p.proname like 'kerko\_group\_%') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname like 'group\_%' then execute format('grant execute on function %s to authenticated', f.sig); end if;
  end loop;
end $$;
