-- Item 598 · the Dash family joined up (13 Dec 2026, the Chair's ruling of 8:49 PM). Runs after 021_growth_and_gaps.sql and
-- 020_ascend_v6.sql. Re-runnable. Founders 72 applied as principles: nothing is sent, posted, filed or paid by any of this; every
-- automatic record is a draft the owner reviews, carries where it came from, is written to the link log, and each link can be
-- switched off by the owner or an admin.
--   1  the gap records in seven apps (kind rules)
--   2  automatic links between the apps (dash_link_settings, dash_link_log, the link triggers)
--   3  the website lead-capture form (dash_capture_lead, callable without signing in, limited per form)
--   4  email and calendar logging (a BCC address per person, and the server sync for Microsoft 365 and Google Calendar)
--   5  Dash Ascend joins Dash Core: one company, one member list and one entitlement across the family; Ascend's own records stay
--      in its own tables because they carry the manager-line privacy rules, and its new kinds (learned, opening, benefit, paperwork)
set client_min_messages = warning;

-- ---------------------------------------------------------------- 1 · the gap records
insert into public.dash_kind_rules(product, kind, read_roles, write_roles, remove_roles) values
  ('crm','article', '{owner,admin,manager,member}', '{owner,admin,manager}', '{owner,admin}'),
  ('growth','dnc', '{owner,admin,manager,member}', '{owner,admin,manager,member}', '{owner,admin}'),
  ('growth','msgtpl', '{owner,admin,manager,member}', '{owner,admin,manager}', '{owner,admin}'),
  ('books','recurring', '{owner,admin,manager}', '{owner,admin,manager}', '{owner,admin}'),
  ('books','credit', '{owner,admin,manager}', '{owner,admin,manager}', '{owner,admin}'),
  ('legal','ownership', '{owner,admin,manager}', '{owner,admin}', '{owner,admin}'),
  ('legal','license', '{owner,admin,manager,member}', '{owner,admin,manager}', '{owner,admin}'),
  ('portal','survey', '{owner,admin,manager,member,guest}', '{owner,admin,manager,member,guest}', '{owner,admin}'),
  ('portal','article', '{owner,admin,manager,member,guest}', '{owner,admin,manager,member}', '{owner,admin}'),
  ('learn','required', '{owner,admin,manager,member}', '{owner,admin,manager}', '{owner,admin}'),
  ('learn','xcert', '{owner,admin,manager,member}', '{owner,admin,manager,member}', '{owner,admin}'),
  ('mentor','slot', '{owner,admin,manager,member}', '{owner,admin,manager}', '{owner,admin}')
on conflict (product, kind) do update set read_roles = excluded.read_roles, write_roles = excluded.write_roles, remove_roles = excluded.remove_roles;

-- ---------------------------------------------------------------- 2 · automatic links between the apps
-- Each rule writes a draft into another app the company holds, once per source record, and logs it. Rules:
--   growth_to_crm     a Growth target account marked "Handed to Dash CRM" → a CRM company and a contact for each prospect in it
--                     (anyone on the do-not-contact list, or who said No to hearing from us, is left out)
--   crm_won_to_books  a CRM deal marked Won → a Draft invoice in Dash Books for the deal's value
--   crm_won_to_portal a CRM deal marked Won → a Client Portal client (Onboarding) if none of that name exists
--   books_to_portal   a Books invoice marked Sent → the invoice in the Client Portal for the client of the same name, shared with the
--                     client's contact email; marked Paid in Books → Paid in the Portal
--   learn_to_ascend   a completion in Learning and Development → a learning record on the person in Dash Ascend
--   ascend_to_books   time off approved in Dash Ascend → paid time off hours on a Books timesheet for the person on payroll of
--                     the same name (the pay period is set by the owner before payroll)
create table if not exists public.dash_link_settings (
  company uuid not null references public.dash_companies(id) on delete cascade,
  rule text not null check (rule in ('growth_to_crm','crm_won_to_books','crm_won_to_portal','books_to_portal','learn_to_ascend','ascend_to_books')),
  on_ boolean not null default true,
  changed_by text not null default public.core_me(),
  changed_at timestamptz not null default now(),
  primary key (company, rule)
);
create table if not exists public.dash_link_log (
  id bigint generated always as identity primary key,
  company uuid not null references public.dash_companies(id) on delete cascade,
  rule text not null,
  source uuid not null,
  target uuid,
  at timestamptz not null default now(),
  note text not null
);
create unique index if not exists dash_link_log_once on public.dash_link_log(company, rule, source) where target is not null;
alter table public.dash_link_settings enable row level security;
alter table public.dash_link_log enable row level security;
revoke all on public.dash_link_settings, public.dash_link_log from anon, authenticated;
drop policy if exists dash_link_log_read on public.dash_link_log;
create policy dash_link_log_read on public.dash_link_log for select to authenticated using (public.core_role(company) in ('owner','admin','manager','support'));
grant select on public.dash_link_log to authenticated;

create or replace function public.dash_link_on(c uuid, r text) returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select on_ from public.dash_link_settings where company = c and rule = r), true) $$;
create or replace function public.dash_holds(c uuid, p text) returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.dash_entitlements where company = c and product = p and (status = 'active' or (status = 'trial' and trial_ends >= current_date))) $$;

-- The owner or an admin switches a link on or off; everyone with a manager role or above reads the settings and the last 50 links.
create or replace function public.dash_link_set(c uuid, r text, turn_on boolean) returns void
language plpgsql volatile security definer set search_path = public as $$
begin
  if public.core_role(c) not in ('owner','admin') then raise exception 'Only the owner or an admin switches a link'; end if;
  insert into public.dash_link_settings(company, rule, on_) values (c, r, turn_on)
    on conflict (company, rule) do update set on_ = excluded.on_, changed_by = public.core_me(), changed_at = now();
  insert into public.dash_audit(company, who, what) values (c, public.core_me(), 'Link ' || r || ' switched ' || case when turn_on then 'on' else 'off' end);
end $$;
create or replace function public.dash_links_read(c uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if coalesce(public.core_role(c), '') not in ('owner','admin','manager','support') then raise exception 'Links are read by managers and above'; end if;
  return jsonb_build_object(
    'rules', (select jsonb_agg(jsonb_build_object('rule', r, 'on', public.dash_link_on(c, r))) from unnest(array['growth_to_crm','crm_won_to_books','crm_won_to_portal','books_to_portal','learn_to_ascend','ascend_to_books']) r),
    'log', coalesce((select jsonb_agg(jsonb_build_object('rule', rule, 'at', at, 'note', note) order by at desc) from (select * from public.dash_link_log where company = c order by at desc limit 50) z), '[]'::jsonb));
end $$;

-- A link writes as the system, so the record's creator reads "Dash link".
create or replace function public.dash_link_put(c uuid, p text, k text, d jsonb) returns uuid
language plpgsql volatile security definer set search_path = public as $$
declare i uuid;
begin
  perform set_config('dash.link', 'on', true);
  insert into public.dash_items(company, product, kind, data) values (c, p, k, d) returning id into i;
  perform set_config('dash.link', '', true);
  return i;
end $$;

create or replace function public.dash_items_links() returns trigger
language plpgsql security definer set search_path = public as $$
declare d jsonb := new.data; o jsonb := case when tg_op = 'UPDATE' then old.data else '{}'::jsonb end; t uuid; cc uuid; x record; n int := 0;
        nm text; em text; tgt uuid; ac uuid; pp uuid; who uuid;
begin
  if coalesce(current_setting('dash.link', true), '') = 'on' then return null; end if;   -- a link never sets off another link
  -- growth_to_crm
  if new.product = 'growth' and new.kind = 'account' and d->>'status' = 'Handed to Dash CRM' and coalesce(o->>'status', '') <> 'Handed to Dash CRM'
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
    insert into public.dash_link_log(company, rule, source, target, note) values (new.company, 'growth_to_crm', new.id, cc, nm || ' handed to Dash CRM with ' || n || ' contact' || case when n = 1 then '' else 's' end);
  end if;
  -- crm_won_to_books and crm_won_to_portal
  if new.product = 'crm' and new.kind = 'deal' and d->>'stage' = 'Won' and coalesce(o->>'stage', '') <> 'Won' then
    select data->>'name' into nm from public.dash_items where company = new.company and product = 'crm' and kind = 'company' and id::text = d->>'company';
    nm := coalesce(nm, d->>'name', 'Customer');
    if public.dash_holds(new.company, 'books') and public.dash_link_on(new.company, 'crm_won_to_books')
       and not exists (select 1 from public.dash_link_log where company = new.company and rule = 'crm_won_to_books' and source = new.id and target is not null) then
      t := public.dash_link_put(new.company, 'books', 'invoice', jsonb_strip_nulls(jsonb_build_object('no', 'DRAFT-' || left(new.id::text, 8), 'customer', nm,
             'date', current_date::text, 'amount', d->>'value', 'currency', 'USD', 'status', 'Draft', 'linked_from', 'Dash CRM')));
      insert into public.dash_link_log(company, rule, source, target, note) values (new.company, 'crm_won_to_books', new.id, t, 'Draft invoice for ' || nm || ' from a won deal');
    end if;
    if public.dash_holds(new.company, 'portal') and public.dash_link_on(new.company, 'crm_won_to_portal')
       and not exists (select 1 from public.dash_link_log where company = new.company and rule = 'crm_won_to_portal' and source = new.id and target is not null) then
      select id into t from public.dash_items where company = new.company and product = 'portal' and kind = 'client' and lower(btrim(data->>'name')) = lower(btrim(nm)) limit 1;
      if t is null then
        t := public.dash_link_put(new.company, 'portal', 'client', jsonb_build_object('name', nm, 'status', 'Onboarding', 'since', current_date::text, 'linked_from', 'Dash CRM'));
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
drop trigger if exists dash_items_links on public.dash_items;
create trigger dash_items_links after insert or update on public.dash_items for each row execute function public.dash_items_links();

-- The creator of a linked record reads "Dash link" rather than the person whose change set it off.
create or replace function public.dash_items_guard() returns trigger language plpgsql as $$
declare who text := case when coalesce(current_setting('dash.link', true), '') = 'on' then 'Dash link' else public.core_me() end;
begin
  if tg_op = 'INSERT' then
    new.version := 1; new.created_at := now(); new.created_by := who; new.updated_at := now(); new.updated_by := who;
    return new;
  end if;
  if new.company <> old.company or new.product <> old.product or new.kind <> old.kind or new.id <> old.id
     or new.created_at <> old.created_at or new.created_by <> old.created_by then
    raise exception 'A record keeps its company, product, kind and creator';
  end if;
  if new.version <> old.version + 1 then raise exception 'Stale write refused: someone changed this record first. Refresh and try again.'; end if;
  new.updated_at := now(); new.updated_by := who;
  return new;
end $$;

-- ---------------------------------------------------------------- 3 · the website lead-capture form
-- A CRM form switched "On the website" takes leads without a sign-in. The form id is the address; each lead becomes a CRM contact
-- (source Website form) and a task for the person named on the form. At most 30 leads an hour per form and 300 a day per company;
-- a filled hidden field (a bot) is dropped quietly. Only name, email, company, phone and message are kept, each length-limited.
create table if not exists public.dash_capture_log (
  id bigint generated always as identity primary key,
  company uuid not null references public.dash_companies(id) on delete cascade,
  form uuid not null,
  at timestamptz not null default now()
);
create index if not exists dash_capture_log_form on public.dash_capture_log(form, at);
alter table public.dash_capture_log enable row level security;
revoke all on public.dash_capture_log from anon, authenticated;

create or replace function public.dash_capture_lead(p_form uuid, p_fields jsonb) returns text
language plpgsql volatile security definer set search_path = public as $$
declare f record; nm text; em text; co text; ph text; msg text; ctc uuid;
begin
  if p_fields is null or jsonb_typeof(p_fields) <> 'object' or pg_column_size(p_fields) > 8000 then raise exception 'The form could not be read'; end if;
  if coalesce(p_fields->>'website', '') <> '' then return 'Thank you'; end if;   -- the hidden field a person never fills
  select company, data into f from public.dash_items where id = p_form and product = 'crm' and kind = 'form';
  if not found or coalesce((f.data->>'live')::boolean, false) is not true then raise exception 'This form is not taking leads'; end if;
  if not public.dash_holds(f.company, 'crm') then raise exception 'This form is not taking leads'; end if;
  if (select count(*) from public.dash_capture_log where form = p_form and at > now() - interval '1 hour') >= 30
     or (select count(*) from public.dash_capture_log where company = f.company and at > now() - interval '1 day') >= 300 then
    raise exception 'Too many messages just now. Please try again later.';
  end if;
  nm := left(btrim(coalesce(p_fields->>'name', '')), 120); em := lower(left(btrim(coalesce(p_fields->>'email', '')), 200));
  co := left(btrim(coalesce(p_fields->>'company', '')), 120); ph := left(btrim(coalesce(p_fields->>'phone', '')), 40); msg := left(btrim(coalesce(p_fields->>'message', '')), 2000);
  if nm = '' or em !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'Give your name and a working email'; end if;
  insert into public.dash_capture_log(company, form) values (f.company, p_form);
  select id into ctc from public.dash_items where company = f.company and product = 'crm' and kind = 'contact' and lower(btrim(data->>'email')) = em limit 1;
  if ctc is null then
    ctc := public.dash_link_put(f.company, 'crm', 'contact', jsonb_strip_nulls(jsonb_build_object('name', nm, 'email', em, 'phone', nullif(ph, ''), 'title', null,
             'source', 'Website form', 'note', nullif(trim(both ' ' from concat_ws(' · ', nullif(co, ''), nullif(msg, ''))), ''), 'linked_from', 'Website form: ' || coalesce(f.data->>'name', 'form'))));
  end if;
  perform public.dash_link_put(f.company, 'crm', 'task', jsonb_strip_nulls(jsonb_build_object('title', 'Answer the website lead: ' || nm || case when co <> '' then ' (' || co || ')' else '' end,
           'due', current_date::text, 'who', f.data->>'owner', 'done', false, 'note', nullif(msg, ''), 'linked_from', 'Website form')));
  insert into public.dash_audit(company, who, what) values (f.company, 'Website form', 'Lead taken on form ' || p_form);
  return 'Thank you';
end $$;
revoke all on function public.dash_capture_lead(uuid, jsonb) from public;
grant execute on function public.dash_capture_lead(uuid, jsonb) to anon, authenticated;

-- ---------------------------------------------------------------- 4 · email and calendar logging
-- The person's BCC address: log+<token>@ the logging domain. The mail worker passes the headers only (sender, recipients, subject, date,
-- message id); the body is never read or kept. A message to or from a CRM contact becomes an activity on that contact. The server sync
-- for Microsoft 365 and Google Calendar writes through dash_sync_activity with the service key only.
create table if not exists public.dash_log_tokens (
  company uuid not null references public.dash_companies(id) on delete cascade,
  email text not null,
  token text not null unique check (token ~ '^[a-z0-9]{24}$'),
  created_at timestamptz not null default now(),
  primary key (company, email)
);
create table if not exists public.dash_sync_seen (
  company uuid not null references public.dash_companies(id) on delete cascade,
  ref text not null,
  at timestamptz not null default now(),
  primary key (company, ref)
);
create table if not exists public.dash_sync_accounts (
  company uuid not null references public.dash_companies(id) on delete cascade,
  email text not null,
  provider text not null check (provider in ('microsoft','google')),
  account text,
  secret text not null,          -- the refresh token, sealed by the server (AES-256-GCM with SYNC_KEY); never readable from a browser
  last_run timestamptz,
  last_note text,
  primary key (company, email, provider)
);
alter table public.dash_log_tokens enable row level security;
alter table public.dash_sync_seen enable row level security;
alter table public.dash_sync_accounts enable row level security;
revoke all on public.dash_log_tokens, public.dash_sync_seen, public.dash_sync_accounts from anon, authenticated;

create or replace function public.dash_log_token(c uuid) returns text
language plpgsql volatile security definer set search_path = public as $$
declare t text;
begin
  if coalesce(public.core_role(c), '') not in ('owner','admin','manager','member') then raise exception 'Only a member of the company has a logging address'; end if;
  select token into t from public.dash_log_tokens where company = c and email = public.core_me();
  if t is null then
    t := substr(translate(encode(gen_random_bytes(24), 'base64'), '+/=ABCDEFGHIJKLMNOPQRSTUVWXYZ', 'abcdefghijklmnopqrstuvwxyzabc'), 1, 24);
    t := regexp_replace(t, '[^a-z0-9]', 'x', 'g');
    insert into public.dash_log_tokens(company, email, token) values (c, public.core_me(), t);
  end if;
  return t;
end $$;
create or replace function public.dash_sync_status(c uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('accounts', coalesce((select jsonb_agg(jsonb_build_object('provider', provider, 'account', account, 'last_run', last_run, 'last_note', last_note))
           from public.dash_sync_accounts where company = c and email = public.core_me()), '[]'::jsonb))
  where public.core_role(c) in ('owner','admin','manager','member') $$;

-- One activity per message or meeting per contact, never twice (ref is the provider's message or event id).
create or replace function public.dash_activity_put(c uuid, who text, p_ref text, p_kind text, subj text, at_date text, people text[]) returns int
language plpgsql volatile security definer set search_path = public as $$
declare x record; n int := 0;
begin
  if not public.dash_holds(c, 'crm') then return 0; end if;
  if exists (select 1 from public.dash_sync_seen s where s.company = c and s.ref = left(p_ref, 300)) then return 0; end if;
  insert into public.dash_sync_seen(company, ref) values (c, left(p_ref, 300));
  for x in select id, data from public.dash_items it where it.company = c and it.product = 'crm' and it.kind = 'contact' and lower(btrim(it.data->>'email')) = any (select lower(btrim(u)) from unnest(people) u) loop
    perform public.dash_link_put(c, 'crm', 'activity', jsonb_strip_nulls(jsonb_build_object('contact', x.id::text, 'company', x.data->>'company', 'type', p_kind,
             'date', left(at_date, 10), 'what', left(coalesce(nullif(btrim(subj), ''), '(no subject)'), 200), 'outcome', 'Logged from ' || who || '''s ' || case when p_kind = 'Meeting' then 'calendar' else 'mail' end, 'by', who, 'linked_from', case when p_kind = 'Meeting' then 'Calendar' else 'Email' end)));
    n := n + 1;
  end loop;
  return n;
end $$;
create or replace function public.dash_log_email(p_token text, p_from text, p_to text[], p_subject text, p_date text, p_msgid text) returns int
language plpgsql volatile security definer set search_path = public as $$
declare tk record;
begin
  select company, email into tk from public.dash_log_tokens where token = lower(btrim(coalesce(p_token, '')));
  if not found then raise exception 'Unknown logging address'; end if;
  if coalesce(array_length(p_to, 1), 0) > 50 or length(coalesce(p_msgid, '')) not between 3 and 300 then raise exception 'The message could not be read'; end if;
  if (select count(*) from public.dash_sync_seen where company = tk.company and at > now() - interval '1 day') >= 2000 then raise exception 'Too many messages logged today'; end if;
  return public.dash_activity_put(tk.company, tk.email, 'mail:' || p_msgid, 'Email', p_subject, coalesce(nullif(p_date, ''), current_date::text), array_append(coalesce(p_to, '{}'), p_from));
end $$;
create or replace function public.dash_sync_activity(c uuid, who text, items jsonb) returns int
language plpgsql volatile security definer set search_path = public as $$
declare it jsonb; n int := 0;
begin
  for it in select * from jsonb_array_elements(coalesce(items, '[]'::jsonb)) loop
    n := n + public.dash_activity_put(c, who, it->>'ref', coalesce(it->>'kind', 'Email'), it->>'subject', it->>'date', array(select jsonb_array_elements_text(coalesce(it->'people', '[]'::jsonb))));
  end loop;
  update public.dash_sync_accounts set last_run = now(), last_note = n || ' activit' || case when n = 1 then 'y' else 'ies' end || ' logged' where company = c and email = who;
  return n;
end $$;
revoke all on function public.dash_log_email(text, text, text[], text, text, text), public.dash_sync_activity(uuid, text, jsonb), public.dash_activity_put(uuid, text, text, text, text, text, text[]),
  public.dash_link_put(uuid, text, text, jsonb), public.dash_items_links() from public, anon, authenticated;
grant execute on function public.dash_log_email(text, text, text[], text, text, text) to anon;   -- the mail worker holds no key beyond the public one; the token is the secret
grant execute on function public.dash_log_token(uuid), public.dash_sync_status(uuid), public.dash_link_set(uuid, text, boolean), public.dash_links_read(uuid) to authenticated;

-- ---------------------------------------------------------------- 5 · Dash Ascend joins Dash Core
alter table public.ascend_companies add column if not exists core_company uuid unique references public.dash_companies(id) on delete set null;

create or replace function public.dash_role_rank(r text) returns int language sql immutable as $$
  select case r when 'owner' then 5 when 'admin' then 4 when 'manager' then 3 when 'member' then 2 when 'guest' then 1 else 0 end $$;

-- One member list: an Ascend person is a member of the company's Dash Core record; a role is never lowered by Ascend.
create or replace function public.ascend_core_member(p public.ascend_people, c uuid, first_admin boolean) returns void
language plpgsql volatile security definer set search_path = public as $$
declare want text := case when p.access = 'admin' then case when first_admin then 'owner' else 'admin' end when p.access = 'manager' then 'manager' else 'member' end;
begin
  insert into public.dash_members(company, email, user_id, name, role, active) values (c, p.email, p.user_id, left(p.name, 120), want, p.active)
    on conflict (company, email) do update set
      name = coalesce(public.dash_members.name, excluded.name),
      user_id = coalesce(public.dash_members.user_id, excluded.user_id),
      role = case when public.dash_role_rank(excluded.role) > public.dash_role_rank(public.dash_members.role) then excluded.role else public.dash_members.role end,
      active = excluded.active;
end $$;

create or replace function public.ascend_join_core(a uuid) returns uuid
language plpgsql volatile security definer set search_path = public as $$
declare co public.ascend_companies; c uuid; p public.ascend_people; first boolean := true;
begin
  select * into co from public.ascend_companies where id = a;
  if not found then raise exception 'No such Ascend company'; end if;
  if auth.uid() is not null and not (public.ascend_is_admin(a) or public.ascend_is_operator()) then raise exception 'Only the Ascend admin or DashRite joins a company to Dash Core'; end if;
  c := co.core_company;
  if c is null then
    insert into public.dash_companies(name, created_by) values (left(btrim(co.name), 120), co.created_by) returning id into c;
    perform set_config('ascend.core', 'on', true);
    update public.ascend_companies set core_company = c where id = a;
    perform set_config('ascend.core', '', true);
  end if;
  for p in select * from public.ascend_people where company_id = a order by (access = 'admin') desc, created_at loop
    perform public.ascend_core_member(p, c, first and p.access = 'admin' and not exists (select 1 from public.dash_members where company = c and role = 'owner'));
    if p.access = 'admin' then first := false; end if;
  end loop;
  insert into public.dash_entitlements(company, product, tier, status) values (c, 'ascend', case co.package when 'pulse' then 'starter' when 'momentum' then 'growth' else 'pro' end,
         case when co.active then 'active' else 'lapsed' end)
    on conflict (company, product) do nothing;
  insert into public.dash_audit(company, who, what) values (c, coalesce(nullif(public.core_me(), ''), 'Dash Core'), 'Dash Ascend company joined Dash Core with ' || (select count(*) from public.ascend_people where company_id = a) || ' people');
  return c;
end $$;

-- The Ascend company guard refuses most column changes; the core link is set only through ascend_join_core.
create or replace function public.ascend_core_link_guard() returns trigger language plpgsql as $$
begin
  if new.core_company is distinct from old.core_company and coalesce(current_setting('ascend.core', true), '') <> 'on' then
    raise exception 'The Dash Core link is set only when the company joins Dash Core';
  end if;
  return new;
end $$;
drop trigger if exists ascend_core_link_guard on public.ascend_companies;
create trigger ascend_core_link_guard before update on public.ascend_companies for each row execute function public.ascend_core_link_guard();

create or replace function public.ascend_core_follow() returns trigger
language plpgsql security definer set search_path = public as $$
declare c uuid;
begin
  if tg_table_name = 'ascend_companies' then perform public.ascend_join_core(new.id); return null; end if;
  select core_company into c from public.ascend_companies where id = new.company_id;
  if c is not null then perform public.ascend_core_member(new, c, new.access = 'admin' and not exists (select 1 from public.dash_members where company = c and role = 'owner')); end if;
  return null;
end $$;
drop trigger if exists ascend_core_company on public.ascend_companies;
create trigger ascend_core_company after insert on public.ascend_companies for each row execute function public.ascend_core_follow();
drop trigger if exists ascend_core_people on public.ascend_people;
create trigger ascend_core_people after insert or update on public.ascend_people for each row execute function public.ascend_core_follow();

-- Ascend's new kinds: learned (written only by the link from Learning and Development), opening (a role being hired), benefit and
-- paperwork (the admin's). Pay and identity numbers are still refused by ascend_v6_guard.
alter table public.ascend_items drop constraint if exists ascend_items_kind_check;
alter table public.ascend_items add constraint ascend_items_kind_check check (kind in
  ('checkin','update','goal','review','praise','plan','feedback','oneonone','timeoff','ack','offboard','hrdate','safety','learned','opening','benefit','paperwork'));
alter table public.ascend_items drop constraint if exists ascend_items_person_check;
alter table public.ascend_items add constraint ascend_items_person_check check (
  person_id is not null or (kind = 'goal' and data->>'level' = 'company') or kind in ('hrdate','safety','opening'));
drop policy if exists "items: who may write" on public.ascend_items;
create policy "items: who may write" on public.ascend_items for insert to authenticated with check (
  author_id = public.ascend_me(company_id) and kind <> 'learned' and (
    (kind = 'goal' and data->>'level' = 'company' and public.ascend_is_admin(company_id))
    or (kind in ('hrdate','safety','opening') and person_id is null and public.ascend_is_admin(company_id))
    or (kind in ('benefit','paperwork') and person_id is not null and public.ascend_is_admin(company_id))
    or (kind = 'praise' and person_id is not null)
    or (kind = 'feedback' and person_id is not null and person_id <> public.ascend_me(company_id) and coalesce(data->>'type', 'given') in ('given', 'request'))
    or (kind = 'ack' and person_id = public.ascend_me(company_id))
    or (kind = 'offboard' and person_id is not null and person_id <> public.ascend_me(company_id)
        and (public.ascend_manages(company_id, person_id) or public.ascend_is_admin(company_id)))
    or (kind not in ('praise','feedback','ack','offboard','hrdate','safety','opening','benefit','paperwork') and not (kind = 'goal' and data->>'level' = 'company')
        and (person_id = public.ascend_me(company_id) or public.ascend_manages(company_id, person_id) or public.ascend_is_admin(company_id))
        and not (kind = 'review' and person_id = public.ascend_me(company_id) and coalesce(data->>'type', 'self') <> 'self'))
  )
);
-- A learning record is changed by nobody; the admin may remove one.
drop policy if exists "items: the author or the admin changes" on public.ascend_items;
create policy "items: the author or the admin changes" on public.ascend_items for update to authenticated
  using (kind <> 'learned' and (author_id = public.ascend_me(company_id) or public.ascend_is_admin(company_id)))
  with check (kind <> 'learned' and (author_id = public.ascend_me(company_id) or public.ascend_is_admin(company_id)));

-- ascend_to_books: time off approved in Ascend becomes paid time off hours on a Books timesheet, once.
create or replace function public.ascend_items_links() returns trigger
language plpgsql security definer set search_path = public as $$
declare c uuid; nm text; emp uuid; t uuid;
begin
  if new.kind <> 'timeoff' or coalesce(new.data->>'status', '') <> 'approved' or (tg_op = 'UPDATE' and coalesce(old.data->>'status', '') = 'approved') then return null; end if;
  select core_company into c from public.ascend_companies where id = new.company_id;
  if c is null or not public.dash_holds(c, 'books') or not public.dash_link_on(c, 'ascend_to_books') then return null; end if;
  if exists (select 1 from public.dash_link_log where company = c and rule = 'ascend_to_books' and source = new.id and target is not null) then return null; end if;
  select name into nm from public.ascend_people where id = new.person_id;
  select id into emp from public.dash_items where company = c and product = 'books' and kind = 'employee' and lower(btrim(data->>'name')) = lower(btrim(coalesce(nm, ''))) limit 1;
  if emp is null then
    insert into public.dash_link_log(company, rule, source, target, note) values (c, 'ascend_to_books', new.id, null, 'No person on payroll named ' || coalesce(nm, '?') || '; time off not carried to Books');
    return null;
  end if;
  t := public.dash_link_put(c, 'books', 'timesheet', jsonb_build_object('employee', emp::text, 'period', coalesce(new.data->>'to', new.data->>'from'), 'regular', '0', 'overtime', '0',
         'pto', new.data->>'hours', 'linked_from', 'Dash Ascend', 'note', 'Time off ' || coalesce(new.data->>'from', '') || ' to ' || coalesce(new.data->>'to', '') || '; set the pay period ending before payroll'));
  insert into public.dash_link_log(company, rule, source, target, note) values (c, 'ascend_to_books', new.id, t, coalesce(nm, '') || ': ' || coalesce(new.data->>'hours', '?') || ' hours of time off on a Books timesheet');
  return null;
end $$;
drop trigger if exists ascend_items_links on public.ascend_items;
create trigger ascend_items_links after insert or update on public.ascend_items for each row execute function public.ascend_items_links();
revoke all on function public.ascend_items_links(), public.ascend_core_follow(), public.ascend_core_member(public.ascend_people, uuid, boolean) from public, anon, authenticated;
grant execute on function public.ascend_join_core(uuid) to authenticated;

-- Every Ascend company already on file joins now (re-runnable: a joined company only has its members brought up to date).
do $$ declare a uuid; begin for a in select id from public.ascend_companies loop perform public.ascend_join_core(a); end loop; end $$;

-- The server's service key runs the sync writer (Supabase's service_role); no browser role can.
do $$ begin if exists (select 1 from pg_roles where rolname = 'service_role') then
  grant execute on function public.dash_sync_activity(uuid, text, jsonb) to service_role;
  grant select, insert, update on public.dash_sync_accounts to service_role;
end if; end $$;
