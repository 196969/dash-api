-- Item 592 · Dash Ascend additions (13 Dec 2026, Master Standalone Build Brief Revision 2). Runs after 012_ascend_push.sql and
-- 013_dash_core.sql, in the Supabase SQL editor. Re-runnable.
-- Dash People merged into Dash Ascend: Ascend now holds 1:1 agendas, time off (in hours), policy acknowledgments, offboarding,
-- the HR compliance calendar and the OSHA safety log (300, 300A, 301). Pulse surveys and praise were already here (004, 008).
-- Pay never appears in Ascend: pay bands and pay runs live in Dash Books, and a record carrying a pay or identity field is refused.

-- ---------------------------------------------------------------- 1 · the new kinds
alter table public.ascend_items drop constraint if exists ascend_items_kind_check;
alter table public.ascend_items add constraint ascend_items_kind_check check (kind in
  ('checkin','update','goal','review','praise','plan','feedback','oneonone','timeoff','ack','offboard','hrdate','safety'));

-- A record is about a person, except a company goal, a compliance date and a safety-log entry (whose employee name is kept in the
-- record itself, so a privacy case can read "Privacy case" as OSHA requires).
alter table public.ascend_items drop constraint if exists ascend_items_check;
alter table public.ascend_items drop constraint if exists ascend_items_person_check;
alter table public.ascend_items add constraint ascend_items_person_check check (
  person_id is not null or (kind = 'goal' and data->>'level' = 'company') or kind in ('hrdate','safety'));

-- ---------------------------------------------------------------- 2 · who may write
drop policy if exists "items: who may write" on public.ascend_items;
create policy "items: who may write" on public.ascend_items for insert to authenticated with check (
  author_id = public.ascend_me(company_id) and (
    (kind = 'goal' and data->>'level' = 'company' and public.ascend_is_admin(company_id))
    or (kind in ('hrdate','safety') and person_id is null and public.ascend_is_admin(company_id))
    or (kind = 'praise' and person_id is not null)
    or (kind = 'feedback' and person_id is not null and person_id <> public.ascend_me(company_id) and coalesce(data->>'type', 'given') in ('given', 'request'))
    or (kind = 'ack' and person_id = public.ascend_me(company_id))
    or (kind = 'offboard' and person_id is not null and person_id <> public.ascend_me(company_id)
        and (public.ascend_manages(company_id, person_id) or public.ascend_is_admin(company_id)))
    or (kind not in ('praise','feedback','ack','offboard','hrdate','safety') and not (kind = 'goal' and data->>'level' = 'company')
        and (person_id = public.ascend_me(company_id) or public.ascend_manages(company_id, person_id) or public.ascend_is_admin(company_id))
        and not (kind = 'review' and person_id = public.ascend_me(company_id) and coalesce(data->>'type', 'self') <> 'self'))
  )
);

-- A manager decides the time off of the people they manage (the request's author is the employee).
drop policy if exists "items: a manager decides time off" on public.ascend_items;
create policy "items: a manager decides time off" on public.ascend_items for update to authenticated
  using (kind = 'timeoff' and person_id is not null and public.ascend_manages(company_id, person_id))
  with check (kind = 'timeoff' and person_id is not null and public.ascend_manages(company_id, person_id));
-- A manager keeps the 1:1 agenda of a report even when the report opened it.
drop policy if exists "items: a manager keeps the 1:1 agenda" on public.ascend_items;
create policy "items: a manager keeps the 1:1 agenda" on public.ascend_items for update to authenticated
  using (kind = 'oneonone' and person_id is not null and public.ascend_manages(company_id, person_id))
  with check (kind = 'oneonone' and person_id is not null and public.ascend_manages(company_id, person_id));
-- The person a 1:1 is about adds to the agenda too.
drop policy if exists "items: the person adds to their 1:1 agenda" on public.ascend_items;
create policy "items: the person adds to their 1:1 agenda" on public.ascend_items for update to authenticated
  using (kind = 'oneonone' and person_id = public.ascend_me(company_id))
  with check (kind = 'oneonone' and person_id = public.ascend_me(company_id));

-- ---------------------------------------------------------------- 3 · the record rules
create or replace function public.ascend_v6_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare k text; h numeric; decider boolean;
begin
  -- Pay and identity never enter Ascend, at any depth of the record's top level.
  for k in select jsonb_object_keys(new.data) loop
    if lower(k) in ('pay','salary','wage','wages','rate','hourly_rate','pay_rate','compensation','comp','bonus','ssn','sin','tin','ein',
                    'bank','bank_account','account_number','routing','routing_number','iban','tax_id') then
      raise exception 'Pay and identity numbers are not kept in Dash Ascend; pay lives in Dash Books';
    end if;
  end loop;

  if new.kind = 'timeoff' then
    begin h := (new.data->>'hours')::numeric; exception when others then h := null; end;
    if h is null or h <= 0 or h > 2080 then raise exception 'Time off is recorded in hours, more than 0 and at most 2,080'; end if;
    if coalesce(new.data->>'from', '') = '' then raise exception 'Time off needs its first day'; end if;
    if coalesce(new.data->>'status', 'requested') not in ('requested','approved','declined','cancelled') then raise exception 'Unknown time-off status'; end if;
    decider := coalesce(public.ascend_is_admin(new.company_id) or public.ascend_manages(new.company_id, new.person_id), false);
    if tg_op = 'INSERT' then
      if new.person_id is not distinct from public.ascend_me(new.company_id) and not decider and coalesce(new.data->>'status', 'requested') <> 'requested' then
        raise exception 'A request starts as requested; the manager approves it';
      end if;
      new.data := jsonb_set(new.data, '{status}', to_jsonb(coalesce(new.data->>'status', 'requested')));
    else
      if not decider and new.data->>'status' in ('approved','declined') and new.data->>'status' is distinct from old.data->>'status' then
        raise exception 'Only the manager or the admin approves or declines time off';
      end if;
      if not decider and old.data->>'status' in ('approved','declined') and (new.data - 'status') is distinct from (old.data - 'status') then
        raise exception 'A decided request is changed by the manager; cancel it instead';
      end if;
    end if;
  elsif new.kind = 'ack' then
    if tg_op = 'UPDATE' then raise exception 'A signed acknowledgment cannot be changed'; end if;
    if coalesce(new.data->>'policy', '') = '' or coalesce(new.data->>'version', '') = '' then
      raise exception 'An acknowledgment names the policy and its version';
    end if;
    new.data := jsonb_set(new.data, '{signed_at}', to_jsonb(now()));
  elsif new.kind = 'hrdate' then
    if coalesce(new.data->>'title', '') = '' or coalesce(new.data->>'due', '') = '' then raise exception 'A compliance date needs a title and a due date'; end if;
  elsif new.kind = 'safety' then
    if coalesce(new.data->>'date', '') = '' then raise exception 'A safety-log entry needs the date of the injury or illness'; end if;
    if coalesce(new.data->>'case_type', '') not in ('injury','skin','respiratory','poisoning','hearing','other_illness') then
      raise exception 'Case type is one of the OSHA 300 columns: injury, skin, respiratory, poisoning, hearing or other illness';
    end if;
    if coalesce(new.data->>'outcome', '') not in ('death','days_away','job_transfer','other_recordable') then
      raise exception 'Outcome is one of the OSHA 300 columns: death, days away, job transfer or restriction, or other recordable';
    end if;
    if coalesce((new.data->>'privacy_case')::boolean, false) then
      new.data := jsonb_set(new.data, '{employee}', '"Privacy case"');
    elsif coalesce(new.data->>'employee', '') = '' then
      raise exception 'Name the employee, or mark it a privacy case';
    end if;
  elsif new.kind = 'offboard' then
    if coalesce(new.data->>'last_day', '') = '' then raise exception 'Offboarding needs the last day'; end if;
  elsif new.kind = 'oneonone' then
    if coalesce(new.data->>'date', '') = '' then raise exception 'A 1:1 needs its date'; end if;
  end if;
  return new;
end $$;
drop trigger if exists ascend_items_v6 on public.ascend_items;
create trigger ascend_items_v6 before insert or update on public.ascend_items for each row execute function public.ascend_v6_guard();

-- ---------------------------------------------------------------- 4 · the compliance calendar and the 300A summary
-- Dates due within p_days, overdue first. For the admin (and DashRite support, read-only).
create or replace function public.ascend_hr_due(p_company uuid, p_days int default 60)
returns table (id uuid, title text, due date, owner text, overdue boolean)
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.ascend_is_admin(p_company) or public.ascend_support(p_company), false) then raise exception 'The compliance calendar is for the admin'; end if;
  return query select i.id, i.data->>'title', (i.data->>'due')::date, i.data->>'owner', (i.data->>'due')::date < current_date
    from public.ascend_items i
   where i.company_id = p_company and i.kind = 'hrdate' and coalesce(i.data->>'done', 'false') <> 'true'
     and (i.data->>'due')::date <= current_date + greatest(p_days, 0)
   order by (i.data->>'due')::date;
end $$;

-- The OSHA 300A annual summary for a calendar year: case counts by outcome and type, and days away and on restriction.
create or replace function public.ascend_osha_300a(p_company uuid, p_year int)
returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb;
begin
  if not coalesce(public.ascend_is_admin(p_company) or public.ascend_support(p_company), false) then raise exception 'The safety log is for the admin'; end if;
  select jsonb_build_object(
    'year', p_year,
    'deaths', count(*) filter (where data->>'outcome' = 'death'),
    'days_away_cases', count(*) filter (where data->>'outcome' = 'days_away'),
    'transfer_cases', count(*) filter (where data->>'outcome' = 'job_transfer'),
    'other_cases', count(*) filter (where data->>'outcome' = 'other_recordable'),
    'days_away', coalesce(sum(nullif(data->>'days_away', '')::numeric), 0),
    'days_restricted', coalesce(sum(nullif(data->>'days_restricted', '')::numeric), 0),
    'injury', count(*) filter (where data->>'case_type' = 'injury'),
    'skin', count(*) filter (where data->>'case_type' = 'skin'),
    'respiratory', count(*) filter (where data->>'case_type' = 'respiratory'),
    'poisoning', count(*) filter (where data->>'case_type' = 'poisoning'),
    'hearing', count(*) filter (where data->>'case_type' = 'hearing'),
    'other_illness', count(*) filter (where data->>'case_type' = 'other_illness'))
    into r
    from public.ascend_items where company_id = p_company and kind = 'safety' and extract(year from (data->>'date')::date) = p_year;
  return r;
end $$;

-- Hours of approved time off a person has taken in a calendar year (the person, their managers, the admin).
create or replace function public.ascend_timeoff_hours(p_company uuid, p_person uuid, p_year int)
returns numeric
language plpgsql stable security definer set search_path = public as $$
declare h numeric;
begin
  if not coalesce(public.ascend_is_admin(p_company) or public.ascend_support(p_company) or public.ascend_me(p_company) = p_person or public.ascend_manages(p_company, p_person), false) then
    raise exception 'Time off is read by the person, their managers and the admin';
  end if;
  select coalesce(sum((data->>'hours')::numeric), 0) into h from public.ascend_items
   where company_id = p_company and person_id = p_person and kind = 'timeoff' and data->>'status' = 'approved'
     and extract(year from (data->>'from')::date) = p_year;
  return h;
end $$;

revoke execute on function public.ascend_hr_due(uuid, int), public.ascend_osha_300a(uuid, int), public.ascend_timeoff_hours(uuid, uuid, int), public.ascend_v6_guard() from anon, public;
grant execute on function public.ascend_hr_due(uuid, int), public.ascend_osha_300a(uuid, int), public.ascend_timeoff_hours(uuid, uuid, int) to authenticated;
