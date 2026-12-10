-- Personal view links for people added by name. Each gets a secret link/QR that opens a read-only page with their own
-- balance. No account needed. Possession of the link is the credential, like a payment link. It shows only that person's
-- numbers, never the other members' balances.

alter table public.group_members add column view_token text unique;

-- Any active member may fetch the link of a guest (members can already see every balance). Creates the token on first use.
create function public.group_member_link(p_group uuid, p_member uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare
  me public.group_members := public.kerko_group_me(p_group, false);
  m public.group_members;
begin
  select * into m from public.group_members where id = p_member and group_id = p_group and not is_removed;
  if m.id is null then raise exception 'kerko:not_found'; end if;
  if m.user_id is not null then raise exception 'kerko:invalid_input:This person has the app and sees their own balance there.'; end if;
  if m.view_token is null then
    update public.group_members set view_token = translate(encode(extensions.gen_random_bytes(24), 'base64'), '+/=', '-_')
     where id = m.id returning view_token into m.view_token;
  end if;
  return m.view_token;
end $$;

-- Public, read-only. null for an unknown token or a removed person.
create function public.public_member_view(p_token text) returns json
language plpgsql stable security definer set search_path = '' as $$
declare
  m public.group_members;
  g public.expense_groups;
  v_net bigint;
begin
  if p_token is null or char_length(p_token) not between 20 and 64 then return null; end if;
  select * into m from public.group_members where view_token = p_token and not is_removed;
  if m.id is null then return null; end if;
  select * into g from public.expense_groups where id = m.group_id;
  select net into v_net from public.kerko_group_balances(m.group_id) where member_id = m.id;
  return json_build_object(
    'group_name', g.name, 'member_name', m.display_name, 'archived', g.archived_at is not null,
    'net_minor', coalesce(v_net, 0),
    'owner_name', (select display_name from public.group_members where group_id = g.id and role = 'owner' limit 1),
    'expenses', coalesce((
      select json_agg(json_build_object(
               'title', e.title, 'date', e.expense_date, 'total_minor', e.total_minor,
               'paid_by_name', (select display_name from public.group_members where id = e.paid_by),
               'paid_by_me', e.paid_by = m.id,
               'share_minor', coalesce((e.shares ->> m.id::text)::bigint, 0)) order by e.expense_date desc, e.created_at desc)
        from public.group_expenses e
       where e.group_id = g.id and not e.is_deleted and (e.paid_by = m.id or e.shares ? m.id::text)), '[]'::json));
end $$;

revoke all on function public.group_member_link(uuid, uuid) from public, anon, authenticated;
grant execute on function public.group_member_link(uuid, uuid) to authenticated;
revoke all on function public.public_member_view(text) from public, anon, authenticated;
grant execute on function public.public_member_view(text) to anon, authenticated;
