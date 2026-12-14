-- Item 599 · the Chief Executive People Officer and Dash Legal as the governing authority, built across the whole Dash ERP
-- (13 Dec 2026, the Chair's approval of 10:02 pm MT). Runs after 022_links_capture_sync_ascend.sql. Re-runnable.
-- Founders 72 applied as principles: nothing is sent, posted, filed or paid by any of this; every automatic record is a draft the
-- owner reviews, carries where it came from, is written to the link log, and each link can be switched off by the owner or an admin.
-- Dash keeps the record and the dates; licensed counsel advises and the owner acts. Nothing here is legal advice.
--   1  the new record kinds in Dash Legal (people and employment, states and compliance), Growth, Books, Learning and Development,
--      Mentorship, the Client Portal and Dash CRM, with who reads, writes and removes each
--   2  fourteen new automatic links between the apps (on the 022 link engine)
--   3  Dash Ascend's new kinds: onboarding, the manager's 30-60-90, the annual review, improvement plans, skill-will placements,
--      promotions, stay and exit interviews and applicant scorecards; exit interviews are read by the admin only, and a person
--      always reads their own skill-will placement and improvement plan
set client_min_messages = warning;

-- ---------------------------------------------------------------- 1 · the new kinds
insert into public.dash_kind_rules(product, kind, read_roles, write_roles, remove_roles) values
  ('legal','stateline', '{owner,admin,manager}', '{owner,admin}', '{owner,admin}'),
  ('legal','gate', '{owner,admin,manager}', '{owner,admin,manager}', '{owner,admin}'),
  ('legal','memo', '{owner,admin}', '{owner,admin}', '{owner,admin}'),
  ('legal','counsel', '{owner,admin}', '{owner,admin}', '{owner,admin}'),
  ('legal','classify', '{owner,admin}', '{owner,admin}', '{owner,admin}'),
  ('legal','policystep', '{owner,admin,manager}', '{owner,admin}', '{owner,admin}'),
  ('legal','cepo', '{owner,admin,manager}', '{owner,admin}', '{owner,admin}'),
  ('legal','workforce', '{owner,admin,manager}', '{owner,admin}', '{owner,admin}'),
  ('legal','succession', '{owner,admin}', '{owner,admin}', '{owner,admin}'),
  ('legal','hrplan', '{owner,admin,manager}', '{owner,admin}', '{owner,admin}'),
  ('legal','raci', '{owner,admin,manager,member}', '{owner,admin,manager}', '{owner,admin}'),
  ('legal','empdoc', '{owner,admin}', '{owner,admin}', '{owner,admin}'),
  ('growth','hirecamp', '{owner,admin,manager,member}', '{owner,admin,manager}', '{owner,admin}'),
  ('growth','applicant', '{owner,admin,manager}', '{owner,admin,manager}', '{owner,admin}'),
  ('books','paychange', '{owner,admin}', '{owner,admin}', '{owner,admin}'),
  ('books','finalpay', '{owner,admin}', '{owner,admin}', '{owner,admin}'),
  ('learn','tna', '{owner,admin,manager,member}', '{owner,admin,manager}', '{owner,admin}'),
  ('learn','devpath', '{owner,admin,manager,member}', '{owner,admin,manager}', '{owner,admin}'),
  ('mentor','buddy', '{owner,admin,manager,member}', '{owner,admin,manager}', '{owner,admin}'),
  ('portal','search', '{owner,admin,manager,member,guest}', '{owner,admin,manager}', '{owner,admin}'),
  ('portal','advisory', '{owner,admin,manager,member,guest}', '{owner,admin,manager,member,guest}', '{owner,admin}'),
  ('crm','staffing', '{owner,admin,manager}', '{owner,admin,manager}', '{owner,admin}')
on conflict (product, kind) do update set read_roles = excluded.read_roles, write_roles = excluded.write_roles, remove_roles = excluded.remove_roles;

-- ---------------------------------------------------------------- 2 · fourteen new links
--   crm_staffing_to_legal     people needed on signed work in Dash CRM → a line on the workforce plan in Dash Legal
--   legal_workforce_to_ascend a workforce line marked "Open the role in Ascend" → an open role in Dash Ascend hiring
--   growth_applicant_to_ascend a Growth applicant marked "Send to hiring" → an applicant on the matching open Ascend role
--   ascend_hire_onboard       an applicant marked Hired in Ascend → onboarding training in Learning and Development and a buddy
--                             request in Mentorship
--   ascend_hire_books         the same hire → a person on payroll in Dash Books, with no rate (the owner sets pay)
--   ascend_start_to_legal     onboarding started in a state → a legal gate check: Cleared only when that state's employer lines are
--                             all verified, otherwise Needs counsel
--   ascend_review_to_learn    a signed annual review with a development plan → a development path (devpath) in Learning and Development
--   ascend_promo_to_books     an approved promotion → a pay change in Dash Books waiting for the owner
--   ascend_risk_to_legal      a stay interview rating the person a high flight risk → a succession line in Dash Legal
--   ascend_exit_to_books      an offboarding started → a final-pay line in Dash Books, timed by the state line in Dash Legal
--   legal_policy_to_ascend    a policy published in Dash Legal → an HR date in Ascend to collect acknowledgments
--   legal_req_to_gate         a state requirement changed in Dash Legal → a gate check flagging everything that relies on it
--   legal_privacy_to_growth   a "Stop contacting me" privacy request in Dash Legal → the do-not-contact list in Dash Growth
--   portal_advisory_to_crm    an HR advisory request in the Client Portal → a task in Dash CRM
alter table public.dash_link_settings drop constraint if exists dash_link_settings_rule_check;
alter table public.dash_link_settings add constraint dash_link_settings_rule_check check (rule in (
  'growth_to_crm','crm_won_to_books','crm_won_to_portal','books_to_portal','learn_to_ascend','ascend_to_books',
  'crm_staffing_to_legal','legal_workforce_to_ascend','growth_applicant_to_ascend','ascend_hire_onboard','ascend_hire_books','ascend_start_to_legal',
  'ascend_review_to_learn','ascend_promo_to_books','ascend_risk_to_legal','ascend_exit_to_books','legal_policy_to_ascend','legal_req_to_gate',
  'legal_privacy_to_growth','portal_advisory_to_crm'));
create or replace function public.dash_link_rules() returns text[] language sql immutable as $$
  select array['growth_to_crm','crm_won_to_books','crm_won_to_portal','books_to_portal','learn_to_ascend','ascend_to_books',
  'crm_staffing_to_legal','legal_workforce_to_ascend','growth_applicant_to_ascend','ascend_hire_onboard','ascend_hire_books','ascend_start_to_legal',
  'ascend_review_to_learn','ascend_promo_to_books','ascend_risk_to_legal','ascend_exit_to_books','legal_policy_to_ascend','legal_req_to_gate',
  'legal_privacy_to_growth','portal_advisory_to_crm'] $$;
create or replace function public.dash_links_read(c uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if coalesce(public.core_role(c), '') not in ('owner','admin','manager','support') then raise exception 'Links are read by managers and above'; end if;
  return jsonb_build_object(
    'rules', (select jsonb_agg(jsonb_build_object('rule', r, 'on', public.dash_link_on(c, r))) from unnest(public.dash_link_rules()) r),
    'log', coalesce((select jsonb_agg(jsonb_build_object('rule', rule, 'at', at, 'note', note) order by at desc) from (select * from public.dash_link_log where company = c order by at desc limit 50) z), '[]'::jsonb));
end $$;
create or replace function public.dash_link_set(c uuid, r text, turn_on boolean) returns void
language plpgsql volatile security definer set search_path = public as $$
begin
  if public.core_role(c) not in ('owner','admin') then raise exception 'Only the owner or an admin switches a link'; end if;
  if not (r = any(public.dash_link_rules())) then raise exception 'Unknown link'; end if;
  insert into public.dash_link_settings(company, rule, on_) values (c, r, turn_on)
    on conflict (company, rule) do update set on_ = excluded.on_, changed_by = public.core_me(), changed_at = now();
  insert into public.dash_audit(company, who, what) values (c, public.core_me(), 'Link ' || r || ' switched ' || case when turn_on then 'on' else 'off' end);
end $$;

-- A link fires once per source record (the log's unique index), except a changed requirement, which is logged each time it changes.
create or replace function public.dash_link_once(c uuid, r text, s uuid) returns boolean language sql stable security definer set search_path = public as $$
  select public.dash_link_on(c, r) and not exists (select 1 from public.dash_link_log where company = c and rule = r and source = s and target is not null) $$;
-- The Ascend company joined to a Dash Core company, and an admin who authors what a link writes into Ascend.
create or replace function public.dash_ascend_of(c uuid) returns uuid language sql stable security definer set search_path = public as $$
  select id from public.ascend_companies where core_company = c limit 1 $$;
create or replace function public.dash_ascend_admin(a uuid) returns uuid language sql stable security definer set search_path = public as $$
  select id from public.ascend_people where company_id = a and active and access = 'admin' order by created_at limit 1 $$;
-- A state is cleared for hiring only when its employer lines in Dash Legal are all sourced and verified.
create or replace function public.dash_state_cleared(c uuid, st text) returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.dash_items where company = c and product = 'legal' and kind = 'stateline' and lower(data->>'state') = lower(st))
     and not exists (select 1 from public.dash_items where company = c and product = 'legal' and kind = 'stateline' and lower(data->>'state') = lower(st)
       and data->>'area' in ('Employer registration','Wage and hour','Hiring laws','Notices and posters')
       and (coalesce(data->>'src','') = '' or coalesce(data->>'verified','') = '')) $$;

create or replace function public.dash_items_links599() returns trigger
language plpgsql security definer set search_path = public as $$
declare d jsonb := new.data; o jsonb := case when tg_op = 'UPDATE' then old.data else '{}'::jsonb end; t uuid; ac uuid; adm uuid; x record;
begin
  if coalesce(current_setting('dash.link', true), '') = 'on' then return null; end if;   -- a link never sets off another link
  -- crm_staffing_to_legal
  if new.product = 'crm' and new.kind = 'staffing' and tg_op = 'INSERT' and public.dash_holds(new.company, 'legal') and public.dash_link_once(new.company, 'crm_staffing_to_legal', new.id) then
    t := public.dash_link_put(new.company, 'legal', 'workforce', jsonb_strip_nulls(jsonb_build_object('role', d->>'role', 'state', d->>'state', 'quarter', d->>'quarter', 'need', coalesce(d->>'need', '1'),
           'have', '0', 'type', d->>'type', 'from', 'Signed work (CRM)', 'cleared', case when public.dash_state_cleared(new.company, coalesce(d->>'state', '')) then 'Yes' else 'Blind' end, 'linked_from', 'Dash CRM')));
    insert into public.dash_link_log(company, rule, source, target, note) values (new.company, 'crm_staffing_to_legal', new.id, t, coalesce(d->>'role', 'A role') || ' added to the workforce plan from signed work');
  end if;
  -- legal_workforce_to_ascend
  if new.product = 'legal' and new.kind = 'workforce' and d->>'open' = 'Open the role in Ascend' and coalesce(o->>'open', '') <> 'Open the role in Ascend'
     and public.dash_holds(new.company, 'ascend') and public.dash_link_once(new.company, 'legal_workforce_to_ascend', new.id) then
    ac := public.dash_ascend_of(new.company); adm := public.dash_ascend_admin(ac);
    if ac is null or adm is null then
      insert into public.dash_link_log(company, rule, source, target, note) values (new.company, 'legal_workforce_to_ascend', new.id, null, 'No Dash Ascend admin to open the role');
    else
      perform set_config('dash.link', 'on', true);
      insert into public.ascend_items(company_id, kind, person_id, author_id, data) values (ac, 'opening', null, adm, jsonb_build_object('role', coalesce(d->>'role', 'A role'), 'team', '', 'manager', '',
        'target', '', 'opened', current_date::text, 'status', 'Open', 'applicants', '[]'::jsonb, 'state', d->>'state', 'source', 'Dash Legal workforce plan')) returning id into t;
      perform set_config('dash.link', '', true);
      insert into public.dash_link_log(company, rule, source, target, note) values (new.company, 'legal_workforce_to_ascend', new.id, t, coalesce(d->>'role', 'A role') || ' opened in Dash Ascend hiring');
    end if;
  end if;
  -- growth_applicant_to_ascend
  if new.product = 'growth' and new.kind = 'applicant' and d->>'status' = 'Send to hiring' and coalesce(o->>'status', '') <> 'Send to hiring'
     and public.dash_holds(new.company, 'ascend') and public.dash_link_once(new.company, 'growth_applicant_to_ascend', new.id) then
    ac := public.dash_ascend_of(new.company);
    select id into t from public.ascend_items where company_id = ac and kind = 'opening' and lower(btrim(data->>'role')) = lower(btrim(coalesce(d->>'role', ''))) and coalesce(data->>'status', '') not in ('Filled','Closed') order by created_at desc limit 1;
    if t is null then
      insert into public.dash_link_log(company, rule, source, target, note) values (new.company, 'growth_applicant_to_ascend', new.id, null, 'No open Ascend role named ' || coalesce(d->>'role', '?'));
    else
      perform set_config('dash.link', 'on', true);
      update public.ascend_items set data = jsonb_set(data, '{applicants}', coalesce(data->'applicants', '[]'::jsonb) || jsonb_build_array(jsonb_build_object('name', d->>'name', 'stage', 'Applied', 'source', 'Dash Growth')))
        where id = t;
      perform set_config('dash.link', '', true);
      insert into public.dash_link_log(company, rule, source, target, note) values (new.company, 'growth_applicant_to_ascend', new.id, t, coalesce(d->>'name', '') || ' added to the ' || coalesce(d->>'role', '') || ' role in Ascend');
    end if;
  end if;
  -- legal_policy_to_ascend
  if new.product = 'legal' and new.kind = 'policystep' and coalesce(d->>'published', '') <> '' and coalesce(o->>'published', '') = ''
     and public.dash_holds(new.company, 'ascend') and public.dash_link_once(new.company, 'legal_policy_to_ascend', new.id) then
    ac := public.dash_ascend_of(new.company); adm := public.dash_ascend_admin(ac);
    if ac is not null and adm is not null then
      perform set_config('dash.link', 'on', true);
      insert into public.ascend_items(company_id, kind, person_id, author_id, data) values (ac, 'hrdate', null, adm, jsonb_build_object('title', 'Collect acknowledgments: ' || coalesce(d->>'policy', 'a policy'),
        'due', (current_date + 14)::text, 'owner', 'Admin', 'done', false, 'source', 'Dash Legal')) returning id into t;
      perform set_config('dash.link', '', true);
      insert into public.dash_link_log(company, rule, source, target, note) values (new.company, 'legal_policy_to_ascend', new.id, t, coalesce(d->>'policy', 'A policy') || ' published; acknowledgments due in Ascend');
    end if;
  end if;
  -- legal_req_to_gate (each change is logged)
  if new.product = 'legal' and new.kind = 'stateline' and tg_op = 'UPDATE' and public.dash_link_on(new.company, 'legal_req_to_gate')
     and (coalesce(d->>'req', '') <> coalesce(o->>'req', '') or coalesce(d->>'status', '') <> coalesce(o->>'status', '') or coalesce(d->>'src', '') <> coalesce(o->>'src', '')) then
    t := public.dash_link_put(new.company, 'legal', 'gate', jsonb_build_object('action', 'A requirement changed', 'what', coalesce(d->>'state', '') || ' · ' || coalesce(d->>'area', ''), 'states', d->>'state',
           'date', current_date::text, 'outcome', 'Needs counsel', 'rule', coalesce(d->>'req', ''), 'linked_from', 'Dash Legal'));
    insert into public.dash_link_log(company, rule, source, target, note) values (new.company, 'legal_req_to_gate', new.id, null, 'Requirement changed for ' || coalesce(d->>'state', '?') || ' (' || coalesce(d->>'area', '') || '); gate check ' || t::text);
  end if;
  -- legal_privacy_to_growth
  if new.product = 'legal' and new.kind = 'privacy' and d->>'kind' = 'Stop contacting me' and coalesce(o->>'kind', '') <> 'Stop contacting me'
     and public.dash_holds(new.company, 'growth') and public.dash_link_once(new.company, 'legal_privacy_to_growth', new.id) then
    t := public.dash_link_put(new.company, 'growth', 'dnc', jsonb_strip_nulls(jsonb_build_object('who', d->>'who', 'email', nullif(lower(btrim(coalesce(d->>'email', ''))), ''), 'source', 'Privacy request', 'date', current_date::text, 'linked_from', 'Dash Legal')));
    insert into public.dash_link_log(company, rule, source, target, note) values (new.company, 'legal_privacy_to_growth', new.id, t, coalesce(d->>'who', '') || ' added to the do-not-contact list');
  end if;
  -- portal_advisory_to_crm
  if new.product = 'portal' and new.kind = 'advisory' and tg_op = 'INSERT' and public.dash_holds(new.company, 'crm') and public.dash_link_once(new.company, 'portal_advisory_to_crm', new.id) then
    t := public.dash_link_put(new.company, 'crm', 'task', jsonb_build_object('title', 'HR advisory request: ' || coalesce(d->>'deliv', 'a deliverable') || coalesce(' · ' || (select data->>'name' from public.dash_items where company = new.company and product = 'portal' and kind = 'client' and id::text = d->>'client'), ''),
           'due', (current_date + 7)::text, 'who', '', 'done', false, 'linked_from', 'Dash Client Portal'));
    insert into public.dash_link_log(company, rule, source, target, note) values (new.company, 'portal_advisory_to_crm', new.id, t, 'HR advisory request is a CRM task');
  end if;
  return null;
end $$;
drop trigger if exists dash_items_links599 on public.dash_items;
create trigger dash_items_links599 after insert or update on public.dash_items for each row execute function public.dash_items_links599();

-- ---------------------------------------------------------------- 3 · Dash Ascend's new kinds
alter table public.ascend_items drop constraint if exists ascend_items_kind_check;
alter table public.ascend_items add constraint ascend_items_kind_check check (kind in
  ('checkin','update','goal','review','praise','plan','feedback','oneonone','timeoff','ack','offboard','hrdate','safety','learned','opening','benefit','paperwork',
   'onboard','mgr90','annual','pip','skillwill','promo','stay','exitint','score'));
alter table public.ascend_items drop constraint if exists ascend_items_person_check;
alter table public.ascend_items add constraint ascend_items_person_check check (
  person_id is not null or (kind = 'goal' and data->>'level' = 'company') or kind in ('hrdate','safety','opening','score'));
-- Reading: exit interviews only by the admin; everything else as before, so a person still reads their own skill-will placement,
-- improvement plan, onboarding and annual review.
drop policy if exists "items: who may read" on public.ascend_items;
create policy "items: who may read" on public.ascend_items for select to authenticated using (
  public.ascend_is_admin(company_id)
  or (kind <> 'exitint' and (
    public.ascend_support(company_id)
    or author_id = public.ascend_me(company_id)
    or (person_id is not null and public.ascend_manages(company_id, person_id))
    or (person_id = public.ascend_me(company_id) and not (kind = 'review' and coalesce(data->>'shared', 'false') <> 'true'))
    or (kind = 'praise' and public.ascend_is_member(company_id))
    or (kind = 'goal' and data->>'level' in ('company', 'team') and public.ascend_is_member(company_id))
  ))
);
-- Writing: promotions, exit interviews and applicant scorecards are the admin's; onboarding, improvement plans, skill-will, stay
-- interviews and annual reviews are written by the person's manager or the admin, never by the person about themselves; a manager
-- writes their own 30-60-90.
drop policy if exists "items: who may write" on public.ascend_items;
create policy "items: who may write" on public.ascend_items for insert to authenticated with check (
  author_id = public.ascend_me(company_id) and kind <> 'learned' and (
    (kind = 'goal' and data->>'level' = 'company' and public.ascend_is_admin(company_id))
    or (kind in ('hrdate','safety','opening','score') and person_id is null and public.ascend_is_admin(company_id))
    or (kind in ('benefit','paperwork','promo','exitint') and person_id is not null and public.ascend_is_admin(company_id))
    or (kind in ('onboard','pip','skillwill','stay','annual') and person_id is not null and person_id <> public.ascend_me(company_id)
        and (public.ascend_manages(company_id, person_id) or public.ascend_is_admin(company_id)))
    or (kind = 'mgr90' and person_id is not null and (person_id = public.ascend_me(company_id) or public.ascend_is_admin(company_id)))
    or (kind = 'praise' and person_id is not null)
    or (kind = 'feedback' and person_id is not null and person_id <> public.ascend_me(company_id) and coalesce(data->>'type', 'given') in ('given', 'request'))
    or (kind = 'ack' and person_id = public.ascend_me(company_id))
    or (kind = 'offboard' and person_id is not null and person_id <> public.ascend_me(company_id)
        and (public.ascend_manages(company_id, person_id) or public.ascend_is_admin(company_id)))
    or (kind not in ('praise','feedback','ack','offboard','hrdate','safety','opening','benefit','paperwork','score','promo','exitint','onboard','pip','skillwill','stay','annual','mgr90')
        and not (kind = 'goal' and data->>'level' = 'company')
        and (person_id = public.ascend_me(company_id) or public.ascend_manages(company_id, person_id) or public.ascend_is_admin(company_id))
        and not (kind = 'review' and person_id = public.ascend_me(company_id) and coalesce(data->>'type', 'self') <> 'self'))
  )
);
-- A skill-will placement carries High or Low for both ratings; an applicant score is 1 to 5 on each of the five parts.
create or replace function public.ascend_v7_guard() returns trigger language plpgsql as $$
declare k text; n numeric;
begin
  if new.kind = 'skillwill' and (coalesce(new.data->>'skill', '') not in ('High','Low') or coalesce(new.data->>'will', '') not in ('High','Low')) then
    raise exception 'A skill-will placement needs High or Low for skill and for will';
  end if;
  if new.kind = 'score' then
    foreach k in array array['s1','s2','s3','s4','s5'] loop
      begin n := (new.data->>k)::numeric; exception when others then n := null; end;
      if n is null or n < 1 or n > 5 then raise exception 'Each of the five parts is scored 1 to 5'; end if;
    end loop;
  end if;
  return new;
end $$;
drop trigger if exists ascend_items_v7 on public.ascend_items;
create trigger ascend_items_v7 before insert or update on public.ascend_items for each row execute function public.ascend_v7_guard();

create or replace function public.ascend_items_links599() returns trigger
language plpgsql security definer set search_path = public as $$
declare c uuid; nm text; t uuid; crs uuid; h jsonb; oldh jsonb; x jsonb; st text;
begin
  if coalesce(current_setting('dash.link', true), '') = 'on' then return null; end if;
  select core_company into c from public.ascend_companies where id = new.company_id; if c is null then return null; end if;
  select name into nm from public.ascend_people where id = new.person_id;
  -- ascend_hire_onboard and ascend_hire_books: each applicant newly marked Hired
  if new.kind = 'opening' and tg_op = 'UPDATE' then
    oldh := coalesce((select jsonb_agg(a->>'name') from jsonb_array_elements(coalesce(old.data->'applicants', '[]'::jsonb)) a where a->>'stage' = 'Hired'), '[]'::jsonb);
    for x in select a from jsonb_array_elements(coalesce(new.data->'applicants', '[]'::jsonb)) a where a->>'stage' = 'Hired' and not (oldh ? (a->>'name')) loop
      if public.dash_holds(c, 'learn') and public.dash_link_on(c, 'ascend_hire_onboard') then
        select id into crs from public.dash_items where company = c and product = 'learn' and kind = 'course' and lower(btrim(data->>'name')) = 'new-hire onboarding' limit 1;
        if crs is null then crs := public.dash_link_put(c, 'learn', 'course', jsonb_build_object('name', 'New-hire onboarding', 'linked_from', 'Dash Ascend')); end if;
        t := public.dash_link_put(c, 'learn', 'required', jsonb_build_object('course', crs::text, 'who', x->>'name', 'due', (current_date + 30)::text, 'repeat', 'Once', 'linked_from', 'Dash Ascend'));
        if public.dash_holds(c, 'mentor') then
          perform public.dash_link_put(c, 'mentor', 'buddy', jsonb_build_object('newhire', x->>'name', 'role', new.data->>'role', 'status', 'Needed', 'linked_from', 'Dash Ascend'));
        end if;
        insert into public.dash_link_log(company, rule, source, target, note) values (c, 'ascend_hire_onboard', new.id, null, coalesce(x->>'name', '') || ' hired: onboarding training assigned' || case when public.dash_holds(c, 'mentor') then ' and a buddy requested' else '' end);
      end if;
      if public.dash_holds(c, 'books') and public.dash_link_on(c, 'ascend_hire_books')
         and not exists (select 1 from public.dash_items where company = c and product = 'books' and kind = 'employee' and lower(btrim(data->>'name')) = lower(btrim(x->>'name'))) then
        t := public.dash_link_put(c, 'books', 'employee', jsonb_build_object('name', x->>'name', 'type', 'Employee (W-2)', 'linked_from', 'Dash Ascend', 'note', 'Hired in Ascend for ' || coalesce(new.data->>'role', 'a role') || '; the owner sets the pay schedule and rate'));
        insert into public.dash_link_log(company, rule, source, target, note) values (c, 'ascend_hire_books', new.id, null, coalesce(x->>'name', '') || ' added to Books payroll with no rate');
      end if;
    end loop;
  end if;
  -- ascend_start_to_legal
  if new.kind = 'onboard' and tg_op = 'INSERT' and coalesce(new.data->>'state', '') <> '' and public.dash_holds(c, 'legal') and public.dash_link_once(c, 'ascend_start_to_legal', new.id) then
    st := new.data->>'state';
    t := public.dash_link_put(c, 'legal', 'gate', jsonb_build_object('action', 'Hiring an employee', 'what', coalesce(nm, 'A new hire') || ' starting in ' || st, 'states', st, 'date', current_date::text,
           'outcome', case when public.dash_state_cleared(c, st) then 'Cleared' else 'Needs counsel' end, 'rule', 'Employer registration, wage and hour, hiring laws, notices', 'linked_from', 'Dash Ascend'));
    insert into public.dash_link_log(company, rule, source, target, note) values (c, 'ascend_start_to_legal', new.id, t, coalesce(nm, 'A new hire') || ' starting in ' || st || ': gate ' || case when public.dash_state_cleared(c, st) then 'Cleared' else 'Needs counsel' end);
  end if;
  -- ascend_review_to_learn
  if new.kind = 'annual' and coalesce(new.data->>'signed', '') <> '' and coalesce(new.data->>'dev', '') <> '' and (tg_op = 'INSERT' or coalesce(old.data->>'signed', '') = '')
     and public.dash_holds(c, 'learn') and public.dash_link_once(c, 'ascend_review_to_learn', new.id) then
    t := public.dash_link_put(c, 'learn', 'devpath', jsonb_build_object('who', nm, 'path', new.data->>'dev', 'due', (current_date + 90)::text, 'linked_from', 'Dash Ascend'));
    insert into public.dash_link_log(company, rule, source, target, note) values (c, 'ascend_review_to_learn', new.id, t, coalesce(nm, '') || ': development plan is a learning path');
  end if;
  -- ascend_promo_to_books
  if new.kind = 'promo' and new.data->>'status' = 'Approved' and (tg_op = 'INSERT' or coalesce(old.data->>'status', '') <> 'Approved')
     and public.dash_holds(c, 'books') and public.dash_link_once(c, 'ascend_promo_to_books', new.id) then
    t := public.dash_link_put(c, 'books', 'paychange', jsonb_strip_nulls(jsonb_build_object('person', nm, 'from', new.data->>'from', 'to', new.data->>'to', 'type', new.data->>'type', 'effective', new.data->>'date',
           'status', 'For the owner', 'linked_from', 'Dash Ascend')));
    insert into public.dash_link_log(company, rule, source, target, note) values (c, 'ascend_promo_to_books', new.id, t, coalesce(nm, '') || ' promoted; the pay change waits for the owner in Books');
  end if;
  -- ascend_risk_to_legal
  if new.kind = 'stay' and new.data->>'risk' = 'High' and (tg_op = 'INSERT' or coalesce(old.data->>'risk', '') <> 'High')
     and public.dash_holds(c, 'legal') and public.dash_link_once(c, 'ascend_risk_to_legal', new.id) then
    t := public.dash_link_put(c, 'legal', 'succession', jsonb_strip_nulls(jsonb_build_object('role', coalesce(nullif(new.data->>'role', ''), 'Role held by ' || coalesce(nm, 'a key person')), 'incumbent', nm,
           'risk', 'High', 'impact', new.data->>'impact', 'ready', 'None named', 'linked_from', 'Dash Ascend')));
    insert into public.dash_link_log(company, rule, source, target, note) values (c, 'ascend_risk_to_legal', new.id, t, coalesce(nm, '') || ' rated a high flight risk; succession line opened');
  end if;
  -- ascend_exit_to_books
  if new.kind = 'offboard' and tg_op = 'INSERT' and public.dash_holds(c, 'books') and public.dash_link_once(c, 'ascend_exit_to_books', new.id) then
    t := public.dash_link_put(c, 'books', 'finalpay', jsonb_build_object('person', nm, 'last_day', new.data->>'last_day', 'status', 'To prepare',
           'note', 'Final pay timing comes from the work state''s line in Dash Legal', 'linked_from', 'Dash Ascend'));
    insert into public.dash_link_log(company, rule, source, target, note) values (c, 'ascend_exit_to_books', new.id, t, coalesce(nm, '') || ' leaving ' || coalesce(new.data->>'last_day', '') || '; final pay to prepare in Books');
  end if;
  return null;
end $$;
drop trigger if exists ascend_items_links599 on public.ascend_items;
create trigger ascend_items_links599 after insert or update on public.ascend_items for each row execute function public.ascend_items_links599();

revoke all on function public.dash_items_links599(), public.ascend_items_links599(), public.dash_link_once(uuid, text, uuid), public.dash_ascend_of(uuid), public.dash_ascend_admin(uuid),
  public.dash_state_cleared(uuid, text), public.ascend_v7_guard() from public, anon, authenticated;
