-- Item 577 · Dash Ascend, the model standalone (13 Dec 2026). Runs after 005_ascend_v2.sql (ran on the live database 13 Dec 2026 as 006_ascend_v3.sql), in the Supabase SQL editor. Re-runnable.
-- 1. Retention: a person's leaving day is kept (left_at), so the Manager Effectiveness Score can read leavers over headcount.
-- 2. Upward reviews: a person reviews their own manager twice a year. Anonymous like the survey: the answer table keeps no person,
--    and results are held until three people have answered.
-- 3. The survey question bank: the admin adds up to three questions from a fixed bank to the monthly survey.
-- 4. Company settings (survey questions, Ascend Assist switch), checked by the company guard.
-- 5. Invite-only sign-up: a Before User Created hook refuses a Dash Ascend sign-up for an email no company has listed.

-- ---------------------------------------------------------------- 1 · leaving day
alter table public.ascend_people add column if not exists left_at timestamptz;
create or replace function public.ascend_people_left() returns trigger
language plpgsql set search_path = public as $$
begin
  if tg_op = 'INSERT' then new.left_at := case when new.active then null else now() end; return new; end if;
  if old.active and not new.active then new.left_at := now(); end if;
  if not old.active and new.active then new.left_at := null; end if;
  if old.active = new.active then new.left_at := old.left_at; end if;   -- set by the switch only, never by hand
  return new;
end $$;
drop trigger if exists ascend_people_left on public.ascend_people;
create trigger ascend_people_left before insert or update on public.ascend_people for each row execute function public.ascend_people_left();

-- ---------------------------------------------------------------- 3 · the survey bank and 4 · company settings
create or replace function public.ascend_bank() returns text[] language sql immutable as $$
  select array['tools','recognised','growth','trust','teamwork','purpose','feedback','stay','wellbeing','inclusion']::text[] $$;
alter table public.ascend_companies add column if not exists settings jsonb not null default '{}'::jsonb;

create or replace function public.ascend_company_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare k text; n int;
begin
  if (new.package is distinct from old.package or new.active is distinct from old.active or new.created_by is distinct from old.created_by)
     and not public.ascend_is_operator() then
    raise exception 'The package and pause are set by DashRite';
  end if;
  if length(trim(new.name)) = 0 then raise exception 'The company needs a name'; end if;
  new.name := trim(new.name);
  if new.settings is null or jsonb_typeof(new.settings) <> 'object' then raise exception 'Settings must be a set of named values'; end if;
  if new.settings ? 'survey_extra' then
    if jsonb_typeof(new.settings->'survey_extra') <> 'array' then raise exception 'Survey questions must be a list'; end if;
    n := jsonb_array_length(new.settings->'survey_extra');
    if n > 3 then raise exception 'At most three bank questions a survey'; end if;
    for k in select jsonb_array_elements_text(new.settings->'survey_extra') loop
      if not (k = any (public.ascend_bank())) then raise exception 'That question is not in the bank: %', k; end if;
    end loop;
  end if;
  if new.settings ? 'assist' and jsonb_typeof(new.settings->'assist') <> 'boolean' then raise exception 'Assist is on or off'; end if;
  return new;
end $$;
drop trigger if exists ascend_company_guard on public.ascend_companies;
create trigger ascend_company_guard before update on public.ascend_companies for each row execute function public.ascend_company_guard();

alter table public.ascend_survey_answers add column if not exists more jsonb not null default '{}'::jsonb;

-- One anonymous answer per person per round, with the company's bank questions (1 to 5 each).
create or replace function public.ascend_answer_survey2(p_company uuid, p_round text, p_enps int, p_clarity int, p_workload int, p_support int, p_more jsonb)
returns boolean language plpgsql security definer set search_path = public as $$
declare me uuid; mgr uuid; chosen jsonb; k text; v jsonb; clean jsonb := '{}'::jsonb;
begin
  me := public.ascend_me(p_company);
  if me is null then raise exception 'Only people in this company answer its survey'; end if;
  select coalesce(settings->'survey_extra', '[]'::jsonb) into chosen from public.ascend_companies where id = p_company;
  if p_more is not null and jsonb_typeof(p_more) = 'object' then
    for k, v in select * from jsonb_each(p_more) loop
      if not chosen ? k then raise exception 'That question is not on this survey: %', k; end if;
      if jsonb_typeof(v) <> 'number' or (v::text)::numeric not in (1,2,3,4,5) then raise exception 'Each answer is 1 to 5'; end if;
      clean := clean || jsonb_build_object(k, (v::text)::int);
    end loop;
  end if;
  insert into public.ascend_survey_taken (company_id, round, person_id) values (p_company, p_round, me);
  select manager_id into mgr from public.ascend_people where id = me;
  insert into public.ascend_survey_answers (company_id, round, team_of, enps, clarity, workload, support, more)
  values (p_company, p_round, mgr, p_enps, p_clarity, p_workload, p_support, clean);
  return true;
exception when unique_violation then raise exception 'You have already answered this round';
end $$;

-- The bank questions' averages for a round, under the same reading rule and the same five-answer hold as the survey results.
create or replace function public.ascend_survey_more(p_company uuid, p_round text, p_team_of uuid default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r record; out jsonb := '{}'::jsonb; k text;
begin
  select * into r from public.ascend_survey_results(p_company, p_round, p_team_of);   -- raises for a reader who may not see these results
  if r.held then return null; end if;
  for k in select distinct jsonb_object_keys(a.more) from public.ascend_survey_answers a
           where a.company_id = p_company and a.round = p_round and (p_team_of is null or a.team_of = p_team_of) loop
    out := out || jsonb_build_object(k, (select round(avg((a.more->>k)::numeric), 1) from public.ascend_survey_answers a
           where a.company_id = p_company and a.round = p_round and (p_team_of is null or a.team_of = p_team_of) and a.more ? k));
  end loop;
  return out;
end $$;

-- ---------------------------------------------------------------- 2 · upward reviews
create table if not exists public.ascend_upward_answers (
  id          bigserial primary key,
  company_id  uuid not null references public.ascend_companies (id) on delete cascade,
  manager_id  uuid not null references public.ascend_people (id) on delete cascade,   -- the manager reviewed, never the reviewer
  round       text not null check (round ~ '^[0-9]{4}-H[12]$'),
  expect      integer not null check (expect between 1 and 5),     -- sets clear expectations and priorities
  feedback    integer not null check (feedback between 1 and 5),   -- gives useful, timely feedback
  growth      integer not null check (growth between 1 and 5),     -- helps me grow
  respect     integer not null check (respect between 1 and 5),    -- treats people with respect and keeps their word
  comment     text check (length(comment) <= 1000),
  answered_on date not null default current_date
);
create table if not exists public.ascend_upward_taken (
  company_id  uuid not null references public.ascend_companies (id) on delete cascade,
  round       text not null,
  person_id   uuid not null references public.ascend_people (id) on delete cascade,
  primary key (company_id, round, person_id)
);
alter table public.ascend_upward_answers enable row level security;
alter table public.ascend_upward_taken   enable row level security;
revoke all on public.ascend_upward_answers, public.ascend_upward_taken from anon, authenticated;

create or replace function public.ascend_answer_upward(p_company uuid, p_round text, p_expect int, p_feedback int, p_growth int, p_respect int, p_comment text)
returns boolean language plpgsql security definer set search_path = public as $$
declare me uuid; mgr uuid;
begin
  me := public.ascend_me(p_company);
  if me is null then raise exception 'Only people in this company give an upward review'; end if;
  select manager_id into mgr from public.ascend_people where id = me;
  if mgr is null then raise exception 'You have no manager to review'; end if;
  insert into public.ascend_upward_taken (company_id, round, person_id) values (p_company, p_round, me);
  insert into public.ascend_upward_answers (company_id, manager_id, round, expect, feedback, growth, respect, comment)
  values (p_company, mgr, p_round, p_expect, p_feedback, p_growth, p_respect, nullif(trim(coalesce(p_comment, '')), ''));
  return true;
exception when unique_violation then raise exception 'You have already reviewed your manager this round';
end $$;

-- Results for one manager and round: that manager, anyone above them, the admin, or DashRite with support access.
-- Fewer than three answers are held: the counts show, the scores and comments read null.
create or replace function public.ascend_upward_results(p_company uuid, p_round text, p_manager uuid)
returns table (answers integer, invited integer, average numeric, expect numeric, feedback numeric, growth numeric, respect numeric, comments text[], held boolean)
language plpgsql stable security definer set search_path = public as $$
declare n int;
begin
  if not (public.ascend_is_admin(p_company) or public.ascend_support(p_company) or public.ascend_me(p_company) = p_manager or public.ascend_manages(p_company, p_manager)) then
    raise exception 'Upward results are for that manager and the people above them';
  end if;
  select count(*) into n from public.ascend_upward_answers a where a.company_id = p_company and a.round = p_round and a.manager_id = p_manager;
  answers := n; held := n < 3;
  select count(*) into invited from public.ascend_people where company_id = p_company and active and manager_id = p_manager;
  if held then return next; return; end if;
  select round(avg((a.expect + a.feedback + a.growth + a.respect) / 4.0), 2), round(avg(a.expect), 1), round(avg(a.feedback), 1), round(avg(a.growth), 1), round(avg(a.respect), 1),
         array_remove(array_agg(a.comment order by random()), null)
    into average, expect, feedback, growth, respect, comments
    from public.ascend_upward_answers a where a.company_id = p_company and a.round = p_round and a.manager_id = p_manager;
  return next;
end $$;


-- What the caller has already done this round, for their "Needs you" list: { "survey": bool, "upward": bool }. Only their own.
create or replace function public.ascend_done(p_company uuid, p_round text, p_half text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me uuid;
begin
  me := public.ascend_me(p_company);
  if me is null then return jsonb_build_object('survey', false, 'upward', false); end if;
  return jsonb_build_object(
    'survey', exists (select 1 from public.ascend_survey_taken t where t.company_id = p_company and t.round = p_round and t.person_id = me),
    'upward', exists (select 1 from public.ascend_upward_taken t where t.company_id = p_company and t.round = p_half and t.person_id = me));
end $$;

-- ---------------------------------------------------------------- 5 · invite-only sign-up (Supabase Auth hook: Before User Created)
-- A sign-up from the Dash Ascend page carries user_metadata.app = 'ascend'. It goes ahead only for an email that a company has listed
-- (or a DashRite operator). Sign-ups from other Dash pages are not touched here. Row-level security still decides every read.
create or replace function public.dash_before_user_created(event jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare em text := lower(coalesce(event->'user'->>'email', ''));
begin
  if coalesce(event->'user'->'user_metadata'->>'app', '') <> 'ascend' then return '{}'::jsonb; end if;
  if exists (select 1 from public.ascend_operators o where o.email = em)
     or exists (select 1 from public.ascend_people p where p.email = em and p.active) then
    return '{}'::jsonb;
  end if;
  return jsonb_build_object('error', jsonb_build_object('http_code', 403,
    'message', 'This email is not on a Dash Ascend company list. Ask your company admin to add you.'));
end $$;

-- ---------------------------------------------------------------- grants
revoke execute on function public.ascend_answer_survey2(uuid, text, int, int, int, int, jsonb), public.ascend_survey_more(uuid, text, uuid),
  public.ascend_answer_upward(uuid, text, int, int, int, int, text), public.ascend_upward_results(uuid, text, uuid), public.ascend_done(uuid, text, text) from anon, public;
grant execute on function public.ascend_answer_survey2(uuid, text, int, int, int, int, jsonb), public.ascend_survey_more(uuid, text, uuid),
  public.ascend_answer_upward(uuid, text, int, int, int, int, text), public.ascend_upward_results(uuid, text, uuid), public.ascend_done(uuid, text, text) to authenticated;
revoke execute on function public.dash_before_user_created(jsonb) from anon, authenticated, public;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'supabase_auth_admin') then
    execute 'grant usage on schema public to supabase_auth_admin';
    execute 'grant execute on function public.dash_before_user_created(jsonb) to supabase_auth_admin';
  end if;
end $$;
