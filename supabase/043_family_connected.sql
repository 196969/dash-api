-- Item 667 · the Chair's order of 1 Jan 2027: the eight standalones, the main Dash Raptor, Dash Brain and Second Seat read one another, and every app has
-- working folders. Nothing on file is changed or removed. Re-runnable.
-- ---------------------------------------------------------------- 1 · one reading of every app, for the owner
create or replace function public.dash_num(t text) returns numeric language sql immutable set search_path = public as $$
  select case when regexp_replace(coalesce(t, ''), '[$, ]', '', 'g') ~ '^-?[0-9]+(\.[0-9]+)?$' then regexp_replace(t, '[$, ]', '', 'g')::numeric else 0 end $$;
create or replace function public.dash_yes(t text) returns boolean language sql immutable set search_path = public as $$ select coalesce(t, '') in ('true','Yes') $$;
create or replace function public.dash_say(n bigint, one text, many text default null) returns text language sql immutable set search_path = public as $$
  select case when n > 0 then n || ' ' || case when n = 1 then one else coalesce(many, one || 's') end end $$;

-- Counts and totals only: never a name, a note, a score, a dispute or a concern's words. late = its day has passed. soon = it is waiting, or its day is near.
create or replace function public.dash_pulse_app(p text, c uuid) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare t text := ((now() at time zone 'America/New_York')::date)::text; w7 text := ((now() at time zone 'America/New_York')::date + 7)::text; w14 text := ((now() at time zone 'America/New_York')::date + 14)::text;
        w30 text := ((now() at time zone 'America/New_York')::date + 30)::text; ago7 text := ((now() at time zone 'America/New_York')::date - 7)::text; r jsonb; n bigint; last timestamptz;
begin
  if p = 'ascend' then select count(*), max(created_at) into n, last from public.ascend_items where company_id = c;
  elsif p = 'publishing' then select count(*), max(created_at) into n, last from public.pub_items where house_id = c;
  else select count(*), max(created_at) into n, last from public.dash_items where company = c and product = p; end if;
  with it as (select kind k, data d, id::text i from public.dash_items where company = c and product = p and p not in ('ascend','publishing')
              union all select kind, data, id::text from public.ascend_items where company_id = c and p = 'ascend'
              union all select kind, data, id::text from public.pub_items where house_id = c and p = 'publishing')
  select case p
    when 'crm' then jsonb_build_object(
      'figures', jsonb_build_array(jsonb_build_array('Open deals', (select count(*) from it where k='deal' and coalesce(d->>'stage','') not in ('Won','Lost'))), jsonb_build_array('Pipeline', '$' || to_char((select coalesce(sum(public.dash_num(d->>'value')),0) from it where k='deal' and coalesce(d->>'stage','') not in ('Won','Lost')), 'FM999,999,999,990')),
                 jsonb_build_array('Leads being worked', (select count(*) from it where k='lead' and coalesce(d->>'status','New') in ('New','Working')))),
      'late', jsonb_build_array(public.dash_say((select count(*) from it where k='task' and not public.dash_yes(d->>'done') and coalesce(d->>'due','')<>'' and d->>'due'<t), 'task overdue', 'tasks overdue'), public.dash_say((select count(*) from it where k='deal' and coalesce(d->>'stage','') not in ('Won','Lost') and (coalesce(d->>'next_date','')='' or d->>'next_date'<t)), 'deal with no next step or a late one', 'deals with no next step or a late one')),
      'soon', jsonb_build_array(public.dash_say((select count(*) from it where k='enrollment' and coalesce(d->>'status','Active')='Active' and coalesce(d->>'next_due','')<>'' and d->>'next_due'<=t), 'touch due', 'touches due'), public.dash_say((select count(*) from it where k='task' and not public.dash_yes(d->>'done') and d->>'due'=t), 'task due today', 'tasks due today')))
    when 'books' then jsonb_build_object(
      'figures', jsonb_build_array(jsonb_build_array('Owed to you', '$' || to_char((select coalesce(sum(public.dash_num(d->>'amount')),0) from it where k='invoice' and d->>'status'='Sent') - (select coalesce(sum(public.dash_num(y.d->>'amount')),0) from it y join it v on v.k='invoice' and v.i=y.d->>'invoice' and v.d->>'status'='Sent' where y.k='payment'), 'FM999,999,999,990.00')),
                 jsonb_build_array('Bills to pay', '$' || to_char((select coalesce(sum(public.dash_num(d->>'amount')),0) from it where k='bill' and d->>'status'='To pay'), 'FM999,999,999,990.00')), jsonb_build_array('Copied to QuickBooks', (select count(*) from it where k='qbomirror' and d->>'status'='Mirrored'))),
      'late', jsonb_build_array(public.dash_say((select count(*) from it where k='invoice' and d->>'status'='Sent' and coalesce(d->>'due','')<>'' and d->>'due'<t), 'invoice overdue', 'invoices overdue'), public.dash_say((select count(*) from it where k='bill' and d->>'status'='To pay' and coalesce(d->>'due','')<>'' and d->>'due'<t), 'bill past due', 'bills past due'), public.dash_say((select count(*) from it where k='qbomirror' and d->>'status'='Refused'), 'record refused by QuickBooks', 'records refused by QuickBooks')),
      'soon', jsonb_build_array(public.dash_say((select count(*) from it where k='bill' and d->>'status'='To pay' and d->>'due' between t and w7), 'bill due within a week', 'bills due within a week'), public.dash_say((select count(*) from it where k='paychange' and d->>'status'='For the owner'), 'pay change waiting for you', 'pay changes waiting for you'), public.dash_say((select count(*) from it where k='qbomirror' and coalesce(d->>'status','Waiting')='Waiting'), 'record waiting for QuickBooks', 'records waiting for QuickBooks')))
    when 'growth' then jsonb_build_object(
      'figures', jsonb_build_array(jsonb_build_array('Accounts', (select count(*) from it where k='account')), jsonb_build_array('Prospects', (select count(*) from it where k='prospect')), jsonb_build_array('Touches, last 7 days', (select count(*) from it where k='touch' and d->>'date'>=ago7) + (select count(*) from it where k='hltouch' and left(d->>'sent',10)>=ago7))),
      'late', jsonb_build_array(public.dash_say((select count(*) from it where k='prospect' and d->>'seqstate'='Running' and coalesce(d->>'nexttouch','')<>'' and d->>'nexttouch'<t and not public.growth_stopped(c, i)), 'touch overdue', 'touches overdue'), public.dash_say((select count(*) from it where k='event' and not public.dash_yes(d->>'done') and coalesce(d->>'followup','')<>'' and d->>'followup'<t), 'event follow-up overdue', 'event follow-ups overdue')),
      'soon', jsonb_build_array(public.dash_say((select count(*) from it where k='prospect' and d->>'seqstate'='Running' and d->>'nexttouch'=t and not public.growth_stopped(c, i)), 'touch due today', 'touches due today'), public.dash_say((select count(*) from it where k='question' and coalesce(nullif(d->>'status',''),'Open')='Open'), 'buyer question to answer', 'buyer questions to answer')))
    when 'legal' then jsonb_build_object(
      'figures', jsonb_build_array(jsonb_build_array('Contracts in force', (select count(*) from it where k='contract' and d->>'status'='Signed' and (coalesce(d->>'end','')='' or d->>'end'>=t or public.dash_yes(d->>'auto')))), jsonb_build_array('Entities', (select count(*) from it where k='entity')), jsonb_build_array('State requirements with a source', (select count(*) from it where k='stateline' and d->>'status' in ('Met','Not met') and coalesce(d->>'src','')<>'') || ' of ' || (select count(*) from it where k='stateline' and coalesce(d->>'status','')<>'Not applicable'))),
      'late', jsonb_build_array(public.dash_say((select count(*) from it where k in ('obligation','compliance') and not public.dash_yes(d->>'done') and coalesce(d->>'due','')<>'' and d->>'due'<t), 'obligation or filing overdue', 'obligations or filings overdue'), public.dash_say((select count(*) from it where k='entity' and coalesce(d->>'annual','')<>'' and d->>'annual'<t), 'annual report overdue', 'annual reports overdue')),
      'soon', jsonb_build_array(public.dash_say((select count(*) from it where k='contract' and coalesce(d->>'status','')<>'Ended' and coalesce(d->>'end','') ~ '^\d{4}-\d\d-\d\d$' and ((d->>'end')::date - public.dash_num(d->>'notice')::int)::text between t and w30), 'contract with a notice date within 30 days', 'contracts with a notice date within 30 days'), public.dash_say((select count(*) from it where k='compliance' and not public.dash_yes(d->>'done') and d->>'due' between t and w14), 'filing due within two weeks', 'filings due within two weeks'), public.dash_say((select count(*) from it where k='approval' and d->>'decision'='Waiting'), 'approval waiting', 'approvals waiting'), public.dash_say((select count(*) from it where k='gate' and coalesce(d->>'closed','')='' and coalesce(d->>'outcome','')<>'Cleared'), 'action held at the legal gate', 'actions held at the legal gate')))
    when 'learn' then jsonb_build_object(
      'figures', jsonb_build_array(jsonb_build_array('Live courses', (select count(*) from it where k='course' and d->>'status'='Live')), jsonb_build_array('Courses finished', (select count(*) from it where k='completion')), jsonb_build_array('Certificates', (select count(*) from it where k='certificate'))),
      'late', jsonb_build_array(public.dash_say((select count(*) from it where k='required' and not public.dash_yes(d->>'done') and coalesce(d->>'done','') in ('','false','No') and coalesce(d->>'due','')<>'' and d->>'due'<t), 'required course overdue', 'required courses overdue'), public.dash_say((select count(*) from it a where a.k='assignment' and coalesce(a.d->>'due','')<>'' and a.d->>'due'<t and not exists (select 1 from it x where x.k='completion' and x.d->>'course'=a.d->>'course' and lower(x.d->>'email')=lower(a.d->>'email'))), 'assigned course overdue', 'assigned courses overdue')),
      'soon', jsonb_build_array(public.dash_say((select count(*) from it where k='trequest' and coalesce(nullif(d->>'status',''),'Asked')='Asked'), 'training request to answer', 'training requests to answer'), public.dash_say((select count(*) from it where k='xcert' and d->>'expires' between t and w30), 'license expiring within 30 days', 'licenses expiring within 30 days')))
    when 'mentor' then jsonb_build_object(
      'figures', jsonb_build_array(jsonb_build_array('Mentors', (select count(*) from it where k='mentor')), jsonb_build_array('Members', (select count(*) from it where k='mmember' and d->>'status'='Active')), jsonb_build_array('Live matches', (select count(*) from it where k='pairing' and d->>'status'='Active'))),
      'late', jsonb_build_array(public.dash_say((select count(*) from it where k='candidate' and coalesce(d->>'nextDate','')<>'' and d->>'nextDate'<t and coalesce(d->>'stage','') not in ('Seated','Not now')), 'candidate follow-up overdue', 'candidate follow-ups overdue')),
      'soon', jsonb_build_array(public.dash_say((select count(*) from it where k='pairing' and d->>'status'='Proposed'), 'match waiting for you', 'matches waiting for you'), public.dash_say((select count(*) from it where k='concern' and coalesce(nullif(d->>'status',''),'Open')='Open'), 'concern open', 'concerns open')))
    when 'ascend' then jsonb_build_object(
      'figures', jsonb_build_array(jsonb_build_array('People', (select count(*) from public.ascend_people where company_id=c and active)), jsonb_build_array('Goals', (select count(*) from it where k='goal')), jsonb_build_array('Check-ins', (select count(*) from it where k='checkin'))),
      'late', jsonb_build_array(public.dash_say((select count(*) from it where k='hrdate' and not public.dash_yes(d->>'done') and coalesce(d->>'due','')<>'' and d->>'due'<t), 'HR date overdue', 'HR dates overdue')),
      'soon', jsonb_build_array(public.dash_say((select count(*) from it where k='hrdate' and not public.dash_yes(d->>'done') and d->>'due' between t and w7), 'HR date due within a week', 'HR dates due within a week'), public.dash_say((select count(*) from it where k='timeoff' and coalesce(nullif(d->>'status',''),'requested')='requested'), 'time-off request to answer', 'time-off requests to answer')))
    when 'publishing' then jsonb_build_object(
      'figures', jsonb_build_array(jsonb_build_array('Titles', (select count(*) from it where k='title')), jsonb_build_array('Launch tasks open', (select count(*) from it where k='task' and not public.dash_yes(d->>'done'))), jsonb_build_array('Royalty lines', (select count(*) from it where k='sale'))),
      'late', jsonb_build_array(public.dash_say((select count(*) from it where k='task' and not public.dash_yes(d->>'done') and coalesce(d->>'due','')<>'' and d->>'due'<t), 'launch task overdue', 'launch tasks overdue')),
      'soon', jsonb_build_array(public.dash_say((select count(*) from it where k='task' and not public.dash_yes(d->>'done') and d->>'due' between t and w7), 'launch task due within a week', 'launch tasks due within a week'), public.dash_say((select count(*) from it where k='right' and d->>'status'='Licensed' and d->>'term_end' between t and w30), 'license ending within 30 days', 'licenses ending within 30 days')))
    else jsonb_build_object('figures','[]'::jsonb,'late','[]'::jsonb,'soon','[]'::jsonb) end into r;
  return jsonb_build_object('app', p, 'records', n, 'last', last, 'figures', r->'figures',
    'late', coalesce((select jsonb_agg(x) from jsonb_array_elements(r->'late') x where x <> 'null'::jsonb), '[]'::jsonb), 'soon', coalesce((select jsonb_agg(x) from jsonb_array_elements(r->'soon') x where x <> 'null'::jsonb), '[]'::jsonb));
end $$;

-- The owner's own companies and houses, and nobody else's.
create or replace function public.dash_family_pulse() returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('at', now(), 'apps', coalesce((select jsonb_agg(z.j || jsonb_build_object('company', z.co) order by z.o, z.co) from (
    select public.dash_pulse_app(e.product, x.id) j, x.name co, array_position(array['crm','books','growth','legal','ascend','learn','mentor','publishing'], e.product) o
      from public.dash_entitlements e join public.dash_companies x on x.id = e.company where e.product <> 'ascend' and e.product <> 'portal' and public.core_role(x.id) = 'owner'
    union all select public.dash_pulse_app('ascend', a.id), a.name, 5 from public.ascend_companies a where public.ascend_is_owner(a.id)
    union all select public.dash_pulse_app('publishing', h.id), h.name, 8 from public.pub_houses h where public.pub_role(h.id) = 'owner') z), '[]'::jsonb)) $$;

-- ---------------------------------------------------------------- 2 · working folders, the same in all eight apps
create table if not exists public.dash_folders (id uuid primary key default gen_random_uuid(), company uuid not null, product text not null check (product in ('crm','books','growth','legal','ascend','learn','mentor','publishing')),
  name text not null check (length(btrim(name)) between 1 and 80), who text not null default 'Everyone on staff' check (who in ('Everyone on staff','Leaders','Owner and admins','Owner only')),
  created_by text, created_at timestamptz not null default now());
create unique index if not exists dash_folders_name on public.dash_folders (company, product, lower(btrim(name)));
-- 4 owner, 3 admin, 2 leader, 1 staff, 0 nobody. A guest, a mentoring member and an author from outside hold no seat here.
create or replace function public.dash_seat(c uuid, p text) returns int language plpgsql stable security definer set search_path = public as $$
declare r text;
begin
  if auth.uid() is null then return 0; end if;
  if p = 'publishing' then r := public.pub_role(c); return case r when 'owner' then 4 when 'staff' then 1 else 0 end; end if;
  if p = 'ascend' then select access into r from public.ascend_people where id = public.ascend_me(c) and active; return case r when 'owner' then 4 when 'admin' then 3 when 'manager' then 2 when 'employee' then 1 else 0 end; end if;
  if not exists (select 1 from public.dash_entitlements where company = c and product = p) then return 0; end if;
  r := public.core_role(c); return case r when 'owner' then 4 when 'admin' then 3 when 'manager' then 2 when 'member' then case when p = 'mentor' then 0 else 1 end else 0 end;
end $$;
create or replace function public.dash_folder_need(w text) returns int language sql immutable set search_path = public as $$ select case w when 'Owner only' then 4 when 'Owner and admins' then 3 when 'Leaders' then 2 else 1 end $$;
create or replace function public.dash_folder_empty(c uuid, p text, f uuid) returns boolean language sql stable security definer set search_path = public as $$
  select not exists (select 1 from storage.objects where bucket_id = 'dash-files' and name like c::text || '/' || p || '/fld/' || f::text || '/%') $$;
create or replace function public.dash_folder_guard() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then new.created_by := coalesce(nullif(public.core_me(), ''), new.created_by); new.created_at := now(); new.name := btrim(new.name); return new; end if;
  if new.company <> old.company or new.product <> old.product then raise exception 'A folder stays in its own app'; end if;
  new.created_by := old.created_by; new.created_at := old.created_at; new.name := btrim(new.name); return new;
end $$;
drop trigger if exists dash_folder_guard on public.dash_folders;
create trigger dash_folder_guard before insert or update on public.dash_folders for each row execute function public.dash_folder_guard();
alter table public.dash_folders enable row level security;
revoke all on public.dash_folders from anon; grant select, insert, update, delete on public.dash_folders to authenticated;
drop policy if exists "folders: read" on public.dash_folders; create policy "folders: read" on public.dash_folders for select to authenticated using (public.dash_seat(company, product) >= public.dash_folder_need(who));
drop policy if exists "folders: add" on public.dash_folders; create policy "folders: add" on public.dash_folders for insert to authenticated with check (public.dash_seat(company, product) >= 2 and public.dash_seat(company, product) >= public.dash_folder_need(who));
drop policy if exists "folders: change" on public.dash_folders; create policy "folders: change" on public.dash_folders for update to authenticated using (public.dash_seat(company, product) >= 3 and public.dash_seat(company, product) >= public.dash_folder_need(who)) with check (public.dash_seat(company, product) >= public.dash_folder_need(who));
drop policy if exists "folders: remove an empty one" on public.dash_folders; create policy "folders: remove an empty one" on public.dash_folders for delete to authenticated using (public.dash_seat(company, product) >= 3 and public.dash_seat(company, product) >= public.dash_folder_need(who) and public.dash_folder_empty(company, product, id));

-- A file in a folder follows the folder. Anyone who can open it can add to it; a leader or above removes.
create or replace function public.dash_folder_file_can(path text, what text) returns boolean language plpgsql stable security definer set search_path = public as $$
declare c uuid; f uuid; p text := split_part(path, '/', 2); s int; w text;
begin
  begin c := split_part(path, '/', 1)::uuid; f := split_part(path, '/', 4)::uuid; exception when others then return false; end;
  if split_part(path, '/', 5) = '' or split_part(path, '/', 6) <> '' then return false; end if;
  select who into w from public.dash_folders where id = f and company = c and product = p; if not found then return false; end if;
  s := public.dash_seat(c, p); if s < public.dash_folder_need(w) then return false; end if;
  return what in ('read','write') or (what = 'remove' and s >= 2);
end $$;
drop policy if exists "dash_files_read" on storage.objects;
create policy "dash_files_read" on storage.objects for select to authenticated using (bucket_id = 'dash-files' and case when split_part(name,'/',3) = 'fld' then public.dash_folder_file_can(name,'read') when split_part(name,'/',2) in ('ascend','publishing') then public.dash_file_can_ap(name,'read') else public.dash_file_can(name,'read') end);
drop policy if exists "dash_files_add" on storage.objects;
create policy "dash_files_add" on storage.objects for insert to authenticated with check (bucket_id = 'dash-files' and case when split_part(name,'/',3) = 'fld' then public.dash_folder_file_can(name,'write') when split_part(name,'/',2) in ('ascend','publishing') then public.dash_file_can_ap(name,'write') else public.dash_file_can(name,'write') end);
drop policy if exists "dash_files_remove" on storage.objects;
create policy "dash_files_remove" on storage.objects for delete to authenticated using (bucket_id = 'dash-files' and case when split_part(name,'/',3) = 'fld' then public.dash_folder_file_can(name,'remove') when split_part(name,'/',2) in ('ascend','publishing') then (public.dash_file_can_ap(name,'remove') or (owner = auth.uid() and public.dash_file_can_ap(name,'read'))) else public.dash_file_can(name,'remove') end);
-- Every file the reader may open in one app, in one list. It runs as the reader, so the rules above decide each line.
create or replace function public.dash_files_list(c uuid, p text) returns table(path text, size bigint, at timestamptz) language sql stable security invoker set search_path = public as $$
  select o.name, coalesce((o.metadata->>'size')::bigint, 0), o.created_at from storage.objects o where o.bucket_id = 'dash-files' and o.name like c::text || '/' || p || '/%' order by o.created_at desc limit 1000 $$;

revoke all on function public.dash_num(text), public.dash_yes(text), public.dash_say(bigint, text, text), public.dash_pulse_app(text, uuid), public.dash_family_pulse(), public.dash_seat(uuid, text), public.dash_folder_need(text), public.dash_folder_empty(uuid, text, uuid), public.dash_folder_guard(), public.dash_folder_file_can(text, text), public.dash_files_list(uuid, text) from public, anon, authenticated;
grant execute on function public.dash_family_pulse(), public.dash_seat(uuid, text), public.dash_folder_need(text), public.dash_folder_empty(uuid, text, uuid), public.dash_folder_file_can(text, text), public.dash_files_list(uuid, text) to authenticated;

-- What the Chair should see: nine lines, one for each app and company, with Owner on every one and its live reading.
select s.app, s.company, s.your_seat, (q.j->>'records')::int as records, coalesce(nullif((select string_agg(v #>> '{}', '; ') from jsonb_array_elements((q.j->'late') || (q.j->'soon')) v), ''), 'nothing waiting') as now_waiting
  from public.dash_chair_seats() s
  cross join lateral (select case s.app when 'Dash Ascend' then public.dash_pulse_app('ascend', (select id from public.ascend_companies where name = s.company limit 1)) when 'Dash Publishing' then public.dash_pulse_app('publishing', (select id from public.pub_houses where name = s.company limit 1))
    else public.dash_pulse_app(case s.app when 'Dash Raptor' then 'crm' when 'Dash Books' then 'books' when 'Dash Growth' then 'growth' when 'Dash Legal' then 'legal' when 'Dash Learning and Development' then 'learn' else 'mentor' end, (select id from public.dash_companies where name = s.company limit 1)) end j) q
 order by 1, 2;
