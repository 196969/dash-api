-- Item 574 · Dash Ascend, the standalone software (13 Dec 2026). Runs after schema.sql, 002 and 003, in the Supabase SQL
-- editor of the same project. Chair ruling 13 Dec 2026: Dash Ascend is its own app with its own login (app-ascend.html), beside the
-- Dash Ascend header in the Dash House, built for client companies.
--
-- Who is who:
--   operator  DashRite staff (an email in ascend_operators). Sets up client companies and their first admin. Reads a company's
--             performance records only while that company's admin has DashRite support access switched on.
--   admin     runs one client company's Dash Ascend: adds and removes people, sets managers, reads everything in the company.
--   manager   reads and writes for the people who report to them, directly or further down the line.
--   employee  reads and writes their own check-ins, updates, goals and plans; reads a review about them once it is shared.
-- Everyone in a company reads the people directory, recognition, and company and team goals.
-- Engagement surveys are anonymous: the answer table keeps no person, and results are held until five people have answered.
-- Row-level security decides who sees what; the browser never decides access on its own. Sign-in is by emailed link (Supabase Auth).

create extension if not exists pgcrypto;

-- ---------------------------------------------------------------- tables
create table if not exists public.ascend_operators (
  email       text primary key check (email = lower(email))
);
insert into public.ascend_operators (email) values ('tedick@dashriteadvisory.com') on conflict do nothing;

create table if not exists public.ascend_companies (
  id              uuid primary key default gen_random_uuid(),
  name            text not null check (length(name) between 1 and 200),
  package         text not null default 'full' check (package in ('pulse','momentum','full')),
  active          boolean not null default true,
  support_access  boolean not null default false,   -- the company admin decides whether DashRite may read performance records
  created_by      uuid default auth.uid(),
  created_at      timestamptz not null default now()
);

create table if not exists public.ascend_people (
  id          uuid primary key default gen_random_uuid(),
  company_id  uuid not null references public.ascend_companies (id) on delete cascade,
  user_id     uuid references auth.users (id) on delete set null,   -- set only by ascend_claim(), when that person signs in
  email       text not null check (email = lower(email) and email like '%_@_%'),
  name        text not null check (length(name) between 1 and 200),
  title       text,
  location    text,
  manager_id  uuid references public.ascend_people (id) on delete set null,
  access      text not null default 'employee' check (access in ('admin','manager','employee')),
  active      boolean not null default true,
  created_at  timestamptz not null default now(),
  unique (company_id, email)
);
create index if not exists ascend_people_user on public.ascend_people (user_id);
create index if not exists ascend_people_mgr on public.ascend_people (company_id, manager_id);

create table if not exists public.ascend_items (
  id          uuid primary key default gen_random_uuid(),
  company_id  uuid not null references public.ascend_companies (id) on delete cascade,
  kind        text not null check (kind in ('checkin','update','goal','review','praise','plan')),
  person_id   uuid references public.ascend_people (id) on delete cascade,   -- who the record is about; null only for a company goal
  author_id   uuid not null references public.ascend_people (id) on delete cascade,
  data        jsonb not null default '{}'::jsonb,
  version     integer not null default 1,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  check (person_id is not null or (kind = 'goal' and data->>'level' = 'company'))
);
create index if not exists ascend_items_company on public.ascend_items (company_id, kind);
create index if not exists ascend_items_person on public.ascend_items (person_id);

-- Anonymous survey answers: no person is stored. Who has answered a round is kept apart, only to stop a second answer.
create table if not exists public.ascend_survey_answers (
  id          bigserial primary key,
  company_id  uuid not null references public.ascend_companies (id) on delete cascade,
  round       text not null check (round ~ '^[0-9]{4}-[0-9]{2}$'),
  team_of     uuid references public.ascend_people (id) on delete set null,   -- the respondent's manager, for team results
  enps        integer not null check (enps between 0 and 10),
  clarity     integer check (clarity between 1 and 5),
  workload    integer check (workload between 1 and 5),
  support     integer check (support between 1 and 5),
  answered_on date not null default current_date                               -- the day only, never the time
);
create table if not exists public.ascend_survey_taken (
  company_id  uuid not null references public.ascend_companies (id) on delete cascade,
  round       text not null,
  person_id   uuid not null references public.ascend_people (id) on delete cascade,
  primary key (company_id, round, person_id)
);

create table if not exists public.ascend_log (
  id          bigserial primary key,
  company_id  uuid not null,                        -- no foreign key: the trail outlives a removed company
  at          timestamptz not null default now(),
  user_id     uuid default auth.uid(),
  action      text not null,
  what        text,
  record_id   uuid,
  detail      jsonb
);
create index if not exists ascend_log_company on public.ascend_log (company_id, at desc);

-- ---------------------------------------------------------------- who is the caller
create or replace function public.ascend_email() returns text
language sql stable as $$ select lower(coalesce(auth.jwt() ->> 'email', '')) $$;

create or replace function public.ascend_is_operator() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.ascend_operators o where o.email = public.ascend_email() and o.email <> '');
$$;

-- The caller's own person record in a company (active, signed in), or null.
create or replace function public.ascend_me(p_company uuid) returns uuid
language sql stable security definer set search_path = public as $$
  select p.id from public.ascend_people p
  where p.company_id = p_company and p.user_id = auth.uid() and p.active and auth.uid() is not null limit 1;
$$;

create or replace function public.ascend_is_member(p_company uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select public.ascend_me(p_company) is not null;
$$;

create or replace function public.ascend_is_admin(p_company uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.ascend_people p
                 where p.company_id = p_company and p.user_id = auth.uid() and p.active and p.access = 'admin' and auth.uid() is not null);
$$;

-- True when the caller sits above p_person in the reporting line (direct or further up). Walks at most 25 levels.
create or replace function public.ascend_manages(p_company uuid, p_person uuid) returns boolean
language sql stable security definer set search_path = public as $$
  with recursive up(id, mgr, depth) as (
    select p.id, p.manager_id, 0 from public.ascend_people p where p.id = p_person and p.company_id = p_company
    union all
    select p.id, p.manager_id, up.depth + 1 from public.ascend_people p join up on p.id = up.mgr where up.depth < 25
  )
  select exists (select 1 from up where up.depth > 0 and up.id = public.ascend_me(p_company));
$$;

create or replace function public.ascend_support(p_company uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select public.ascend_is_operator() and exists (select 1 from public.ascend_companies c where c.id = p_company and c.support_access);
$$;

-- ---------------------------------------------------------------- guards
-- A manager must be in the same company, and the reporting line may not loop back on itself.
create or replace function public.ascend_people_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare cur uuid; steps int := 0; admins int;
begin
  if tg_op in ('INSERT','UPDATE') then
    new.email := lower(trim(new.email));
    if tg_op = 'UPDATE' and new.company_id <> old.company_id then raise exception 'A person cannot move to another company'; end if;
    if tg_op = 'UPDATE' and new.user_id is distinct from old.user_id and coalesce(current_setting('ascend.claim', true), '') <> 'on' then
      raise exception 'A sign-in is linked only when that person signs in';
    end if;
    if tg_op = 'INSERT' and new.user_id is not null and coalesce(current_setting('ascend.claim', true), '') <> 'on' then
      raise exception 'A sign-in is linked only when that person signs in';
    end if;
    if new.manager_id is not null then
      if new.manager_id = new.id then raise exception 'A person cannot report to themselves'; end if;
      if not exists (select 1 from public.ascend_people m where m.id = new.manager_id and m.company_id = new.company_id) then
        raise exception 'The manager must be in the same company';
      end if;
      cur := new.manager_id;
      while cur is not null and steps < 50 loop
        if cur = new.id then raise exception 'That manager would make the reporting line loop'; end if;
        select manager_id into cur from public.ascend_people where id = cur; steps := steps + 1;
      end loop;
    end if;
  end if;
  -- Every company keeps at least one active admin.
  if tg_op = 'DELETE' or (tg_op = 'UPDATE' and old.access = 'admin' and old.active and (new.access <> 'admin' or not new.active)) then
    if old.access = 'admin' and old.active then
      select count(*) into admins from public.ascend_people where company_id = old.company_id and access = 'admin' and active and id <> old.id;
      if admins = 0 and exists (select 1 from public.ascend_companies where id = old.company_id) then
        raise exception 'A company keeps at least one admin';
      end if;
    end if;
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end $$;
drop trigger if exists ascend_people_guard on public.ascend_people;
create trigger ascend_people_guard before insert or update or delete on public.ascend_people for each row execute function public.ascend_people_guard();

-- Items: the author is the caller, a record never moves company or changes its author, and a stale write is refused.
create or replace function public.ascend_items_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    new.version := 1; new.created_at := now(); new.updated_at := now();
    if new.person_id is not null and not exists (select 1 from public.ascend_people p where p.id = new.person_id and p.company_id = new.company_id) then
      raise exception 'That person is not in this company';
    end if;
    if not exists (select 1 from public.ascend_people p where p.id = new.author_id and p.company_id = new.company_id) then
      raise exception 'The author is not in this company';
    end if;
    return new;
  end if;
  if new.company_id <> old.company_id or new.author_id <> old.author_id or new.person_id is distinct from old.person_id or new.kind <> old.kind then
    raise exception 'A record cannot change its company, author, person or kind';
  end if;
  if new.version <> old.version then raise exception 'stale write: someone saved this record after you opened it'; end if;
  new.version := old.version + 1; new.updated_at := now(); new.created_at := old.created_at;
  return new;
end $$;
drop trigger if exists ascend_items_guard on public.ascend_items;
create trigger ascend_items_guard before insert or update on public.ascend_items for each row execute function public.ascend_items_guard();

-- The trail: who did what, when. Nobody can edit or erase it.
create or replace function public.ascend_trail() returns trigger
language plpgsql security definer set search_path = public as $$
declare j jsonb;
begin
  if tg_op = 'DELETE' then j := to_jsonb(old); else j := to_jsonb(new); end if;
  insert into public.ascend_log (company_id, user_id, action, what, record_id, detail)
  values ((j->>'company_id')::uuid, auth.uid(), lower(tg_op), tg_table_name, (j->>'id')::uuid,
          case when tg_table_name = 'ascend_items' then jsonb_build_object('kind', j->'kind')
               else jsonb_build_object('email', j->'email', 'access', j->'access', 'active', j->'active') end);
  return null;
end $$;
drop trigger if exists ascend_people_trail on public.ascend_people;
create trigger ascend_people_trail after insert or update or delete on public.ascend_people for each row execute function public.ascend_trail();
drop trigger if exists ascend_items_trail on public.ascend_items;
create trigger ascend_items_trail after insert or update or delete on public.ascend_items for each row execute function public.ascend_trail();

-- ---------------------------------------------------------------- functions the app calls
-- An operator sets up a client company and its first admin in one step.
create or replace function public.ascend_create_company(p_name text, p_package text, p_admin_email text, p_admin_name text) returns uuid
language plpgsql security definer set search_path = public as $$
declare cid uuid;
begin
  if not public.ascend_is_operator() then raise exception 'Only DashRite sets up a company'; end if;
  insert into public.ascend_companies (name, package, created_by) values (p_name, coalesce(p_package, 'full'), auth.uid()) returning id into cid;
  insert into public.ascend_people (company_id, email, name, access) values (cid, lower(trim(p_admin_email)), p_admin_name, 'admin');
  insert into public.ascend_log (company_id, user_id, action, what, detail) values (cid, auth.uid(), 'insert', 'ascend_companies', jsonb_build_object('name', p_name, 'package', p_package));
  return cid;
end $$;

-- Links the signed-in user to every person record carrying their email. Returns how many were linked.
create or replace function public.ascend_claim() returns integer
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if auth.uid() is null or public.ascend_email() = '' then return 0; end if;
  perform set_config('ascend.claim', 'on', true);
  update public.ascend_people set user_id = auth.uid() where user_id is null and active and email = public.ascend_email();
  get diagnostics n = row_count;
  perform set_config('ascend.claim', '', true);
  return n;
end $$;

-- One anonymous answer per person per round.
create or replace function public.ascend_answer_survey(p_company uuid, p_round text, p_enps int, p_clarity int, p_workload int, p_support int) returns boolean
language plpgsql security definer set search_path = public as $$
declare me uuid; mgr uuid;
begin
  me := public.ascend_me(p_company);
  if me is null then raise exception 'Only people in this company answer its survey'; end if;
  insert into public.ascend_survey_taken (company_id, round, person_id) values (p_company, p_round, me);
  select manager_id into mgr from public.ascend_people where id = me;
  insert into public.ascend_survey_answers (company_id, round, team_of, enps, clarity, workload, support)
  values (p_company, p_round, mgr, p_enps, p_clarity, p_workload, p_support);
  return true;
exception when unique_violation then raise exception 'You have already answered this round';
end $$;

-- Results for a round: the whole company (admin or support) or one manager's team (that manager, someone above them, or an admin).
-- Fewer than five answers are held: the counts show, the scores read null.
create or replace function public.ascend_survey_results(p_company uuid, p_round text, p_team_of uuid default null)
returns table (answers integer, invited integer, enps integer, clarity numeric, workload numeric, support numeric, held boolean)
language plpgsql stable security definer set search_path = public as $$
declare n int; inv int; pro int; det int;
begin
  if p_team_of is null then
    if not (public.ascend_is_admin(p_company) or public.ascend_support(p_company)) then raise exception 'Company results are for the admin'; end if;
    select count(*) into inv from public.ascend_people where company_id = p_company and active;
  else
    if not (public.ascend_is_admin(p_company) or public.ascend_support(p_company) or public.ascend_me(p_company) = p_team_of or public.ascend_manages(p_company, p_team_of)) then
      raise exception 'Team results are for that team''s manager';
    end if;
    select count(*) into inv from public.ascend_people where company_id = p_company and active and manager_id = p_team_of;
  end if;
  select count(*), count(*) filter (where a.enps >= 9), count(*) filter (where a.enps <= 6)
    into n, pro, det
    from public.ascend_survey_answers a where a.company_id = p_company and a.round = p_round and (p_team_of is null or a.team_of = p_team_of);
  answers := n; invited := inv; held := n < 5;
  if held then enps := null; clarity := null; workload := null; support := null; return next; return; end if;
  enps := round(100.0 * (pro - det) / n);
  select round(avg(a.clarity), 1), round(avg(a.workload), 1), round(avg(a.support), 1) into clarity, workload, support
    from public.ascend_survey_answers a where a.company_id = p_company and a.round = p_round and (p_team_of is null or a.team_of = p_team_of);
  return next;
end $$;

-- ---------------------------------------------------------------- row-level security
alter table public.ascend_operators      enable row level security;
alter table public.ascend_companies      enable row level security;
alter table public.ascend_people         enable row level security;
alter table public.ascend_items          enable row level security;
alter table public.ascend_survey_answers enable row level security;
alter table public.ascend_survey_taken   enable row level security;
alter table public.ascend_log            enable row level security;

drop policy if exists "operators: an operator reads the list" on public.ascend_operators;
create policy "operators: an operator reads the list" on public.ascend_operators for select to authenticated using (public.ascend_is_operator());

drop policy if exists "companies: members and DashRite read" on public.ascend_companies;
create policy "companies: members and DashRite read" on public.ascend_companies for select to authenticated
  using (public.ascend_is_member(id) or public.ascend_is_operator());
drop policy if exists "companies: DashRite adds" on public.ascend_companies;
create policy "companies: DashRite adds" on public.ascend_companies for insert to authenticated with check (public.ascend_is_operator());
drop policy if exists "companies: admin or DashRite changes" on public.ascend_companies;
create policy "companies: admin or DashRite changes" on public.ascend_companies for update to authenticated
  using (public.ascend_is_admin(id) or public.ascend_is_operator()) with check (public.ascend_is_admin(id) or public.ascend_is_operator());

drop policy if exists "people: the company reads its directory" on public.ascend_people;
create policy "people: the company reads its directory" on public.ascend_people for select to authenticated
  using (public.ascend_is_member(company_id) or public.ascend_is_operator() or user_id = auth.uid());
drop policy if exists "people: admin or DashRite adds" on public.ascend_people;
create policy "people: admin or DashRite adds" on public.ascend_people for insert to authenticated
  with check (public.ascend_is_admin(company_id) or public.ascend_is_operator());
drop policy if exists "people: admin or DashRite changes" on public.ascend_people;
create policy "people: admin or DashRite changes" on public.ascend_people for update to authenticated
  using (public.ascend_is_admin(company_id) or public.ascend_is_operator()) with check (public.ascend_is_admin(company_id) or public.ascend_is_operator());
drop policy if exists "people: admin or DashRite removes" on public.ascend_people;
create policy "people: admin or DashRite removes" on public.ascend_people for delete to authenticated
  using (public.ascend_is_admin(company_id) or public.ascend_is_operator());

drop policy if exists "items: who may read" on public.ascend_items;
create policy "items: who may read" on public.ascend_items for select to authenticated using (
  public.ascend_is_admin(company_id)
  or public.ascend_support(company_id)
  or author_id = public.ascend_me(company_id)
  or (person_id is not null and public.ascend_manages(company_id, person_id))
  or (person_id = public.ascend_me(company_id) and not (kind = 'review' and coalesce(data->>'shared', 'false') <> 'true'))
  or (kind = 'praise' and public.ascend_is_member(company_id))
  or (kind = 'goal' and data->>'level' in ('company', 'team') and public.ascend_is_member(company_id))
);
drop policy if exists "items: who may write" on public.ascend_items;
create policy "items: who may write" on public.ascend_items for insert to authenticated with check (
  author_id = public.ascend_me(company_id) and (
    (kind = 'goal' and data->>'level' = 'company' and public.ascend_is_admin(company_id))
    or (kind = 'praise' and person_id is not null)
    or (kind <> 'praise' and not (kind = 'goal' and data->>'level' = 'company')
        and (person_id = public.ascend_me(company_id) or public.ascend_manages(company_id, person_id) or public.ascend_is_admin(company_id))
        and not (kind = 'review' and person_id = public.ascend_me(company_id) and coalesce(data->>'type', 'self') <> 'self'))
  )
);
drop policy if exists "items: the author or the admin changes" on public.ascend_items;
create policy "items: the author or the admin changes" on public.ascend_items for update to authenticated
  using (author_id = public.ascend_me(company_id) or public.ascend_is_admin(company_id))
  with check (author_id = public.ascend_me(company_id) or public.ascend_is_admin(company_id));
drop policy if exists "items: the author or the admin removes" on public.ascend_items;
create policy "items: the author or the admin removes" on public.ascend_items for delete to authenticated
  using (author_id = public.ascend_me(company_id) or public.ascend_is_admin(company_id));

-- Survey tables: no direct reads or writes from the browser; only the two functions above touch them.
drop policy if exists "log: admin reads" on public.ascend_log;
create policy "log: admin reads" on public.ascend_log for select to authenticated using (public.ascend_is_admin(company_id) or public.ascend_is_operator());

revoke all on public.ascend_survey_answers, public.ascend_survey_taken from anon, authenticated;
revoke insert, update, delete, truncate on public.ascend_log from anon, authenticated;
revoke insert, update, delete, truncate on public.ascend_operators from anon, authenticated;
revoke all on public.ascend_companies, public.ascend_people, public.ascend_items from anon;
revoke execute on function public.ascend_create_company(text, text, text, text), public.ascend_claim(),
  public.ascend_answer_survey(uuid, text, int, int, int, int), public.ascend_survey_results(uuid, text, uuid) from anon, public;
grant execute on function public.ascend_create_company(text, text, text, text), public.ascend_claim(),
  public.ascend_answer_survey(uuid, text, int, int, int, int), public.ascend_survey_results(uuid, text, uuid) to authenticated;
