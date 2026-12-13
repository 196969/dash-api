-- Item 578 · Dash Ascend, the Founders 72 review (13 Dec 2026). Runs after 007_ascend_v3.sql, in the Supabase SQL editor. Re-runnable.
-- 1. Private feedback: anyone in the company gives feedback to a colleague or asks a colleague for it. Feedback is read by the
--    person it is about, their managers, the admin and its writer; never by the rest of the company.
-- 2. Company settings checked by the guard: the review cycle the admin opens (name and due date) and the email switch.
-- 3. Email: each person may turn their reminders off; a send log keeps every reminder and invite to once a person a period.

-- ---------------------------------------------------------------- 1 · feedback
alter table public.ascend_items drop constraint if exists ascend_items_kind_check;
alter table public.ascend_items add constraint ascend_items_kind_check check (kind in ('checkin','update','goal','review','praise','plan','feedback'));

drop policy if exists "items: who may write" on public.ascend_items;
create policy "items: who may write" on public.ascend_items for insert to authenticated with check (
  author_id = public.ascend_me(company_id) and (
    (kind = 'goal' and data->>'level' = 'company' and public.ascend_is_admin(company_id))
    or (kind = 'praise' and person_id is not null)
    or (kind = 'feedback' and person_id is not null and person_id <> public.ascend_me(company_id) and coalesce(data->>'type', 'given') in ('given', 'request'))
    or (kind not in ('praise', 'feedback') and not (kind = 'goal' and data->>'level' = 'company')
        and (person_id = public.ascend_me(company_id) or public.ascend_manages(company_id, person_id) or public.ascend_is_admin(company_id))
        and not (kind = 'review' and person_id = public.ascend_me(company_id) and coalesce(data->>'type', 'self') <> 'self'))
  )
);

-- ---------------------------------------------------------------- 2 · settings (replaces the 007 guard; keeps every 007 rule)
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
  if new.settings ? 'emails' and jsonb_typeof(new.settings->'emails') <> 'boolean' then raise exception 'Email reminders are on or off'; end if;
  if new.settings ? 'cycle' and jsonb_typeof(new.settings->'cycle') <> 'null' then
    if jsonb_typeof(new.settings->'cycle') <> 'object'
       or coalesce(length(trim(new.settings->'cycle'->>'name')), 0) not between 1 and 40
       or coalesce(new.settings->'cycle'->>'due', '') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then
      raise exception 'A review cycle needs a name (up to 40 letters) and a due date';
    end if;
    perform (new.settings->'cycle'->>'due')::date;   -- a date that does not exist is refused here
  end if;
  return new;
end $$;
drop trigger if exists ascend_company_guard on public.ascend_companies;
create trigger ascend_company_guard before update on public.ascend_companies for each row execute function public.ascend_company_guard();

-- ---------------------------------------------------------------- 3 · email
alter table public.ascend_people add column if not exists email_reminders boolean not null default true;

-- A person turns their own reminders on or off (never anyone else's).
create or replace function public.ascend_set_reminders(p_company uuid, p_on boolean) returns boolean
language plpgsql security definer set search_path = public as $$
declare me uuid;
begin
  me := public.ascend_me(p_company);
  if me is null then raise exception 'You are not a person in this company'; end if;
  update public.ascend_people set email_reminders = coalesce(p_on, true) where id = me;
  return coalesce(p_on, true);
end $$;

-- What was sent: one row a person, kind and period, so a reminder or invite goes out at most once however often the run is called.
create table if not exists public.ascend_mail_log (
  company_id  uuid not null references public.ascend_companies (id) on delete cascade,
  person_id   uuid not null references public.ascend_people (id) on delete cascade,
  kind        text not null check (kind in ('invite','checkin','survey','review')),
  period      text not null check (length(period) between 4 and 40),
  sent_at     timestamptz not null default now(),
  primary key (company_id, person_id, kind, period)
);
alter table public.ascend_mail_log enable row level security;
revoke all on public.ascend_mail_log from anon, authenticated;

revoke execute on function public.ascend_set_reminders(uuid, boolean) from anon, public;
grant execute on function public.ascend_set_reminders(uuid, boolean) to authenticated;
