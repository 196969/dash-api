-- 031 · Item 641 · Dash CRM is now Dash Raptor (the Chair's ruling, 19 Dec 2026, 2:13 PM ET: "-Raptor ... the main name for it going forward").
-- What changes in the database:
--   1  the HOT Leads hand-off stage and the Growth account status read "Handed to Dash Raptor"; "Handed to Dash CRM" is still accepted
--      (an older page or app may send it) and is stored under the new name
--   2  a deal moving a HOT Leads row back reads "Dash Raptor deal <stage>"; records a link creates read linked_from "Dash Raptor"
--   3  the rows already holding the old name are renamed in place, with the links switched off for the rename, so nothing is handed twice
-- The six functions are their latest definitions (024, 025, 027, 022, 023) with only the name changed. Re-runnable. The link log keeps
-- its history as written. Run once in the Supabase SQL editor; nothing else is needed.

create or replace function public.hl_stage_put(c uuid, pg text, k text, company_name text, stage text, note text default null, seen_version int default null)
returns jsonb language plpgsql volatile security invoker set search_path = public as $$
declare r public.dash_items%rowtype;
begin
  if stage = 'Handed to Dash CRM' then stage := 'Handed to Dash Raptor'; end if;   -- the old name is still accepted and stored under the new one
  if pg !~ '^[a-z0-9-]+\.html$' or coalesce(btrim(k), '') = '' or length(k) > 200 then raise exception 'A HOT Leads row is named by its page and its number'; end if;
  if stage not in ('New','Attempted','Reached','Replied','Meeting','Proposal','Won','Client','Lost','Not now','Stopped','Handed to Dash Raptor','Handed to Dash CRM') then
    raise exception 'Unknown stage: %', stage;
  end if;
  select * into r from public.dash_items where company = c and product = 'growth' and kind = 'hlrow' and data->>'page' = pg and data->>'key' = k;
  if not found then
    insert into public.dash_items(company, product, kind, data)
    values (c, 'growth', 'hlrow', jsonb_strip_nulls(jsonb_build_object('page', pg, 'key', k, 'company', company_name, 'stage', stage, 'note', note, 'stage_at', now())))
    returning * into r;
  else
    if seen_version is not null and seen_version <> r.version then
      raise exception 'Stale write refused: someone changed this row first. Refresh and try again.';
    end if;
    update public.dash_items
       set data = r.data || jsonb_strip_nulls(jsonb_build_object('company', company_name, 'stage', stage, 'note', note, 'stage_at', now())), version = r.version + 1
     where company = c and id = r.id
    returning * into r;
  end if;
  return jsonb_build_object('id', r.id, 'version', r.version, 'stage', r.data->>'stage', 'by', r.updated_by, 'at', r.updated_at);
end $$;

create or replace function public.hl_rank(s text) returns int language sql immutable as $$
  select case s when 'New' then 0 when 'Attempted' then 1 when 'Reached' then 2 when 'Replied' then 2 when 'Meeting' then 3
                when 'Proposal' then 4 when 'Handed to Dash Raptor' then 4 when 'Handed to Dash CRM' then 4 when 'Won' then 6 when 'Client' then 7 else -1 end
$$;

create or replace function public.hl_handoff(c uuid, pg text, k text, d jsonb) returns uuid
language plpgsql volatile security invoker set search_path = public as $$
declare a uuid; nm text := btrim(coalesce(d->>'company', ''));
begin
  if nm = '' then raise exception 'A hand-off names the company'; end if;
  select id into a from public.dash_items where company = c and product = 'growth' and kind = 'account' and lower(btrim(data->>'name')) = lower(nm) limit 1;
  if a is null then
    insert into public.dash_items(company, product, kind, data)
    values (c, 'growth', 'account', jsonb_strip_nulls(jsonb_build_object('name', nm, 'industry', d->>'industry', 'city', d->>'city', 'state', d->>'state',
            'source', 'HOT Leads', 'status', 'Researching', 'hl', pg || '#' || k)))
    returning id into a;
  end if;
  if coalesce(d->>'dm', '') <> '' then
    insert into public.dash_items(company, product, kind, data)
    select c, 'growth', 'prospect', jsonb_strip_nulls(jsonb_build_object('name', d->>'dm', 'title', d->>'title', 'email', nullif(lower(btrim(coalesce(d->>'email', ''))), ''),
           'phone', d->>'phone', 'account', a::text, 'consent', d->>'consent', 'source', 'HOT Leads'))
    where not exists (select 1 from public.dash_items where company = c and product = 'growth' and kind = 'prospect' and data->>'account' = a::text
                      and lower(btrim(data->>'name')) = lower(btrim(d->>'dm')));
  end if;
  -- the status change is what the growth_to_crm link listens for
  update public.dash_items set data = data || '{"status":"Handed to Dash Raptor"}'::jsonb, version = version + 1
   where company = c and id = a and coalesce(data->>'status', '') not in ('Handed to Dash Raptor', 'Handed to Dash CRM');
  perform public.hl_stage_put(c, pg, k, nm, 'Handed to Dash Raptor', null, null);
  return a;
end $$;

create or replace function public.hl_back_links() returns trigger
language plpgsql security definer set search_path = public as $$
declare d jsonb := new.data; o jsonb := case when tg_op = 'UPDATE' then old.data else '{}'::jsonb end; nm text; st text;
begin
  if coalesce(current_setting('dash.link', true), '') = 'on' then return null; end if;
  if not public.dash_holds(new.company, 'growth') then return null; end if;
  if new.product = 'crm' and new.kind = 'deal' and coalesce(d->>'stage', '') <> coalesce(o->>'stage', '') then
    st := case d->>'stage' when 'Qualified' then 'Meeting' when 'Proposal' then 'Proposal' when 'Negotiation' then 'Proposal'
                           when 'Won' then 'Won' when 'Lost' then 'Lost' end;
    if st is not null then
      select data->>'name' into nm from public.dash_items where company = new.company and product = 'crm' and kind = 'company' and id::text = d->>'company';
      perform public.hl_back_move(new.company, nm, st, 'Dash Raptor deal ' || (d->>'stage'));
    end if;
  elsif new.product = 'portal' and new.kind = 'meeting' and d->>'status' in ('Booked', 'Held') and coalesce(o->>'status', '') not in ('Booked', 'Held') then
    select data->>'name' into nm from public.dash_items where company = new.company and product = 'portal' and kind = 'client' and id::text = d->>'client';
    perform public.hl_back_move(new.company, nm, 'Meeting', 'Client Portal meeting ' || (d->>'status'));
  elsif new.product = 'legal' and new.kind = 'contract' and d->>'status' = 'Signed' and coalesce(o->>'status', '') <> 'Signed' then
    perform public.hl_back_move(new.company, d->>'party', 'Won', 'Dash Legal contract signed');
  elsif new.product = 'legal' and new.kind = 'signature' and d->>'status' = 'Signed' and coalesce(o->>'status', '') <> 'Signed' then
    select data->>'party' into nm from public.dash_items where company = new.company and product = 'legal' and kind = 'contract' and id::text = d->>'contract';
    perform public.hl_back_move(new.company, nm, 'Won', 'Dash Legal signature');
  end if;
  return null;
end $$;

create or replace function public.dash_items_links() returns trigger
language plpgsql security definer set search_path = public as $$
declare d jsonb := new.data; o jsonb := case when tg_op = 'UPDATE' then old.data else '{}'::jsonb end; t uuid; cc uuid; x record; n int := 0;
        nm text; em text; tgt uuid; ac uuid; pp uuid; who uuid;
begin
  if coalesce(current_setting('dash.link', true), '') = 'on' then return null; end if;   -- a link never sets off another link
  -- growth_to_crm
  if new.product = 'growth' and new.kind = 'account' and d->>'status' in ('Handed to Dash Raptor', 'Handed to Dash CRM') and coalesce(o->>'status', '') not in ('Handed to Dash Raptor', 'Handed to Dash CRM')
     and public.dash_holds(new.company, 'crm') and public.dash_link_on(new.company, 'growth_to_crm')
     and not exists (select 1 from public.dash_link_log where company = new.company and rule = 'growth_to_crm' and source = new.id and target is not null) then
    nm := btrim(coalesce(d->>'name', ''));
    select id into cc from public.dash_items where company = new.company and product = 'crm' and kind = 'company' and lower(btrim(data->>'name')) = lower(nm) limit 1;
    if cc is null then
      cc := public.dash_link_put(new.company, 'crm', 'company', jsonb_strip_nulls(jsonb_build_object('name', nm, 'industry', d->>'industry', 'city', d->>'city', 'state', d->>'state',
              'linked_from', 'Dash Growth', 'note', 'Handed over from Dash Growth')));
    end if;
    for x in select i.data from public.dash_items i where i.company = new.company and i.product = 'growth' and i.kind = 'prospect' and i.data->>'account' = new.id::text loop
      em := lower(btrim(coalesce(x.data->>'email', '')));
      continue when coalesce(x.data->>'consent', '') = 'No';
      continue when em <> '' and exists (select 1 from public.dash_items z where z.company = new.company and z.product = 'growth' and z.kind = 'dnc' and lower(btrim(z.data->>'email')) = em);
      continue when em <> '' and exists (select 1 from public.dash_items z where z.company = new.company and z.product = 'crm' and z.kind = 'contact' and lower(btrim(z.data->>'email')) = em);
      perform public.dash_link_put(new.company, 'crm', 'contact', jsonb_strip_nulls(jsonb_build_object('name', x.data->>'name', 'company', cc::text, 'title', x.data->>'title',
              'email', nullif(em, ''), 'phone', x.data->>'phone', 'source', 'Outreach', 'linked_from', 'Dash Growth')));
      n := n + 1;
    end loop;
    insert into public.dash_link_log(company, rule, source, target, note) values (new.company, 'growth_to_crm', new.id, cc, nm || ' handed to Dash Raptor with ' || n || ' contact' || case when n = 1 then '' else 's' end);
  end if;
  -- crm_won_to_books and crm_won_to_portal
  if new.product = 'crm' and new.kind = 'deal' and d->>'stage' = 'Won' and coalesce(o->>'stage', '') <> 'Won' then
    select data->>'name' into nm from public.dash_items where company = new.company and product = 'crm' and kind = 'company' and id::text = d->>'company';
    nm := coalesce(nm, d->>'name', 'Customer');
    if public.dash_holds(new.company, 'books') and public.dash_link_on(new.company, 'crm_won_to_books')
       and not exists (select 1 from public.dash_link_log where company = new.company and rule = 'crm_won_to_books' and source = new.id and target is not null) then
      t := public.dash_link_put(new.company, 'books', 'invoice', jsonb_strip_nulls(jsonb_build_object('no', 'DRAFT-' || left(new.id::text, 8), 'customer', nm,
             'date', current_date::text, 'amount', d->>'value', 'currency', 'USD', 'status', 'Draft', 'linked_from', 'Dash Raptor')));
      insert into public.dash_link_log(company, rule, source, target, note) values (new.company, 'crm_won_to_books', new.id, t, 'Draft invoice for ' || nm || ' from a won deal');
    end if;
    if public.dash_holds(new.company, 'portal') and public.dash_link_on(new.company, 'crm_won_to_portal')
       and not exists (select 1 from public.dash_link_log where company = new.company and rule = 'crm_won_to_portal' and source = new.id and target is not null) then
      select id into t from public.dash_items where company = new.company and product = 'portal' and kind = 'client' and lower(btrim(data->>'name')) = lower(btrim(nm)) limit 1;
      if t is null then
        t := public.dash_link_put(new.company, 'portal', 'client', jsonb_build_object('name', nm, 'status', 'Onboarding', 'since', current_date::text, 'linked_from', 'Dash Raptor'));
        insert into public.dash_link_log(company, rule, source, target, note) values (new.company, 'crm_won_to_portal', new.id, t, nm || ' added to the Client Portal');
      end if;
    end if;
  end if;
  -- books_to_portal
  if new.product = 'books' and new.kind = 'invoice' and public.dash_holds(new.company, 'portal') and public.dash_link_on(new.company, 'books_to_portal') then
    if d->>'status' = 'Sent' and coalesce(o->>'status', '') <> 'Sent'
       and not exists (select 1 from public.dash_link_log where company = new.company and rule = 'books_to_portal' and source = new.id and target is not null) then
      select id, data->>'email' into cc, em from public.dash_items where company = new.company and product = 'portal' and kind = 'client' and lower(btrim(data->>'name')) = lower(btrim(coalesce(d->>'customer', ''))) limit 1;
      if cc is null then
        insert into public.dash_link_log(company, rule, source, target, note) values (new.company, 'books_to_portal', new.id, null, 'No Portal client named ' || coalesce(d->>'customer', '?') || '; invoice ' || coalesce(d->>'no', '') || ' not shared');
      else
        t := public.dash_link_put(new.company, 'portal', 'invoice', jsonb_strip_nulls(jsonb_build_object('client', cc::text, 'no', d->>'no', 'amount', d->>'amount', 'due', d->>'due', 'status', 'Sent',
               'share', case when coalesce(em, '') <> '' then jsonb_build_array(lower(btrim(em))) else '[]'::jsonb end, 'linked_from', 'Dash Books', 'book_id', new.id::text)));
        insert into public.dash_link_log(company, rule, source, target, note) values (new.company, 'books_to_portal', new.id, t, 'Invoice ' || coalesce(d->>'no', '') || ' shared in the Client Portal');
      end if;
    elsif d->>'status' = 'Paid' and coalesce(o->>'status', '') <> 'Paid' then
      select target into t from public.dash_link_log where company = new.company and rule = 'books_to_portal' and source = new.id and target is not null;
      if t is not null then
        perform set_config('dash.link', 'on', true);
        update public.dash_items set data = data || '{"status":"Paid"}'::jsonb, version = version + 1 where company = new.company and id = t;
        perform set_config('dash.link', '', true);
        insert into public.dash_link_log(company, rule, source, target, note) values (new.company, 'books_to_portal', new.id, null, 'Invoice ' || coalesce(d->>'no', '') || ' marked Paid in the Client Portal');
      end if;
    end if;
  end if;
  -- learn_to_ascend
  if new.product = 'learn' and new.kind = 'completion' and tg_op = 'INSERT' and public.dash_holds(new.company, 'ascend') and public.dash_link_on(new.company, 'learn_to_ascend') then
    select id into ac from public.ascend_companies where core_company = new.company limit 1;
    select id into pp from public.ascend_people where company_id = ac and active and lower(btrim(name)) = lower(btrim(coalesce(d->>'person', ''))) limit 1;
    select data->>'name' into nm from public.dash_items where company = new.company and product = 'learn' and kind = 'course' and id::text = d->>'course';
    if ac is null or pp is null then
      insert into public.dash_link_log(company, rule, source, target, note) values (new.company, 'learn_to_ascend', new.id, null, 'No Dash Ascend person named ' || coalesce(d->>'person', '?'));
    else
      perform set_config('dash.link', 'on', true);
      insert into public.ascend_items(company_id, kind, person_id, author_id, data)
        values (ac, 'learned', pp, pp, jsonb_strip_nulls(jsonb_build_object('course', coalesce(nm, 'A course'), 'date', d->>'date', 'score', d->>'score', 'source', 'Dash Learning and Development'))) returning id into t;
      perform set_config('dash.link', '', true);
      insert into public.dash_link_log(company, rule, source, target, note) values (new.company, 'learn_to_ascend', new.id, t, coalesce(d->>'person', '') || ' completed ' || coalesce(nm, 'a course') || '; on their Ascend record');
    end if;
  end if;
  return null;
end $$;

create or replace function public.dash_items_links599() returns trigger
language plpgsql security definer set search_path = public as $$
declare d jsonb := new.data; o jsonb := case when tg_op = 'UPDATE' then old.data else '{}'::jsonb end; t uuid; ac uuid; adm uuid; x record;
begin
  if coalesce(current_setting('dash.link', true), '') = 'on' then return null; end if;   -- a link never sets off another link
  -- crm_staffing_to_legal
  if new.product = 'crm' and new.kind = 'staffing' and tg_op = 'INSERT' and public.dash_holds(new.company, 'legal') and public.dash_link_once(new.company, 'crm_staffing_to_legal', new.id) then
    t := public.dash_link_put(new.company, 'legal', 'workforce', jsonb_strip_nulls(jsonb_build_object('role', d->>'role', 'state', d->>'state', 'quarter', d->>'quarter', 'need', coalesce(d->>'need', '1'),
           'have', '0', 'type', d->>'type', 'from', 'Signed work (Dash Raptor)', 'cleared', case when public.dash_state_cleared(new.company, coalesce(d->>'state', '')) then 'Yes' else 'Blind' end, 'linked_from', 'Dash Raptor')));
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

-- ---------------------------------------------------------------- 3 · rename what is already stored (links off for the rename)
select set_config('dash.link', 'on', false);
update public.dash_items set data = data || '{"status":"Handed to Dash Raptor"}'::jsonb, version = version + 1
 where data->>'status' = 'Handed to Dash CRM';
update public.dash_items set data = data || '{"stage":"Handed to Dash Raptor"}'::jsonb, version = version + 1
 where kind = 'hlrow' and data->>'stage' = 'Handed to Dash CRM';
update public.dash_items set data = data || '{"linked_from":"Dash Raptor"}'::jsonb, version = version + 1
 where data->>'linked_from' = 'Dash CRM';
select set_config('dash.link', '', false);
