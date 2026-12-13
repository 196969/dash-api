-- Item 586 · Dash Core records: one items table for every customer product, as Dash Publishing keeps one items table (13 Dec 2026).
-- Runs after 013_dash_core.sql. Re-runnable. Each record is one row: its company, its product, its kind (deal, invoice, contract
-- ...), its fields in data, and a version. Who may read, write and remove each kind is a row in dash_kind_rules, seeded here for
-- Dash CRM and by each product's own script after it (015 Mentorship, 016 Client Portal, 017 Books, 018 Legal, 019 Learning and
-- Development). The database decides access, never the page:
--   read    a member whose role is in read_roles, for a company that holds the product (an ended trial still reads, so the
--           records can always be downloaded); a guest reads only the records shared with their email (data.share);
--           DashRite support reads, never writes, and only while the owner has support access switched on
--   write   a role in write_roles, while the trial is live or the product active
--   remove  a role in remove_roles, the same
--   guards  a stale write is refused (version must move by exactly one); company, product, kind, id and creator never change;
--           a kind not in the rules is refused; every change is written to the trail (kind and id, never the fields)

set client_min_messages = warning;
create table if not exists public.dash_kind_rules (
  product text not null check (product in ('crm','ascend','books','legal','portal','learn','mentor')),
  kind text not null check (kind ~ '^[a-z][a-z0-9_]{1,30}$'),
  read_roles text[] not null,
  write_roles text[] not null,
  remove_roles text[] not null,
  primary key (product, kind)
);
alter table public.dash_kind_rules enable row level security;
drop policy if exists dash_kind_rules_read on public.dash_kind_rules;
create policy dash_kind_rules_read on public.dash_kind_rules for select to authenticated using (true);
revoke insert, update, delete, truncate on public.dash_kind_rules from anon, authenticated;

create table if not exists public.dash_items (
  company uuid not null references public.dash_companies(id) on delete cascade,
  product text not null,
  kind text not null,
  id uuid not null default gen_random_uuid(),
  data jsonb not null default '{}'::jsonb check (jsonb_typeof(data) = 'object' and pg_column_size(data) < 200000),
  version int not null default 1,
  created_at timestamptz not null default now(),
  created_by text not null default public.core_me(),
  updated_at timestamptz not null default now(),
  updated_by text not null default public.core_me(),
  primary key (company, id),
  foreign key (product, kind) references public.dash_kind_rules(product, kind)
);
create index if not exists dash_items_kind on public.dash_items(company, product, kind);

create or replace function public.core_can(c uuid, p text, k text, what text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare r text := public.core_role(c); kr public.dash_kind_rules%rowtype; live boolean;
begin
  select * into kr from public.dash_kind_rules where product = p and kind = k;
  if r is null or not found or not exists (select 1 from public.dash_entitlements where company = c and product = p) then return false; end if;
  if what = 'read' then return r = 'support' or r = any(kr.read_roles); end if;
  if r = 'support' then return false; end if;
  live := exists (select 1 from public.dash_entitlements where company = c and product = p and (status = 'active' or (status = 'trial' and trial_ends >= current_date)));
  if not live then return false; end if;
  if what = 'write' then return r = any(kr.write_roles); end if;
  if what = 'remove' then return r = any(kr.remove_roles); end if;
  return false;
end $$;

alter table public.dash_items enable row level security;
drop policy if exists dash_items_read on public.dash_items;
create policy dash_items_read on public.dash_items for select to authenticated
  using (public.core_can(company, product, kind, 'read') and (public.core_role(company) <> 'guest' or coalesce(data->'share', '[]'::jsonb) ? public.core_me()));
drop policy if exists dash_items_add on public.dash_items;
create policy dash_items_add on public.dash_items for insert to authenticated with check (public.core_can(company, product, kind, 'write') and version = 1);
drop policy if exists dash_items_change on public.dash_items;
create policy dash_items_change on public.dash_items for update to authenticated
  using (public.core_can(company, product, kind, 'write') and (public.core_role(company) <> 'guest' or coalesce(data->'share', '[]'::jsonb) ? public.core_me()))
  with check (public.core_can(company, product, kind, 'write'));
drop policy if exists dash_items_remove on public.dash_items;
create policy dash_items_remove on public.dash_items for delete to authenticated using (public.core_can(company, product, kind, 'remove'));
revoke all on public.dash_items from anon;
grant select, insert, update, delete on public.dash_items to authenticated;

create or replace function public.dash_items_guard() returns trigger language plpgsql as $$
begin
  if tg_op = 'INSERT' then
    new.version := 1; new.created_at := now(); new.created_by := public.core_me(); new.updated_at := now(); new.updated_by := public.core_me();
    return new;
  end if;
  if new.company <> old.company or new.product <> old.product or new.kind <> old.kind or new.id <> old.id
     or new.created_at <> old.created_at or new.created_by <> old.created_by then
    raise exception 'A record keeps its company, product, kind and creator';
  end if;
  if new.version <> old.version + 1 then raise exception 'Stale write refused: someone changed this record first. Refresh and try again.'; end if;
  new.updated_at := now(); new.updated_by := public.core_me();
  return new;
end $$;
drop trigger if exists dash_items_guard on public.dash_items;
create trigger dash_items_guard before insert or update on public.dash_items for each row execute function public.dash_items_guard();

create or replace function public.dash_items_trail() returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.dash_audit(company, who, what)
  values (coalesce(new.company, old.company), public.core_me(),
          lower(tg_op) || ' ' || coalesce(new.product, old.product) || ' ' || coalesce(new.kind, old.kind) || ' ' || coalesce(new.id, old.id));
  return null;
end $$;
drop trigger if exists dash_items_trail on public.dash_items;
create trigger dash_items_trail after insert or update or delete on public.dash_items for each row execute function public.dash_items_trail();

-- DashRite's own use: an operator creates a company that holds a product outright (for example the Dash Mentorship program company)
-- or sets a product's status by hand (a complimentary seat). Operators only; written to the trail.
create or replace function public.dash_operator_grant(c uuid, p text, t text, s text) returns void
language plpgsql volatile security definer set search_path = public as $$
begin
  if not public.core_is_operator() then raise exception 'DashRite operators only'; end if;
  if p not in ('crm','ascend','books','legal','portal','learn','mentor') or t not in ('starter','growth','pro') or s not in ('trial','active','lapsed','cancelled') then raise exception 'Unknown product, tier or status'; end if;
  insert into public.dash_entitlements(company, product, tier, status, trial_ends) values (c, p, t, s, case when s = 'trial' then current_date + 14 end)
  on conflict (company, product) do update set tier = excluded.tier, status = excluded.status, trial_ends = excluded.trial_ends, updated_at = now();
  insert into public.dash_audit(company, who, what) values (c, public.core_me(), 'DashRite set ' || p || ' to ' || t || ' ' || s);
end $$;
create or replace function public.dash_operator_company(company_name text, p text) returns uuid
language plpgsql volatile security definer set search_path = public as $$
declare c uuid;
begin
  if not public.core_is_operator() then raise exception 'DashRite operators only'; end if;
  insert into public.dash_companies(name, created_by) values (btrim(company_name), auth.uid()) returning id into c;
  insert into public.dash_members(company, email, user_id, role) values (c, public.core_me(), auth.uid(), 'owner');
  perform public.dash_operator_grant(c, p, 'pro', 'active');
  return c;
end $$;
revoke execute on function public.dash_operator_grant(uuid, text, text, text), public.dash_operator_company(text, text), public.core_can(uuid, text, text, text) from anon, public;
grant execute on function public.dash_operator_grant(uuid, text, text, text), public.dash_operator_company(text, text), public.core_can(uuid, text, text, text) to authenticated;

-- Dash CRM's kinds (Item 586). Roles: owner, admin, manager, member (the rep), guest (no CRM access).
insert into public.dash_kind_rules(product, kind, read_roles, write_roles, remove_roles) values
  ('crm','company',  '{owner,admin,manager,member}', '{owner,admin,manager,member}', '{owner,admin,manager}'),
  ('crm','contact',  '{owner,admin,manager,member}', '{owner,admin,manager,member}', '{owner,admin,manager}'),
  ('crm','deal',     '{owner,admin,manager,member}', '{owner,admin,manager,member}', '{owner,admin,manager}'),
  ('crm','quote',    '{owner,admin,manager,member}', '{owner,admin,manager,member}', '{owner,admin,manager}'),
  ('crm','product',  '{owner,admin,manager,member}', '{owner,admin}',                '{owner,admin}'),
  ('crm','renewal',  '{owner,admin,manager,member}', '{owner,admin,manager,member}', '{owner,admin,manager}'),
  ('crm','task',     '{owner,admin,manager,member}', '{owner,admin,manager,member}', '{owner,admin,manager,member}'),
  ('crm','activity', '{owner,admin,manager,member}', '{owner,admin,manager,member}', '{owner,admin}'),
  ('crm','quality',  '{owner,admin,manager,member}', '{owner,admin,manager}',        '{owner,admin}'),
  ('crm','priority', '{owner,admin,manager,member}', '{owner,admin}',                '{owner,admin}'),
  ('crm','decision', '{owner,admin,manager}',        '{owner,admin}',                '{owner,admin}'),
  ('crm','form',     '{owner,admin,manager}',        '{owner,admin}',                '{owner,admin}')
on conflict (product, kind) do update set read_roles = excluded.read_roles, write_roles = excluded.write_roles, remove_roles = excluded.remove_roles;
