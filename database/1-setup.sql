-- Glove QC: database setup. Paste all of this into Supabase > SQL Editor > New query, then press Run.
-- Safe to run once on a new, empty project.

-- 1. One row per QC lot (wet, dry or packing)
create table if not exists public.qc_lots (
  id              text primary key,
  stage           text not null check (stage in ('wet','dry','pack')),
  insp_date       date not null,
  lot_date        date,
  mc              text,
  side            text,
  po              text,
  customer        text,
  colour          text,
  spec            text,
  cuff            text,
  size            text,
  lot_no          text,
  sample          integer default 50,
  thickness       text,
  weight          text,
  length          text,
  inspector       text,
  note            text,
  defects         jsonb not null default '{}'::jsonb,   -- {"L":{"N8":3},"R":{"J1":1}} codes as in the app
  recorded_result text check (recorded_result in ('PASS','HOLD')),  -- result written on old Excel sheets
  override_result text check (override_result in ('PASS','HOLD')),  -- supervisor decision, if set by hand
  source          text not null default 'app',
  deleted         boolean not null default false,
  created_by      uuid default auth.uid(),
  created_at      timestamptz not null default now(),
  updated_by      uuid,
  updated_at      timestamptz not null default now()
);
create index if not exists qc_lots_po_idx   on public.qc_lots (po);
create index if not exists qc_lots_date_idx on public.qc_lots (insp_date);

-- 2. Every change is kept: the old version of a row is copied here before it is edited
create table if not exists public.qc_lots_history (
  hist_id    bigint generated always as identity primary key,
  changed_at timestamptz not null default now(),
  changed_by uuid default auth.uid(),
  old_row    jsonb not null
);

create or replace function public.qc_lots_touch() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'UPDATE' then
    insert into public.qc_lots_history(old_row) values (to_jsonb(old));
    new.created_by := old.created_by;
    new.created_at := old.created_at;
  end if;
  new.updated_at := now();
  new.updated_by := auth.uid();
  return new;
end $$;
drop trigger if exists qc_lots_touch on public.qc_lots;
create trigger qc_lots_touch before insert or update on public.qc_lots
  for each row execute function public.qc_lots_touch();

-- 3. QC members: only users listed here can use the QC app (other ERP users cannot see QC data).
--    Add staff after creating them in Authentication > Users:
--    insert into public.qc_members(user_id, role) select id, 'staff' from auth.users where email in ('qc01@company.com');
--    role 'admin' can also see the change history.
create table if not exists public.qc_members (
  user_id uuid primary key references auth.users(id) on delete cascade,
  role    text not null default 'staff' check (role in ('staff','admin')),
  added_at timestamptz not null default now()
);
create or replace function public.qc_role() returns text
language sql stable security definer set search_path = public as $$
  select role from public.qc_members where user_id = auth.uid()
$$;

-- 4. Who can do what: only QC members can read or write; nobody can hard-delete (the app marks rows deleted)
alter table public.qc_lots         enable row level security;
alter table public.qc_lots_history enable row level security;
alter table public.qc_members      enable row level security;

drop policy if exists "qc read lots"   on public.qc_lots;
drop policy if exists "qc add lots"    on public.qc_lots;
drop policy if exists "qc edit lots"   on public.qc_lots;
create policy "qc read lots" on public.qc_lots for select to authenticated using (public.qc_role() is not null);
create policy "qc add lots"  on public.qc_lots for insert to authenticated with check (public.qc_role() is not null);
create policy "qc edit lots" on public.qc_lots for update to authenticated using (public.qc_role() is not null) with check (public.qc_role() is not null);

drop policy if exists "qc admins read history" on public.qc_lots_history;
create policy "qc admins read history" on public.qc_lots_history for select to authenticated using (public.qc_role() = 'admin');
drop policy if exists "qc read own membership" on public.qc_members;
create policy "qc read own membership" on public.qc_members for select to authenticated using (user_id = auth.uid());

revoke all on public.qc_lots, public.qc_lots_history, public.qc_members from anon;
revoke all on function public.qc_role() from anon;
grant select, insert, update on public.qc_lots to authenticated;
grant select on public.qc_lots_history, public.qc_members to authenticated;
grant execute on function public.qc_role() to authenticated;
