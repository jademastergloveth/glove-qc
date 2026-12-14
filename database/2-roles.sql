-- Glove QC: access levels (viewer / inspector / supervisor / admin). Run once in SQL Editor.
alter table public.qc_members drop constraint if exists qc_members_role_check;
update public.qc_members set role = 'inspector' where role = 'staff';
alter table public.qc_members alter column role set default 'inspector';
alter table public.qc_members add constraint qc_members_role_check check (role in ('viewer','inspector','supervisor','admin'));

-- Lots: everyone listed can read; inspectors add and fix their own lots for 24 h; supervisors and admins do everything.
drop policy if exists "qc read lots" on public.qc_lots;
drop policy if exists "qc add lots"  on public.qc_lots;
drop policy if exists "qc edit lots" on public.qc_lots;
create policy "qc read lots" on public.qc_lots for select to authenticated
  using (public.qc_role() is not null);
create policy "qc add lots" on public.qc_lots for insert to authenticated
  with check (
    public.qc_role() in ('supervisor','admin')
    or (public.qc_role() = 'inspector' and override_result is null and deleted = false));
create policy "qc edit lots" on public.qc_lots for update to authenticated
  using (
    public.qc_role() in ('supervisor','admin')
    or (public.qc_role() = 'inspector' and created_by = auth.uid() and created_at > now() - interval '24 hours'))
  with check (
    public.qc_role() in ('supervisor','admin')
    or (public.qc_role() = 'inspector' and created_by = auth.uid() and created_at > now() - interval '24 hours'
        and override_result is null and deleted = false));

-- Admin tools, called from the app's Users screen. Each checks the caller is an admin.
create or replace function public.qc_list_users()
returns table(user_id uuid, email text, role text, last_sign_in_at timestamptz)
language plpgsql stable security definer set search_path = public, auth as $$
begin
  if public.qc_role() is distinct from 'admin' then raise exception 'admins only'; end if;
  return query select u.id, u.email::text, m.role, u.last_sign_in_at
    from auth.users u left join public.qc_members m on m.user_id = u.id order by u.email;
end $$;

create or replace function public.qc_set_role(p_user uuid, p_role text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if public.qc_role() is distinct from 'admin' then raise exception 'admins only'; end if;
  if p_user = auth.uid() then raise exception 'you cannot change your own access'; end if;
  if p_role is null or p_role = '' then
    delete from public.qc_members where user_id = p_user;
  else
    insert into public.qc_members(user_id, role) values (p_user, p_role)
      on conflict (user_id) do update set role = excluded.role;
  end if;
end $$;

create or replace function public.qc_recent_changes(p_limit int default 100)
returns table(changed_at timestamptz, email text, lot_id text, po text, lot_no text, size text, was_deleted boolean)
language plpgsql stable security definer set search_path = public, auth as $$
begin
  if public.qc_role() is distinct from 'admin' then raise exception 'admins only'; end if;
  return query select h.changed_at, u.email::text, h.old_row->>'id', h.old_row->>'po', h.old_row->>'lot_no', h.old_row->>'size',
      coalesce((select l.deleted from public.qc_lots l where l.id = h.old_row->>'id'), false)
    from public.qc_lots_history h left join auth.users u on u.id = h.changed_by
    order by h.changed_at desc limit p_limit;
end $$;

revoke all on function public.qc_list_users(), public.qc_set_role(uuid,text), public.qc_recent_changes(int) from public, anon;
grant execute on function public.qc_list_users(), public.qc_set_role(uuid,text), public.qc_recent_changes(int) to authenticated;
