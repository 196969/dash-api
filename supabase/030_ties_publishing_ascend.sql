-- 030 · Items 635-636 · Dash Ascend and Dash Publishing tied into Dash CRM and Dash Books (19 Dec 2026, the Chair's approval of the
-- 19 Dec gap list: "do all you recommended"). Runs after 029. Re-runnable. Founders 72 applied as principles: nothing is sent,
-- filed or paid by any of this; every linked record carries where it came from, is written to the link log, and each link can be
-- switched off by the owner.
--   1  Dash Publishing LLC as its own company in Dash Core, holding its own Dash Books. Its money never posts into DashRite
--      Advisory LLC's books or DashRite's QuickBooks; a QuickBooks mirror for it needs its own QuickBooks company.
--   2  pub_to_books: in Dash Publishing, a royalty line becomes a Sent invoice to that store; a cost becomes a Paid bill; an author
--      payment becomes a Paid royalty bill to the author as a supplier (flagged for 1099-MISC box 2).
--   3  ascend_people_to_books: a person added or changed in Dash Ascend appears in Dash Books: an employee on payroll with no rate,
--      a contractor or fractional as a 1099 supplier. Pay is never written; the owner sets it in Books.
--   4  mentor_to_ascend: a Dash Mentorship session for a member who is a Dash Ascend person becomes a development record on them.
--   5  dash_people_summary: Dash CRM's owner dashboard reads headcount, one-to-ones, actions, succession and RACI from Dash Ascend.
--   6  No QuickBooks for Dash Publishing LLC (the Chair, 19 Dec 2026, 10:54 AM ET): its Dash Books is its only books. Nothing of it is
--      queued for QuickBooks, and no QuickBooks connection can be saved for it. DashRite's Dash Books keeps mirroring QuickBooks.

-- ---------------------------------------------------------------- 1 · Dash Publishing LLC, its own company and books
alter table public.pub_houses add column if not exists core_company uuid references public.dash_companies(id) on delete set null;
do $$
declare c uuid; h uuid; u uuid := '79dddd2b-5dba-4482-ab5f-9b20432a4518';
begin
  select id into h from public.pub_houses where active order by created_at limit 1;
  select core_company into c from public.pub_houses where id = h;
  if c is null then select id into c from public.dash_companies where name = 'Dash Publishing LLC' limit 1; end if;
  if c is null then insert into public.dash_companies(name, created_by) values ('Dash Publishing LLC', u) returning id into c; end if;
  insert into public.dash_members(company, email, user_id, name, role, active)
    values (c, 'tedick@dashriteadvisory.com', u, 'Timothy A. Edick', 'owner', true)
    on conflict (company, email) do update set role = 'owner', active = true, user_id = excluded.user_id;
  insert into public.dash_entitlements(company, product, tier, status, trial_ends) values (c, 'books', 'pro', 'active', null)
    on conflict (company, product) do update set tier = 'pro', status = 'active', trial_ends = null, updated_at = now();
  if h is not null then update public.pub_houses set core_company = c where id = h; end if;
  insert into public.dash_audit(company, who, what) values (c, 'tedick@dashriteadvisory.com', 'Dash Publishing LLC set up as its own company holding Dash Books (030, Chair approval 19 Dec 2026)');
end $$;

-- ---------------------------------------------------------------- the new link rules
alter table public.dash_link_settings drop constraint if exists dash_link_settings_rule_check;
alter table public.dash_link_settings add constraint dash_link_settings_rule_check check (rule in (
  'growth_to_crm','crm_won_to_books','crm_won_to_portal','books_to_portal','learn_to_ascend','ascend_to_books',
  'crm_staffing_to_legal','legal_workforce_to_ascend','growth_applicant_to_ascend','ascend_hire_onboard','ascend_hire_books','ascend_start_to_legal',
  'ascend_review_to_learn','ascend_promo_to_books','ascend_risk_to_legal','ascend_exit_to_books','legal_policy_to_ascend','legal_req_to_gate',
  'legal_privacy_to_growth','portal_advisory_to_crm','pub_to_books','ascend_people_to_books','mentor_to_ascend'));
create or replace function public.dash_link_rules() returns text[] language sql immutable as $$
  select array['growth_to_crm','crm_won_to_books','crm_won_to_portal','books_to_portal','learn_to_ascend','ascend_to_books',
  'crm_staffing_to_legal','legal_workforce_to_ascend','growth_applicant_to_ascend','ascend_hire_onboard','ascend_hire_books','ascend_start_to_legal',
  'ascend_review_to_learn','ascend_promo_to_books','ascend_risk_to_legal','ascend_exit_to_books','legal_policy_to_ascend','legal_req_to_gate',
  'legal_privacy_to_growth','portal_advisory_to_crm','pub_to_books','ascend_people_to_books','mentor_to_ascend'] $$;

-- ---------------------------------------------------------------- 2 · pub_to_books
create or replace function public.pub_items_books() returns trigger
language plpgsql security definer set search_path = public as $$
declare c uuid; d jsonb := new.data; t uuid; sup uuid; nm text; per text;
begin
  if tg_op <> 'INSERT' then return null; end if;
  select core_company into c from public.pub_houses where id = new.house_id;
  if c is null or not public.dash_holds(c, 'books') or not public.dash_link_once(c, 'pub_to_books', new.id) then return null; end if;
  if new.kind = 'sale' then
    per := coalesce(d->>'period', to_char(current_date, 'YYYY-MM'));
    t := public.dash_link_put(c, 'books', 'invoice', jsonb_strip_nulls(jsonb_build_object(
      'no', 'PUB-' || per || '-' || left(new.id::text, 8), 'customer', coalesce(d->>'channel', 'Store'),
      'date', ((per || '-01')::date + interval '1 month' - interval '1 day')::date, 'due', ((per || '-01')::date + interval '3 months')::date,
      'amount', d->'amount', 'currency', 'USD', 'status', 'Sent',
      'note', 'Royalties for ' || per || coalesce(' on ' || (select data->>'title' from public.pub_items where id = new.title_id), '') || coalesce(', ' || (d->>'units') || ' units', ''),
      'linked_from', 'Dash Publishing')));
    insert into public.dash_link_log(company, rule, source, target, note) values (c, 'pub_to_books', new.id, t, 'Royalty line ' || per || ' (' || coalesce(d->>'channel', 'store') || ') became a Sent invoice in Dash Books');
  elsif new.kind = 'cost' and coalesce(d->>'type', '') = 'author_payment' then
    select name into nm from public.pub_people where id::text = d->>'author';
    select id into sup from public.dash_items where company = c and product = 'books' and kind = 'supplier' and lower(btrim(data->>'name')) = lower(btrim(coalesce(nm, ''))) limit 1;
    if sup is null then sup := public.dash_link_put(c, 'books', 'supplier', jsonb_build_object('name', coalesce(nm, 'Author'), 'contractor', true, 'note', 'Author: royalties go on Form 1099-MISC, box 2 ($10 or more in a year). Confirm with your CPA.', 'linked_from', 'Dash Publishing')); end if;
    t := public.dash_link_put(c, 'books', 'bill', jsonb_strip_nulls(jsonb_build_object('supplier', sup::text, 'ref', 'Royalties ' || coalesce(d->>'for_period', d->>'date'), 'date', d->>'date', 'due', d->>'date', 'amount', d->'amount', 'status', 'Paid', 'note', 'Royalty payment by ' || coalesce(d->>'method', 'payment'), 'linked_from', 'Dash Publishing')));
    insert into public.dash_link_log(company, rule, source, target, note) values (c, 'pub_to_books', new.id, t, 'Royalty payment to ' || coalesce(nm, 'an author') || ' became a Paid bill in Dash Books');
  elsif new.kind = 'cost' and coalesce(d->>'type', '') = '' then
    t := public.dash_link_put(c, 'books', 'bill', jsonb_strip_nulls(jsonb_build_object('ref', coalesce(d->>'what', 'Cost') || coalesce(' · ' || (select data->>'title' from public.pub_items where id = new.title_id), ''), 'date', d->>'date', 'due', d->>'date', 'amount', d->'amount', 'status', 'Paid', 'note', coalesce('Paid to ' || (d->>'vendor'), 'From Dash Publishing'), 'linked_from', 'Dash Publishing')));
    insert into public.dash_link_log(company, rule, source, target, note) values (c, 'pub_to_books', new.id, t, coalesce(d->>'what', 'A cost') || ' became a Paid bill in Dash Books');
  end if;
  return null;
end $$;
drop trigger if exists pub_items_books on public.pub_items;
create trigger pub_items_books after insert on public.pub_items for each row execute function public.pub_items_books();

-- ---------------------------------------------------------------- 3 · ascend_people_to_books
create or replace function public.ascend_people_books() returns trigger
language plpgsql security definer set search_path = public as $$
declare c uuid; t uuid; k text;
begin
  select core_company into c from public.ascend_companies where id = new.company_id;
  if c is null or not public.dash_holds(c, 'books') or not public.dash_link_on(c, 'ascend_people_to_books') then return null; end if;
  if not new.active then return null; end if;
  if exists (select 1 from public.dash_members where company = c and role = 'owner' and email = lower(new.email)) then return null; end if;
  if tg_op = 'UPDATE' and old.worker_type = new.worker_type and old.name = new.name and old.active = new.active then return null; end if;
  k := case when new.worker_type = 'employee' then 'employee' else 'supplier' end;
  if exists (select 1 from public.dash_items where company = c and product = 'books' and kind = k and lower(btrim(data->>'name')) = lower(btrim(new.name))) then return null; end if;
  if k = 'employee' then
    t := public.dash_link_put(c, 'books', 'employee', jsonb_build_object('name', new.name, 'type', 'Employee (W-2)', 'linked_from', 'Dash Ascend', 'note', 'Added in Ascend; the owner sets the pay schedule and rate'));
  else
    t := public.dash_link_put(c, 'books', 'supplier', jsonb_build_object('name', new.name, 'contractor', true, 'linked_from', 'Dash Ascend', 'note', initcap(new.worker_type) || ' in Ascend: collect a W-9; bills paid to them count toward the 1099 totals'));
  end if;
  insert into public.dash_link_log(company, rule, source, target, note) values (c, 'ascend_people_to_books', new.id, t, new.name || ' added to Dash Books as ' || case when k = 'employee' then 'an employee with no rate' else 'a 1099 supplier' end);
  return null;
end $$;
drop trigger if exists ascend_people_books on public.ascend_people;
create trigger ascend_people_books after insert or update on public.ascend_people for each row execute function public.ascend_people_books();

-- ---------------------------------------------------------------- 4 · mentor_to_ascend
create or replace function public.dash_items_mentor_ascend() returns trigger
language plpgsql security definer set search_path = public as $$
declare ac uuid; pp uuid; mem text; t uuid; d jsonb := new.data;
begin
  if new.product <> 'mentor' or new.kind <> 'session' or tg_op <> 'INSERT' then return null; end if;
  if not public.dash_holds(new.company, 'ascend') or not public.dash_link_on(new.company, 'mentor_to_ascend') then return null; end if;
  select m.data->>'name' into mem from public.dash_items p join public.dash_items m on m.id::text = p.data->>'member'
    where p.id::text = d->>'pairing' and p.company = new.company;
  select id into ac from public.ascend_companies where core_company = new.company limit 1;
  select id into pp from public.ascend_people where company_id = ac and active and lower(btrim(name)) = lower(btrim(coalesce(mem, ''))) limit 1;
  if ac is null or pp is null then return null; end if;
  perform set_config('dash.link', 'on', true);
  insert into public.ascend_items(company_id, kind, person_id, author_id, data)
    values (ac, 'learned', pp, pp, jsonb_strip_nulls(jsonb_build_object('course', 'Mentorship session: ' || coalesce(d->>'topic', 'session'), 'date', d->>'date', 'source', 'Dash Mentorship'))) returning id into t;
  perform set_config('dash.link', '', true);
  insert into public.dash_link_log(company, rule, source, target, note) values (new.company, 'mentor_to_ascend', new.id, t, coalesce(mem, '') || ': mentorship session on their Ascend development record');
  return null;
end $$;
drop trigger if exists dash_items_mentor_ascend on public.dash_items;
create trigger dash_items_mentor_ascend after insert on public.dash_items for each row execute function public.dash_items_mentor_ascend();

-- ---------------------------------------------------------------- 5 · dash_people_summary, read by Dash CRM's owner dashboard
create or replace function public.dash_people_summary(c uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a uuid; r jsonb;
begin
  if coalesce(public.core_role(c), '') not in ('owner','admin','manager') then raise exception 'People figures are read by managers and above'; end if;
  select id into a from public.ascend_companies where core_company = c limit 1;
  if a is null then return jsonb_build_object('joined', false); end if;
  with oo as (select * from public.ascend_items where company_id = a and kind = 'oneonone' and data->>'status' = 'closed'),
       latest as (select distinct on (person_id) person_id, data from oo order by person_id, data->>'date' desc),
       acts as (select x from oo, jsonb_array_elements(coalesce(oo.data->'actions', '[]'::jsonb)) x),
       raci as (select l from public.ascend_items i, jsonb_array_elements(coalesce(i.data->'lines', '[]'::jsonb)) l where i.company_id = a and i.kind = 'update' and i.data->>'type' = 'raci'),
       cand as (select x from public.ascend_items i, jsonb_array_elements(coalesce(i.data->'candidates', '[]'::jsonb)) x where i.company_id = a and i.kind = 'update' and i.data->>'type' = 'succession')
  select jsonb_build_object('joined', true,
    'people', (select count(*) from public.ascend_people where company_id = a and active),
    'contractors', (select count(*) from public.ascend_people where company_id = a and active and worker_type <> 'employee'),
    'oneones_30', (select count(*) from oo where (data->>'date')::date >= current_date - 30),
    'no_next', (select count(*) from latest where coalesce(data->>'next_on', '') = '' or (data->>'next_on')::date < current_date),
    'late_actions', (select count(*) from acts where coalesce((x->>'done')::boolean, false) = false and coalesce(x->>'due', '') <> '' and (x->>'due')::date < current_date),
    'slates', (select count(*) from public.ascend_items where company_id = a and kind = 'update' and data->>'type' = 'succession'),
    'stated_depth', (select count(*) from cand),
    'unconfirmed', (select count(*) from cand where coalesce(x->>'interest', '') <> 'Confirmed' or coalesce(x->>'evidence', '') = '' or coalesce(x->>'second', '') = ''),
    'raci_gaps', (select count(*) from raci where (select count(*) from jsonb_each_text(coalesce(l->'roles', '{}'::jsonb)) e where e.value = 'A') <> 1 or not exists (select 1 from jsonb_each_text(coalesce(l->'roles', '{}'::jsonb)) e where e.value = 'R')),
    'timeoff_waiting', (select count(*) from public.ascend_items where company_id = a and kind = 'timeoff' and data->>'status' = 'requested')) into r;
  return r;
end $$;
revoke all on function public.dash_people_summary(uuid) from public, anon;
grant execute on function public.dash_people_summary(uuid) to authenticated;
revoke all on function public.pub_items_books(), public.ascend_people_books(), public.dash_items_mentor_ascend() from public, anon, authenticated;

-- ---------------------------------------------------------------- 6 · no QuickBooks for Dash Publishing LLC
create table if not exists public.dash_no_qbo (
  company uuid primary key references public.dash_companies(id) on delete cascade,
  why text not null,
  set_at timestamptz not null default now()
);
alter table public.dash_no_qbo enable row level security;
revoke all on public.dash_no_qbo from anon, authenticated;
insert into public.dash_no_qbo(company, why)
  select id, 'Chair ruling 19 Dec 2026: Dash Publishing LLC has no QuickBooks; its Dash Books is its only books' from public.dash_companies where name = 'Dash Publishing LLC'
  on conflict (company) do nothing;
create or replace function public.dash_qbo_allowed(c uuid) returns boolean language sql stable security definer set search_path = public as $$
  select not exists (select 1 from public.dash_no_qbo where company = c) $$;
revoke all on function public.dash_qbo_allowed(uuid) from public, anon;
grant execute on function public.dash_qbo_allowed(uuid) to authenticated;
-- the queue skips such a company, and nobody can save a QuickBooks connection or queue record for it
create or replace function public.books_qbo_queue() returns trigger
language plpgsql security definer set search_path = public as $$
declare q public.dash_items%rowtype;
begin
  if coalesce(current_setting('dash.qbo', true), '') = 'on' then return null; end if;   -- a write made by the mirror itself
  if exists (select 1 from public.dash_no_qbo where company = new.company) then return null; end if;   -- no QuickBooks for this company
  select * into q from public.dash_items where company = new.company and product = 'books' and kind = 'qbomirror' and data->>'item' = new.id::text;
  if not found then
    insert into public.dash_items(company, product, kind, data)
    values (new.company, 'books', 'qbomirror', jsonb_build_object('item', new.id::text, 'kind', new.kind, 'copy', new.data, 'version', new.version,
            'status', 'Waiting', 'queued_at', now()::text));
  elsif (q.data->>'version')::int is distinct from new.version then
    update public.dash_items
       set data = (q.data - 'error') || jsonb_build_object('copy', new.data, 'version', new.version, 'status', 'Waiting', 'queued_at', now()::text),
           version = q.version + 1
     where company = q.company and id = q.id;
  end if;
  return null;
end $$;
create or replace function public.dash_items_no_qbo() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from public.dash_no_qbo where company = new.company) then
    raise exception 'No QuickBooks for this company: its Dash Books is its only books (the Chair, 19 Dec 2026)';
  end if;
  return new;
end $$;
drop trigger if exists dash_items_no_qbo on public.dash_items;
create trigger dash_items_no_qbo before insert or update on public.dash_items
  for each row when (new.product = 'books' and new.kind in ('qboconn', 'qbomirror')) execute function public.dash_items_no_qbo();
delete from public.dash_items where product = 'books' and kind in ('qbomirror', 'qboconn') and company in (select company from public.dash_no_qbo);

-- The result: the new company and what it holds, and the house it is joined to.
select c.name as company, string_agg(e.product || ' ' || e.status, ', ') as holds,
       (select name from public.pub_houses where core_company = c.id limit 1) as publishing_house,
       case when public.dash_qbo_allowed(c.id) then 'QuickBooks allowed' else 'No QuickBooks' end as quickbooks
from public.dash_companies c join public.dash_entitlements e on e.company = c.id
where c.name = 'Dash Publishing LLC' group by c.id, c.name;
