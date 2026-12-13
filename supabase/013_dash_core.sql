-- Item 585 · Dash Core: one DashRite sign-in across the Dash family (13 Dec 2026). Runs after 012_ascend_push.sql. Re-runnable.
-- Master Standalone Build Brief, Revision 2 (approved 13 Dec 2026): a customer company, its people and roles, and which Dash
-- products it holds (trial, active, lapsed), shared by Dash CRM, Books, Legal, Client Portal, Learning and Development and
-- Mentorship. Every product reads it; the database decides access, never the page. One company never reads another's rows.
-- Writes go only through the functions below. Entitlement status is written by the trial function and by the server (billing
-- webhook, service role); a browser can never mark itself paid.
-- The Before User Created hook keeps the Dash Publishing and Dash Ascend branches word for word and adds the Dash Core branch:
-- the owner of a NEW company may start a 14-day trial (the page marks the sign-up trial = start); everyone else joins only by
-- invitation from their company's owner or admin. Dash Mentorship is invitation only (no self-serve trial).
set client_min_messages = warning;
create extension if not exists pgcrypto;

create table if not exists public.dash_operators (email text primary key check (email = lower(email)));
insert into public.dash_operators(email) values ('tedick@dashriteadvisory.com') on conflict do nothing;

create table if not exists public.dash_companies (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(btrim(name)) between 1 and 120),
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now(),
  support_access_until timestamptz,             -- DashRite support access: off unless the owner switches it on, time-limited
  row_version int not null default 1
);

create table if not exists public.dash_members (
  company uuid not null references public.dash_companies(id) on delete cascade,
  email text not null check (email = lower(email) and email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  user_id uuid,
  name text check (name is null or length(name) <= 120),
  role text not null check (role in ('owner','admin','manager','member','guest')),
  active boolean not null default true,
  added_by uuid default auth.uid(),
  added_at timestamptz not null default now(),
  primary key (company, email)
);
create index if not exists dash_members_email on public.dash_members(email);

create table if not exists public.dash_entitlements (
  company uuid not null references public.dash_companies(id) on delete cascade,
  product text not null check (product in ('crm','ascend','books','legal','portal','learn','mentor')),
  tier text not null default 'growth' check (tier in ('starter','growth','pro')),
  status text not null check (status in ('trial','active','lapsed','cancelled')),
  trial_ends date,
  stripe_customer text,
  stripe_subscription text,
  updated_at timestamptz not null default now(),
  primary key (company, product)
);

create table if not exists public.dash_audit (
  id bigint generated always as identity primary key,
  company uuid references public.dash_companies(id) on delete cascade,
  at timestamptz not null default now(),
  who text not null,
  what text not null
);
-- The trail cannot be edited: no update, no delete, for anyone but the database owner.
create or replace function public.dash_audit_lock() returns trigger language plpgsql as $$
begin raise exception 'The Dash audit trail cannot be changed'; end $$;
drop trigger if exists dash_audit_lock on public.dash_audit;
create trigger dash_audit_lock before update or delete on public.dash_audit for each row execute function public.dash_audit_lock();

create or replace function public.core_me() returns text language sql stable as $$ select lower(coalesce(auth.jwt()->>'email','')) $$;

create or replace function public.core_is_operator() returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.dash_operators where email = public.core_me()) $$;

-- Membership: a DashRite operator reads a company only while its owner has support access switched on.
create or replace function public.core_role(c uuid) returns text language sql stable security definer set search_path = public as $$
  select coalesce(
    (select m.role from public.dash_members m where m.company = c and m.email = public.core_me() and m.active),
    (select 'support' from public.dash_companies x where x.id = c and public.core_is_operator() and x.support_access_until > now())) $$;

create or replace function public.core_entitled(c uuid, p text) returns boolean language sql stable security definer set search_path = public as $$
  select public.core_role(c) is not null and exists (select 1 from public.dash_entitlements e where e.company = c and e.product = p
     and (e.status = 'active' or (e.status = 'trial' and e.trial_ends >= current_date))) $$;

alter table public.dash_companies enable row level security;
alter table public.dash_members enable row level security;
alter table public.dash_entitlements enable row level security;
alter table public.dash_audit enable row level security;
alter table public.dash_operators enable row level security;

drop policy if exists dash_companies_read on public.dash_companies;
create policy dash_companies_read on public.dash_companies for select using (public.core_role(id) is not null);
drop policy if exists dash_members_read on public.dash_members;
create policy dash_members_read on public.dash_members for select using (public.core_role(company) is not null);
drop policy if exists dash_entitlements_read on public.dash_entitlements;
create policy dash_entitlements_read on public.dash_entitlements for select using (public.core_role(company) is not null);
drop policy if exists dash_audit_read on public.dash_audit;
create policy dash_audit_read on public.dash_audit for select using (public.core_role(company) in ('owner','admin'));

-- No direct writes from a browser: every change goes through a function that checks the role.
revoke insert, update, delete, truncate on public.dash_companies, public.dash_members, public.dash_entitlements, public.dash_audit, public.dash_operators from anon, authenticated;
revoke select on public.dash_operators from anon, authenticated;
revoke all on public.dash_companies, public.dash_members, public.dash_entitlements, public.dash_audit from anon;

-- Start a trial: the signed-in person creates a NEW company, becomes its owner, and gets 14 days of the product, no card.
create or replace function public.dash_start_trial(company_name text, p text) returns uuid
language plpgsql volatile security definer set search_path = public as $$
declare me text := public.core_me(); c uuid; n int;
begin
  if auth.uid() is null or me = '' then raise exception 'Sign in first'; end if;
  if p not in ('crm','ascend','books','legal','portal','learn') then raise exception 'This product has no self-serve trial'; end if;
  if company_name is null or length(btrim(company_name)) not between 1 and 120 then raise exception 'Give the company a name (1 to 120 characters)'; end if;
  select count(*) into n from public.dash_members m join public.dash_companies x on x.id = m.company
   where m.email = me and m.role = 'owner' and x.created_at > now() - interval '1 day';
  if n >= 3 and not public.core_is_operator() then raise exception 'Three new companies a day at most; write to TEdick@dashriteadvisory.com for more'; end if;
  insert into public.dash_companies(name, created_by) values (btrim(company_name), auth.uid()) returning id into c;
  insert into public.dash_members(company, email, user_id, role) values (c, me, auth.uid(), 'owner');
  insert into public.dash_entitlements(company, product, tier, status, trial_ends) values (c, p, 'growth', 'trial', current_date + 14);
  insert into public.dash_audit(company, who, what) values (c, me, 'Company created; 14-day ' || p || ' trial started');
  return c;
end $$;

-- Add a product trial to a company the owner already has (one trial per product per company, ever).
create or replace function public.dash_add_trial(c uuid, p text) returns void
language plpgsql volatile security definer set search_path = public as $$
begin
  if public.core_role(c) not in ('owner','admin') then raise exception 'Only the owner or an admin can add a product'; end if;
  if p not in ('crm','ascend','books','legal','portal','learn') then raise exception 'This product has no self-serve trial'; end if;
  if exists (select 1 from public.dash_entitlements where company = c and product = p) then raise exception 'This company already has or had this product'; end if;
  insert into public.dash_entitlements(company, product, tier, status, trial_ends) values (c, p, 'growth', 'trial', current_date + 14);
  insert into public.dash_audit(company, who, what) values (c, public.core_me(), '14-day ' || p || ' trial started');
end $$;

-- Invite or change a person. Owners and admins only; nobody changes their own role; the last owner cannot be removed or demoted.
create or replace function public.dash_set_member(c uuid, person_email text, person_role text, is_active boolean default true, person_name text default null) returns void
language plpgsql volatile security definer set search_path = public as $$
declare r text := public.core_role(c); em text := lower(btrim(coalesce(person_email,''))); owners int; cur text;
begin
  if r not in ('owner','admin') then raise exception 'Only the owner or an admin can add or change people'; end if;
  if person_role not in ('owner','admin','manager','member','guest') then raise exception 'Unknown role'; end if;
  if em = public.core_me() then raise exception 'You cannot change your own access'; end if;
  if person_role = 'owner' and r <> 'owner' then raise exception 'Only an owner can make another owner'; end if;
  select role into cur from public.dash_members where company = c and email = em;
  if cur = 'owner' and r <> 'owner' then raise exception 'Only an owner can change an owner'; end if;
  select count(*) into owners from public.dash_members where company = c and role = 'owner' and active;
  if cur = 'owner' and (person_role <> 'owner' or not is_active) and owners <= 1 then raise exception 'A company keeps at least one owner'; end if;
  insert into public.dash_members(company, email, name, role, active) values (c, em, nullif(btrim(coalesce(person_name,'')),''), person_role, is_active)
  on conflict (company, email) do update set role = excluded.role, active = excluded.active, name = coalesce(excluded.name, public.dash_members.name);
  insert into public.dash_audit(company, who, what) values (c, public.core_me(), em || ' set to ' || person_role || case when is_active then '' else ' (removed)' end);
end $$;

-- Support access: only the owner switches it on, for 1 to 14 days, or off.
create or replace function public.dash_support_access(c uuid, days int) returns void
language plpgsql volatile security definer set search_path = public as $$
begin
  if public.core_role(c) <> 'owner' then raise exception 'Only the owner can switch DashRite support access'; end if;
  if days < 0 or days > 14 then raise exception 'Support access runs 0 to 14 days'; end if;
  update public.dash_companies set support_access_until = case when days = 0 then null else now() + make_interval(days => days) end, row_version = row_version + 1 where id = c;
  insert into public.dash_audit(company, who, what) values (c, public.core_me(), case when days = 0 then 'DashRite support access switched off' else 'DashRite support access switched on for ' || days || ' days' end);
end $$;

-- The product switcher: every company and product this person can open, with plain status words.
drop function if exists public.dash_my_products();
create or replace function public.dash_my_products() returns table(company uuid, company_name text, role text, product text, tier text, status text, trial_ends date)
language sql stable security definer set search_path = public as $$
  select x.id, x.name, m.role, e.product, e.tier,
         case when e.status = 'trial' and e.trial_ends < current_date then 'lapsed' else e.status end, e.trial_ends
  from public.dash_members m join public.dash_companies x on x.id = m.company join public.dash_entitlements e on e.company = x.id
  where m.email = public.core_me() and m.active order by x.name, e.product $$;

-- Data & privacy: the owner downloads the company's core records; deletion is asked for and done by DashRite within 30 days.
create or replace function public.dash_export(c uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select case when public.core_role(c) in ('owner','admin') then jsonb_build_object(
    'company', (select to_jsonb(x) - 'created_by' from public.dash_companies x where x.id = c),
    'people', (select coalesce(jsonb_agg(to_jsonb(m) - 'user_id' - 'added_by'), '[]') from public.dash_members m where m.company = c),
    'products', (select coalesce(jsonb_agg(to_jsonb(e) - 'stripe_customer' - 'stripe_subscription'), '[]') from public.dash_entitlements e where e.company = c),
    'audit', (select coalesce(jsonb_agg(to_jsonb(a) order by a.id), '[]') from public.dash_audit a where a.company = c)) end $$;

revoke execute on function public.dash_start_trial(text, text), public.dash_add_trial(uuid, text), public.dash_set_member(uuid, text, text, boolean, text),
  public.dash_support_access(uuid, int), public.dash_my_products(), public.dash_export(uuid), public.core_entitled(uuid, text), public.core_role(uuid),
  public.core_is_operator() from anon, public;
grant execute on function public.dash_start_trial(text, text), public.dash_add_trial(uuid, text), public.dash_set_member(uuid, text, text, boolean, text),
  public.dash_support_access(uuid, int), public.dash_my_products(), public.dash_export(uuid), public.core_entitled(uuid, text), public.core_role(uuid),
  public.core_is_operator() to authenticated;

-- Before User Created: Publishing and Ascend branches kept word for word (011); the Dash Core branch added before the final pass.
create or replace function public.dash_before_user_created(event jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare em text := lower(coalesce(event->'user'->>'email', ''));
        app text := coalesce(event->'user'->'user_metadata'->>'app', '');
        provider text := coalesce(event->'user'->'app_metadata'->>'provider', '');
        verified boolean := lower(coalesce(event->'user'->'user_metadata'->>'email_verified', '')) = 'true'
                            or coalesce(event->'user'->>'email_confirmed_at', '') <> '';
        trial text := coalesce(event->'user'->'user_metadata'->>'trial', '');
begin
  -- Dash Publishing's branch (009_publishing_signup.sql), kept word for word.
  if app = 'publishing' then
    if exists (select 1 from public.pub_operators o where o.email = em)
       or exists (select 1 from public.pub_people p where p.email = em and p.active) then
      return '{}'::jsonb;
    end if;
    return jsonb_build_object('error', jsonb_build_object('http_code', 403,
      'message', 'This email is not on a Dash Publishing house list. Ask the house owner to add you.'));
  end if;
  -- Microsoft: the email must be one Microsoft vouches for.
  if provider = 'azure' and not verified then
    return jsonb_build_object('error', jsonb_build_object('http_code', 403,
      'message', 'Microsoft did not confirm this email address. Use "Email me a sign-in link" instead.'));
  end if;
  -- Dash Ascend: email links marked app = ascend, and every Microsoft sign-in (only Ascend offers Microsoft).
  if app = 'ascend' or provider = 'azure' then
    if exists (select 1 from public.ascend_operators o where o.email = em)
       or exists (select 1 from public.ascend_people p where p.email = em and p.active) then
      return '{}'::jsonb;
    end if;
    return jsonb_build_object('error', jsonb_build_object('http_code', 403,
      'message', 'This email is not on a Dash Ascend company list. Ask your company admin to add you.'));
  end if;
  -- Dash Core (Item 585): the customer products. A new company's owner may start a trial; everyone else is invited.
  if app in ('crm','books','legal','portal','learn','mentor') then
    if exists (select 1 from public.dash_operators o where o.email = em)
       or exists (select 1 from public.dash_members m where m.email = em and m.active) then
      return '{}'::jsonb;
    end if;
    if trial = 'start' and app <> 'mentor' then
      return '{}'::jsonb;
    end if;
    return jsonb_build_object('error', jsonb_build_object('http_code', 403,
      'message', case when app = 'mentor' then 'Dash Mentorship is by invitation. Ask the Chair to add you.'
                      else 'This email is not on a Dash company list. Start a free trial, or ask your company owner to add you.' end));
  end if;
  return '{}'::jsonb;
end $$;
revoke execute on function public.dash_before_user_created(jsonb) from anon, authenticated, public;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'supabase_auth_admin') then
    execute 'grant execute on function public.dash_before_user_created(jsonb) to supabase_auth_admin';
  end if;
end $$;
