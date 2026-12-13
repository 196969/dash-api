-- Item 579 · Dash Ascend: onboarding details, team channels and Microsoft sign-in (13 Dec 2026). Runs after 009_publishing_signup.sql (keeps its Dash Publishing branch). Re-runnable.
-- 1. Worker details on each person: worker type, schedule, work mode, start date. Never pay and never a birth date: pay lives in
--    the Dash House's payroll, and age has no place in a performance system.
-- 2. Team channels: a company admin connects a Microsoft Teams or Slack channel. The address is a secret: it is written through a
--    function and read only by DashRite's server. Channel posts carry counts, never a person's words or who missed.
-- 3. The invite-only hook now also covers sign-ups through Microsoft: they too must be on a company list.

-- ---------------------------------------------------------------- 1 · worker details
alter table public.ascend_people add column if not exists worker_type text not null default 'employee';
alter table public.ascend_people add column if not exists schedule    text;
alter table public.ascend_people add column if not exists work_mode   text;
alter table public.ascend_people add column if not exists start_date  date;
alter table public.ascend_people drop constraint if exists ascend_people_worker_type_check;
alter table public.ascend_people add constraint ascend_people_worker_type_check check (worker_type in ('employee', 'contractor', 'fractional'));
alter table public.ascend_people drop constraint if exists ascend_people_schedule_check;
alter table public.ascend_people add constraint ascend_people_schedule_check check (schedule is null or schedule in ('full-time', 'part-time'));
alter table public.ascend_people drop constraint if exists ascend_people_work_mode_check;
alter table public.ascend_people add constraint ascend_people_work_mode_check check (work_mode is null or work_mode in ('remote', 'on-site', 'hybrid'));

-- ---------------------------------------------------------------- 2 · team channels
create table if not exists public.ascend_channels (
  company_id  uuid not null references public.ascend_companies (id) on delete cascade,
  kind        text not null check (kind in ('teams', 'slack')),
  url         text not null,
  set_by      uuid default auth.uid(),
  set_at      timestamptz not null default now(),
  primary key (company_id, kind)
);
alter table public.ascend_channels enable row level security;
revoke all on public.ascend_channels from anon, authenticated;

create table if not exists public.ascend_channel_log (
  company_id  uuid not null references public.ascend_companies (id) on delete cascade,
  kind        text not null,
  period      text not null,
  sent_at     timestamptz not null default now(),
  primary key (company_id, kind, period)
);
alter table public.ascend_channel_log enable row level security;
revoke all on public.ascend_channel_log from anon, authenticated;

-- The admin connects (or, with an empty address, disconnects) a channel. Only addresses from Teams workflows or Slack webhooks.
create or replace function public.ascend_set_channel(p_company uuid, p_kind text, p_url text) returns boolean
language plpgsql security definer set search_path = public as $$
declare u text := trim(coalesce(p_url, ''));
begin
  if not public.ascend_is_admin(p_company) then raise exception 'Only the company admin connects a channel'; end if;
  if p_kind not in ('teams', 'slack') then raise exception 'A channel is Teams or Slack'; end if;
  if u = '' then delete from public.ascend_channels where company_id = p_company and kind = p_kind; return false; end if;
  if p_kind = 'teams' and u !~* '^https://[a-z0-9.-]+\.(logic\.azure\.com|powerplatform\.com|office\.com|webhook\.office\.com)(:[0-9]+)?/' then
    raise exception 'That is not a Teams workflow address';
  end if;
  if p_kind = 'slack' and u !~ '^https://hooks\.slack\.com/services/' then raise exception 'That is not a Slack webhook address'; end if;
  insert into public.ascend_channels (company_id, kind, url) values (p_company, p_kind, u)
  on conflict (company_id, kind) do update set url = excluded.url, set_by = auth.uid(), set_at = now();
  return true;
end $$;

-- Which channels are connected: true or false only, never the address.
create or replace function public.ascend_channel_status(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.ascend_is_admin(p_company) then raise exception 'Only the company admin sees channels'; end if;
  return jsonb_build_object(
    'teams', exists (select 1 from public.ascend_channels where company_id = p_company and kind = 'teams'),
    'slack', exists (select 1 from public.ascend_channels where company_id = p_company and kind = 'slack'));
end $$;

revoke execute on function public.ascend_set_channel(uuid, text, text), public.ascend_channel_status(uuid) from anon, public;
grant execute on function public.ascend_set_channel(uuid, text, text), public.ascend_channel_status(uuid) to authenticated;

-- ---------------------------------------------------------------- 3 · the invite-only hook, Microsoft included
create or replace function public.dash_before_user_created(event jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare em text := lower(coalesce(event->'user'->>'email', ''));
        app text := coalesce(event->'user'->'user_metadata'->>'app', '');
        provider text := coalesce(event->'user'->'app_metadata'->>'provider', '');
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
  -- Dash Ascend: email links marked app = ascend, and every Microsoft sign-in (only Ascend offers Microsoft).
  if app = 'ascend' or provider = 'azure' then
    if exists (select 1 from public.ascend_operators o where o.email = em)
       or exists (select 1 from public.ascend_people p where p.email = em and p.active) then
      return '{}'::jsonb;
    end if;
    return jsonb_build_object('error', jsonb_build_object('http_code', 403,
      'message', 'This email is not on a Dash Ascend company list. Ask your company admin to add you.'));
  end if;
  return '{}'::jsonb;
end $$;
revoke execute on function public.dash_before_user_created(jsonb) from anon, authenticated, public;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'supabase_auth_admin') then
    execute 'grant execute on function public.dash_before_user_created(jsonb) to supabase_auth_admin';
  end if;
end $$;
