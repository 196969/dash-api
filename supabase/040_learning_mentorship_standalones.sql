-- 040 · Item 664 · Dash Learning and Development and Dash Mentorship stand alone (the Chair's order, 1 Jan 2027).
-- The apps are app-learn.html and app-mentorship.html. Records stay Dash Core items of products 'learn' and 'mentor'; no record, kind or field
-- on file changes. What this adds:
--   1  new kinds for both apps, each with who reads, writes and removes it
--   2  a row rule for these two products: a learner reads only their own learning records; a member reads only their own match, sessions, goals
--      and certificates; a mentor reads only the matches they hold; session notes and feedback are read by the Chair and the two people in the
--      match, and by nobody else. Before this, any member of the company could read every record of these kinds
--   3  quiz answers never reach a learner: the database asks, grades and records (learn_quiz, learn_grade)
--   4  a certificate needs the work behind it, and its number comes from the database
--   5  the five refusals of Dash Mentorship, a cap of three members a mentor, adults only, and only the Chair approves or certifies
--   6  the 24-month deletion, done by the Chair, with a record that holds no name (mentor_erase)
--   7  Dash Mentorship as its own company, so a mentor or member never becomes a member of DashRite Advisory LLC; DashRite Advisory LLC holds learn
-- Re-runnable. Run once in the Supabase SQL editor; nothing else is needed.
set client_min_messages = warning;

-- ---------------------------------------------------------------- 1 · kinds
insert into public.dash_kind_rules(product, kind, read_roles, write_roles, remove_roles) values
  ('learn','quiz',       '{owner,admin,manager}',        '{owner,admin,manager}',        '{owner,admin,manager}'),
  ('learn','completion', '{owner,admin,manager,member}', '{owner,admin,manager}',        '{owner,admin}'),
  ('learn','progress',   '{owner,admin,manager,member}', '{owner,admin,manager,member}', '{owner,admin}'),
  ('learn','attempt',    '{owner,admin,manager,member}', '{}',                           '{owner}'),
  ('learn','rating',     '{owner,admin,manager,member}', '{owner,admin,manager,member}', '{}'),
  ('learn','roster',     '{owner,admin,manager,member}', '{owner,admin,manager}',        '{owner,admin,manager}'),
  ('learn','trequest',   '{owner,admin,manager,member}', '{owner,admin,manager,member}', '{owner,admin}'),
  ('learn','fcheck',     '{owner,admin,manager,member}', '{owner,admin,manager}',        '{owner,admin}'),
  ('learn','exec',       '{owner,admin,manager,member}', '{owner,admin}',                '{owner}'),
  ('learn','credit',     '{owner,admin,manager,member}', '{owner,admin}',                '{owner,admin}'),
  ('learn','setting',    '{owner,admin,manager,member}', '{owner,admin}',                '{owner,admin}'),
  ('mentor','mmember',   '{owner,admin,manager,member}', '{owner,admin}',                '{owner}'),
  ('mentor','pairing',   '{owner,admin,manager,member}', '{owner,admin}',                '{owner}'),
  ('mentor','certificate','{owner,admin,manager,member}','{owner}',                      '{owner}'),
  ('mentor','registration','{owner,admin,manager,member}','{owner,admin,manager,member}','{owner,admin}'),
  ('mentor','consent',   '{owner,admin,manager,member}', '{owner,admin,manager,member}', '{owner}'),
  ('mentor','office',    '{owner,admin,manager,member}', '{owner,admin,manager}',        '{owner,admin}'),
  ('mentor','attend',    '{owner,admin,manager,member}', '{owner,admin,manager}',        '{owner,admin}'),
  ('mentor','msign',     '{owner,admin,manager,member}', '{owner,admin,manager}',        '{owner}'),
  ('mentor','circle',    '{owner,admin,manager,member}', '{owner,admin}',                '{owner}'),
  ('mentor','cmeet',     '{owner,admin,manager,member}', '{owner,admin}',                '{owner,admin}'),
  ('mentor','standard',  '{owner,admin,manager}',        '{owner,admin}',                '{owner}'),
  ('mentor','mtrain',    '{owner,admin,manager}',        '{owner,admin,manager}',        '{owner}'),
  ('mentor','concern',   '{owner,admin,manager,member}', '{owner,admin,manager,member}', '{owner}'),
  ('mentor','erasure',   '{owner,admin}',                '{}',                           '{}'),
  ('mentor','setting',   '{owner,admin,manager,member}', '{owner,admin}',                '{owner,admin}')
on conflict (product, kind) do update set read_roles = excluded.read_roles, write_roles = excluded.write_roles, remove_roles = excluded.remove_roles;

-- ---------------------------------------------------------------- 2 · the row rule
create or replace function public.dash_mail(d jsonb, k text default 'email') returns text language sql immutable as $$ select lower(btrim(coalesce(d->>k, ''))) $$;
-- Which side of a match this person is on: mentor, member, or null. Read from the mentor's and the member's own email.
create or replace function public.mentor_side(c uuid, pid text) returns text
language sql stable security definer set search_path = public as $$
  select case
    when public.core_me() = '' then null
    when exists (select 1 from public.dash_items p join public.dash_items m on m.company = p.company and m.product = 'mentor' and m.kind = 'mentor' and m.id::text = p.data->>'mentor'
                 where p.company = c and p.product = 'mentor' and p.kind = 'pairing' and p.id::text = pid and public.dash_mail(m.data) = public.core_me()) then 'mentor'
    when exists (select 1 from public.dash_items p join public.dash_items m on m.company = p.company and m.product = 'mentor' and m.kind = 'mmember' and m.id::text = p.data->>'member'
                 where p.company = c and p.product = 'mentor' and p.kind = 'pairing' and p.id::text = pid and public.dash_mail(m.data) = public.core_me()) then 'member' end $$;

create or replace function public.dash_row_ok(c uuid, p text, k text, i uuid, d jsonb, cby text, what text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare r text := public.core_role(c); me text := public.core_me(); mine boolean; side text;
begin
  if p not in ('learn','mentor') then return true; end if;
  if r is null or me = '' then return false; end if;
  mine := public.dash_mail(d) = me;
  if p = 'learn' then
    -- A rating is anonymous: only the person who gave it reads it back. Averages come from learn_ratings once three people answered.
    if k = 'rating' then return mine and lower(coalesce(cby, '')) = me; end if;
    if k = 'progress' and what = 'write' then return mine; end if;
    if r in ('owner','admin') then return true; end if;
    if r = 'support' then return what = 'read'; end if;
    if k in ('exec','credit') then return mine; end if;   -- a place on the Executive Leader Program is between the person and the owner
    if r = 'manager' then return true; end if;
    if k in ('assignment','completion','attempt','progress','signoff','certificate','skill','required','xcert','devpath','roster','trequest','fcheck') then return mine; end if;
    return true;
  end if;
  -- Dash Mentorship
  if k = 'session' then side := public.mentor_side(c, d->>'pairing'); return r = 'owner' or side = 'mentor' or (side = 'member' and what = 'read'); end if;
  if k = 'mfeedback' then
    side := public.mentor_side(c, coalesce(nullif(d->>'pairing', ''), (select data->>'pairing' from public.dash_items where company = c and product = 'mentor' and kind = 'session' and id::text = d->>'session')));
    if what = 'write' then return (side = 'member' and d->>'from' = 'Member') or (side = 'mentor' and d->>'from' = 'Mentor'); end if;
    return r = 'owner' or side is not null;
  end if;
  if k = 'concern' then
    if what = 'write' and r in ('manager','member') then return mine; end if;
    if r = 'owner' then return true; end if;
    return mine or (r = 'admin' and public.dash_mail(d, 'about_email') <> me);
  end if;
  if r = 'owner' then return true; end if;
  if r = 'support' then return what = 'read'; end if;
  if r = 'admin' then return true; end if;
  if k = 'pairing' then return public.mentor_side(c, i::text) is not null; end if;
  if k in ('mgoal','msign') then side := public.mentor_side(c, d->>'pairing'); return side = 'mentor' or (side = 'member' and what = 'read'); end if;
  if k = 'consent' then if what = 'write' then return mine; end if; return mine or public.mentor_side(c, d->>'pairing') = 'mentor'; end if;
  if k = 'certificate' then return mine or public.mentor_side(c, d->>'pairing') = 'mentor'; end if;
  if k = 'mmember' then
    return mine or (r = 'manager' and exists (select 1 from public.dash_items q where q.company = c and q.product = 'mentor' and q.kind = 'pairing' and q.data->>'member' = i::text and public.mentor_side(c, q.id::text) = 'mentor'));
  end if;
  if k = 'attend' then return mine or public.mentor_side(c, d->>'pairing') = 'mentor' or (r = 'manager' and lower(coalesce(cby, '')) = me); end if;
  if k in ('registration','standard','mtrain') then return mine; end if;
  if k = 'circle' then return lower(coalesce(d->>'people', '')) ~ ('(^|[^a-z0-9._%+@-])' || regexp_replace(me, '([.+?*()\[\]{}|^$\\])', '\\\1', 'g') || '($|[^a-z0-9._%+@-])') or public.dash_mail(d, 'lead_email') = me; end if;
  if k = 'cmeet' then return exists (select 1 from public.dash_items q where q.company = c and q.product = 'mentor' and q.kind = 'circle' and q.id::text = d->>'circle' and public.dash_row_ok(c, 'mentor', 'circle', q.id, q.data, q.created_by, 'read')); end if;
  return true;
end $$;

drop policy if exists dash_items_read on public.dash_items;
create policy dash_items_read on public.dash_items for select to authenticated
  using (public.core_can(company, product, kind, 'read') and (public.core_role(company) <> 'guest' or coalesce(data->'share', '[]'::jsonb) ? public.core_me())
         and (product not in ('learn','mentor') or public.dash_row_ok(company, product, kind, id, data, created_by, 'read')));
drop policy if exists dash_items_add on public.dash_items;
create policy dash_items_add on public.dash_items for insert to authenticated
  with check (public.core_can(company, product, kind, 'write') and version = 1 and (product not in ('learn','mentor') or public.dash_row_ok(company, product, kind, id, data, created_by, 'write')));
drop policy if exists dash_items_change on public.dash_items;
create policy dash_items_change on public.dash_items for update to authenticated
  using (public.core_can(company, product, kind, 'write') and (public.core_role(company) <> 'guest' or coalesce(data->'share', '[]'::jsonb) ? public.core_me())
         and (product not in ('learn','mentor') or public.dash_row_ok(company, product, kind, id, data, created_by, 'write')))
  with check (public.core_can(company, product, kind, 'write') and (product not in ('learn','mentor') or public.dash_row_ok(company, product, kind, id, data, created_by, 'write')));
drop policy if exists dash_items_remove on public.dash_items;
create policy dash_items_remove on public.dash_items for delete to authenticated
  using (public.core_can(company, product, kind, 'remove') and (product not in ('learn','mentor') or public.dash_row_ok(company, product, kind, id, data, created_by, 'write')));

-- A file is never wider than its record: for these two products the record itself is checked, not only its kind.
create or replace function public.dash_file_can(path text, what text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare c uuid; p text := split_part(path, '/', 2); k text := split_part(path, '/', 3); r text := split_part(path, '/', 4); x record;
begin
  begin c := split_part(path, '/', 1)::uuid; exception when others then return false; end;
  if p = '' or k = '' or r = '' or split_part(path, '/', 5) = '' then return false; end if;
  if not public.core_can(c, p, k, what) then return false; end if;
  if p not in ('learn','mentor') then return true; end if;
  select id, data, created_by into x from public.dash_items where company = c and product = p and kind = k and id::text = r;
  if not found then return false; end if;
  return public.dash_row_ok(c, p, k, x.id, x.data, x.created_by, case when what = 'read' then 'read' else 'write' end);
end $$;

-- In a company that runs Dash Mentorship, a mentor or member does not read the list of everyone's emails.
create or replace function public.dash_is_mentor_house(c uuid) returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.dash_entitlements where company = c and product = 'mentor') $$;
drop policy if exists dash_members_read on public.dash_members;
create policy dash_members_read on public.dash_members for select
  using (public.core_role(company) is not null and (email = public.core_me() or public.core_role(company) in ('owner','admin','support') or not public.dash_is_mentor_house(company)));

-- ---------------------------------------------------------------- 3 · learning: questions without answers, grading, ratings
create or replace function public.learn_quiz(c uuid, crs uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.core_can(c, 'learn', 'course', 'read') then raise exception 'You do not have a seat in this company'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'q', data->>'q', 'a', data->>'a', 'b', data->>'b', 'c', data->>'c') order by created_at, id), '[]'::jsonb)
          from public.dash_items where company = c and product = 'learn' and kind = 'quiz' and data->>'course' = crs::text);
end $$;

create or replace function public.learn_grade(c uuid, crs uuid, answers jsonb) returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare me text := public.core_me(); nm text; co jsonb; passmark numeric; tries int; used int; nq int := 0; ok int := 0; pct numeric; res jsonb := '[]'::jsonb; q record; good boolean; lid text;
  nl int; nd int; today date := (now() at time zone 'America/New_York')::date; rq record; passed boolean; st jsonb;
begin
  if not public.core_can(c, 'learn', 'progress', 'write') then raise exception 'You do not have a seat in this company, or its plan has ended'; end if;
  select data into co from public.dash_items where company = c and product = 'learn' and kind = 'course' and id = crs;
  if co is null then raise exception 'That course is not here any more'; end if;
  perform pg_advisory_xact_lock(hashtext(c::text || crs::text || me));
  select coalesce(nullif(btrim(name), ''), email) into nm from public.dash_members where company = c and email = me and active;
  select count(*) into nl from public.dash_items where company = c and product = 'learn' and kind = 'lesson' and data->>'course' = crs::text;
  select count(distinct l.id) into nd from public.dash_items l join public.dash_items p on p.company = c and p.product = 'learn' and p.kind = 'progress' and p.data->>'lesson' = l.id::text and public.dash_mail(p.data) = me
    where l.company = c and l.product = 'learn' and l.kind = 'lesson' and l.data->>'course' = crs::text;
  if nd < nl then raise exception 'Finish every lesson first: % of % done', nd, nl; end if;
  select count(*) into nq from public.dash_items where company = c and product = 'learn' and kind = 'quiz' and data->>'course' = crs::text;
  if nl = 0 and nq = 0 then raise exception 'This course has no lessons and no questions yet, so there is nothing to finish'; end if;
  select data into st from public.dash_items where company = c and product = 'learn' and kind = 'setting' and data->>'key' = 'learn' limit 1;
  passmark := coalesce(nullif(regexp_replace(coalesce(co->>'pass', ''), '[^0-9.]', '', 'g'), '')::numeric, nullif(regexp_replace(coalesce(st->>'pass', ''), '[^0-9.]', '', 'g'), '')::numeric, 80);
  tries := nullif(regexp_replace(coalesce(co->>'tries', ''), '[^0-9]', '', 'g'), '')::int;
  if nq > 0 then
    select count(*) into used from public.dash_items where company = c and product = 'learn' and kind = 'attempt' and data->>'course' = crs::text and public.dash_mail(data) = me and data->>'date' = today::text;
    if tries is not null and used >= tries then raise exception 'That was your last try for today. Read the lessons again and come back tomorrow'; end if;
    for q in select id, data from public.dash_items where company = c and product = 'learn' and kind = 'quiz' and data->>'course' = crs::text order by created_at, id loop
      good := upper(coalesce(answers->>(q.id::text), '')) = upper(coalesce(q.data->>'right', '?'));
      if good then ok := ok + 1; end if;
      res := res || jsonb_build_object('id', q.id, 'ok', good, 'why', case when good then q.data->>'why' end);
    end loop;
    pct := round(100.0 * ok / nq); passed := pct >= passmark;
    insert into public.dash_items(company, product, kind, data) values (c, 'learn', 'attempt', jsonb_build_object('person', nm, 'email', me, 'course', crs, 'date', today, 'score', pct, 'right', ok, 'of', nq, 'passed', passed));
  else pct := null; passed := true; end if;
  if passed then
    if not exists (select 1 from public.dash_items where company = c and product = 'learn' and kind = 'completion' and data->>'course' = crs::text and public.dash_mail(data) = me and data->>'date' = today::text) then
      insert into public.dash_items(company, product, kind, data) values (c, 'learn', 'completion', jsonb_strip_nulls(jsonb_build_object('person', nm, 'email', me, 'course', crs, 'date', today, 'score', pct, 'basis', case when nq > 0 then 'Lessons finished and quiz passed' else 'Lessons finished' end)));
    -- A required course counts when taken in the 90 days before it is due, or late; a retake the same day never uses up the next one.
    for rq in select id, data, version from public.dash_items where company = c and product = 'learn' and kind = 'required' and data->>'course' = crs::text and public.dash_mail(data) = me and coalesce(data->>'done', '') = '' and (coalesce(data->>'due', '') !~ '^\d{4}-\d{2}-\d{2}$' or (data->>'due')::date <= today + 90) loop
      update public.dash_items set data = rq.data || jsonb_build_object('done', today), version = rq.version + 1 where company = c and id = rq.id;
      if rq.data->>'repeat' in ('Every year', 'Every two years') then
        insert into public.dash_items(company, product, kind, data) values (c, 'learn', 'required', (rq.data - 'done') || jsonb_build_object('due', (today + case when rq.data->>'repeat' = 'Every year' then interval '1 year' else interval '2 years' end)::date));
      end if;
    end loop;
    end if;
  end if;
  return jsonb_build_object('passed', passed, 'score', pct, 'mark', passmark, 'right', ok, 'of', nq, 'results', res);
end $$;

-- Ratings are shown as an average only, and only once three people have answered.
create or replace function public.learn_ratings(c uuid) returns table(course text, answers int, useful numeric, would_use int)
language plpgsql stable security definer set search_path = public as $$
begin
  if public.core_role(c) not in ('owner','admin','manager') then raise exception 'Owners, admins and managers only'; end if;
  return query select data->>'course', count(distinct public.dash_mail(data))::int,
    case when count(distinct public.dash_mail(data)) >= 3 then round(avg(nullif(regexp_replace(data->>'useful', '[^0-9]', '', 'g'), '')::numeric), 1) end,
    case when count(distinct public.dash_mail(data)) >= 3 then (count(*) filter (where data->>'use' = 'Yes'))::int end
    from public.dash_items where company = c and product = 'learn' and kind = 'rating' group by 1;
end $$;

-- ---------------------------------------------------------------- 4 · mentorship: the seven steps, read from the records
create or replace function public.mentor_steps(c uuid, pid uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare p jsonb; em text; s1 date; n int; kept int; oh int; agr boolean; rec boolean; base boolean; closed boolean; sgn boolean; lastd date;
begin
  select data into p from public.dash_items where company = c and product = 'mentor' and kind = 'pairing' and id = pid; if p is null then return null; end if;
  if not (public.core_role(c) in ('owner','admin','support') or public.mentor_side(c, pid::text) is not null) then return null; end if;
  select public.dash_mail(data) into em from public.dash_items where company = c and product = 'mentor' and kind = 'mmember' and id::text = p->>'member';
  select bool_or(data->>'type' = 'Member agreement'), bool_or(data->>'type' = 'Session recording') into agr, rec from public.dash_items
    where company = c and product = 'mentor' and kind = 'consent' and coalesce(em, '') <> '' and public.dash_mail(data) = em and coalesce(data->>'withdrawn', '') = '';
  select min((data->>'date')::date), count(*) filter (where coalesce(btrim(data->>'artifact'), '') <> '' or coalesce(btrim(data->>'recording'), '') <> ''), count(*) filter (where data->>'kept' = 'Yes'), max((data->>'date')::date)
    into s1, n, kept, lastd from public.dash_items where company = c and product = 'mentor' and kind = 'session' and data->>'pairing' = pid::text and data->>'date' ~ '^\d{4}-\d{2}-\d{2}$';
  select bool_or(coalesce(btrim(data->>'base'), '') <> '' and coalesce(btrim(data->>'source'), '') <> '' and data->>'basedate' ~ '^\d{4}-\d{2}-\d{2}$' and (s1 is null or (data->>'basedate')::date <= s1)),
         bool_or(coalesce(btrim(data->>'closeread'), '') <> '' and coalesce(btrim(data->>'closesource'), '') <> '' and data->>'closedate' ~ '^\d{4}-\d{2}-\d{2}$')
    into base, closed from public.dash_items where company = c and product = 'mentor' and kind = 'mgoal' and data->>'pairing' = pid::text;
  select count(distinct coalesce(nullif(data->>'office', ''), id::text)) into oh from public.dash_items where company = c and product = 'mentor' and kind = 'attend' and coalesce(em, '') <> '' and public.dash_mail(data) = em;
  select exists (select 1 from public.dash_items where company = c and product = 'mentor' and kind = 'msign' and data->>'pairing' = pid::text) into sgn;
  return jsonb_build_object('enrolled', coalesce(agr, false) and coalesce(rec, false), 'baseline', coalesce(base, false), 'sessions', coalesce(n, 0), 'kept', coalesce(kept, 0), 'sessions_ok', coalesce(n, 0) >= 4 and coalesce(kept, 0) >= 3,
    'office', coalesce(oh, 0), 'office_ok', coalesce(oh, 0) >= 2, 'closed', coalesce(closed, false), 'signed', coalesce(sgn, false), 'last', lastd,
    'ready', coalesce(agr, false) and coalesce(rec, false) and coalesce(base, false) and coalesce(n, 0) >= 4 and coalesce(kept, 0) >= 3 and coalesce(oh, 0) >= 2 and coalesce(closed, false) and coalesce(sgn, false));
end $$;
create or replace function public.mentor_progress(c uuid) returns table(pairing uuid, steps jsonb)
language sql stable security definer set search_path = public as $$
  select i.id, public.mentor_steps(c, i.id) from public.dash_items i where i.company = c and i.product = 'mentor' and i.kind = 'pairing'
    and (public.core_role(c) in ('owner','admin','support') or public.mentor_side(c, i.id::text) is not null) $$;

-- ---------------------------------------------------------------- 5 · what the database refuses
create or replace function public.dash_lm_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare d jsonb := new.data; o jsonb := case when tg_op = 'UPDATE' then old.data else '{}'::jsonb end; r text; me text := public.core_me(); em text; n int; m jsonb; st jsonb; miss text; y text;
begin
  if new.product not in ('learn','mentor') then return new; end if;
  r := public.core_role(new.company); y := to_char(now() at time zone 'America/New_York', 'YYYY');
  if new.product = 'learn' then
    if new.kind = 'certificate' then
      if tg_op = 'UPDATE' then new.data := d || jsonb_strip_nulls(jsonb_build_object('no', o->'no', 'email', o->'email', 'course', o->'course', 'path', o->'path', 'lclass', o->'lclass', 'exec', o->'exec', 'issued', o->'issued')); return new; end if;
      em := public.dash_mail(d); if em = '' then raise exception 'A certificate needs the person''s email'; end if;
      if coalesce(d->>'course', '') <> '' then
        if not exists (select 1 from public.dash_items where company = new.company and product = 'learn' and kind = 'completion' and data->>'course' = d->>'course' and public.dash_mail(data) = em) then raise exception 'No certificate without the work behind it: this person has not completed the course'; end if;
      elsif coalesce(d->>'path', '') <> '' then
        select data into m from public.dash_items where company = new.company and product = 'learn' and kind = 'path' and id::text = d->>'path';
        if m is null or jsonb_typeof(m->'ids') is distinct from 'array' or jsonb_array_length(m->'ids') = 0 then raise exception 'Pick the courses on this learning path first'; end if;
        select count(*) into n from jsonb_array_elements_text(m->'ids') x where not exists (select 1 from public.dash_items where company = new.company and product = 'learn' and kind = 'completion' and data->>'course' = x and public.dash_mail(data) = em);
        if n > 0 then raise exception 'No certificate without the work behind it: % course(s) on the path are not complete', n; end if;
      elsif coalesce(d->>'lclass', '') <> '' then
        if not exists (select 1 from public.dash_items where company = new.company and product = 'learn' and kind = 'roster' and data->>'lclass' = d->>'lclass' and public.dash_mail(data) = em and data->>'status' = 'Attended') then raise exception 'No certificate without the work behind it: this person is not marked as attended'; end if;
      elsif coalesce(d->>'exec', '') <> '' then
        select data into m from public.dash_items where company = new.company and product = 'learn' and kind = 'exec' and id::text = d->>'exec';
        select floor(coalesce(sum(nullif(regexp_replace(data->>'credits', '[^0-9.]', '', 'g'), '')::numeric), 0))::int into n from public.dash_items where company = new.company and product = 'learn' and kind = 'credit' and public.dash_mail(data) = public.dash_mail(m) and public.dash_mail(m) <> '';
        if m is null or coalesce(m->>'gates', '') = '' or coalesce(m->>'q1', '') = '' or coalesce(m->>'q2', '') = '' or coalesce(m->>'q3', '') = '' or coalesce(m->>'q4', '') = '' then raise exception 'Not ready for a certificate. The five gates and all four quarters need their evidence'; end if;
        if n < 12 then raise exception 'Not ready for a certificate. % of 12 development credits are on file', n; end if;
        if r is distinct from 'owner' then raise exception 'Only the owner issues the Executive Leader certificate'; end if;
        d := d || jsonb_build_object('email', public.dash_mail(m), 'person', m->>'person');
      else raise exception 'Name the course, learning path or live session this certificate is for'; end if;
      perform pg_advisory_xact_lock(hashtext(new.company::text || 'learn-cert'));
      select coalesce(max(substring(data->>'no' from 'LD-' || y || '-(\d+)$')::int), 0) + 1 into n from public.dash_items where company = new.company and product = 'learn' and kind = 'certificate';
      new.data := d || jsonb_build_object('no', 'LD-' || y || '-' || lpad(n::text, 4, '0'));
    elsif new.kind = 'trequest' and r = 'member' then
      new.data := (d - 'answer') || jsonb_strip_nulls(jsonb_build_object('status', coalesce(o->>'status', 'Asked'), 'answer', o->'answer'));   -- a learner asks; a manager answers
    elsif new.kind = 'completion' and tg_op = 'INSERT' and coalesce(d->>'basis', '') = '' and coalesce(d->>'linked_from', '') = '' then
      new.data := d || jsonb_build_object('basis', 'Recorded by ' || coalesce(nullif(me, ''), 'the system'));
    end if;
    return new;
  end if;
  -- Dash Mentorship
  if new.kind = 'pairing' then
    if d->>'status' is distinct from o->>'status' or (d->>'mentor' is distinct from o->>'mentor' and d->>'status' in ('Approved by the Chair', 'Active')) then
      if d->>'status' = 'Approved by the Chair' and r is distinct from 'owner' then raise exception 'Only the Chair approves a match'; end if;
      if d->>'status' = 'Active' and coalesce(o->>'status', '') not in ('Approved by the Chair', 'Ended') and r is distinct from 'owner' then raise exception 'The Chair approves a match before it goes live'; end if;
      if d->>'status' in ('Approved by the Chair', 'Active') then
        if coalesce(d->>'mentor', '') = '' or coalesce(d->>'member', '') = '' then raise exception 'A match needs a mentor and a member'; end if;
        perform pg_advisory_xact_lock(hashtext(new.company::text || coalesce(d->>'mentor', '')));
        select count(*) into n from public.dash_items where company = new.company and product = 'mentor' and kind = 'pairing' and id <> new.id and data->>'mentor' = d->>'mentor' and data->>'status' in ('Approved by the Chair', 'Active');
        if n >= 3 then raise exception 'This mentor already holds three members, the most a mentor may hold'; end if;
      end if;
      if d->>'status' = 'Active' then
        select data into m from public.dash_items where company = new.company and product = 'mentor' and kind = 'mmember' and id::text = d->>'member';
        if coalesce(m->>'adult', '') not in ('true', 'Yes') then raise exception 'Record that the member is 18 or over first'; end if;
        st := public.mentor_steps(new.company, new.id);
        if tg_op = 'INSERT' or not coalesce((st->>'enrolled')::boolean, false) then raise exception 'A match goes live once the member''s agreement and recording consent are on file'; end if;
      end if;
    end if;
    if d->>'chairsign' is distinct from o->>'chairsign' and r is distinct from 'owner' then raise exception 'Only the Chair signs off a completion'; end if;
  elsif new.kind = 'consent' then
    if coalesce(d->>'type', '') = '' or public.dash_mail(d) = '' then raise exception 'A consent names the person and what they agreed to'; end if;
    if tg_op = 'UPDATE' then
      if (d - 'withdrawn' - 'withdrawn_by') is distinct from (o - 'withdrawn' - 'withdrawn_by') then raise exception 'A consent is never edited. Withdraw it, then record a new one'; end if;
    elsif public.dash_mail(d) = me then new.data := d || jsonb_build_object('how', 'Given in the app by the person', 'date', (now() at time zone 'America/New_York')::date);
    elsif r in ('owner', 'admin') and coalesce(btrim(d->>'evidence'), '') <> '' and d->>'date' ~ '^\d{4}-\d{2}-\d{2}$' then new.data := d || jsonb_build_object('how', 'Signed document, recorded as a reference');
    else raise exception 'Consent is never ticked for someone else. They give it signed in as themselves, or you record the signed document and its date'; end if;
  elsif new.kind = 'mgoal' then
    if (d->>'closed') in ('true', 'Yes') and (coalesce(btrim(d->>'closeread'), '') = '' or coalesce(btrim(d->>'closesource'), '') = '' or coalesce(d->>'closedate', '') !~ '^\d{4}-\d{2}-\d{2}$') then raise exception 'A goal closes on its number, read again, with the date and where it was read'; end if;
  elsif new.kind = 'msign' then
    if public.mentor_side(new.company, d->>'pairing') is distinct from 'mentor' then raise exception 'Only the mentor in this match signs it off'; end if;
    new.data := d || jsonb_build_object('by', me, 'date', (now() at time zone 'America/New_York')::date);
  elsif new.kind = 'registration' and r in ('manager', 'member') then
    if coalesce(d->>'status', '') not in ('Interested', 'Cancelled') then raise exception 'The Chair''s team confirms a place'; end if;
  elsif new.kind = 'concern' and r in ('manager', 'member') and tg_op = 'UPDATE' then raise exception 'A concern is not changed once raised. Raise another if there is more to say';
  elsif new.kind = 'certificate' then
    if tg_op = 'UPDATE' then new.data := d || jsonb_strip_nulls(jsonb_build_object('no', o->'no', 'pairing', o->'pairing', 'email', o->'email', 'issued', o->'issued')); return new; end if;
    if r is distinct from 'owner' then raise exception 'Only the Chair issues certificates'; end if;
    if coalesce(d->>'pairing', '') <> '' then
      st := public.mentor_steps(new.company, (d->>'pairing')::uuid);
      select data into m from public.dash_items where company = new.company and product = 'mentor' and kind = 'pairing' and id::text = d->>'pairing';
      miss := concat_ws(', ', case when not coalesce((st->>'enrolled')::boolean, false) then 'agreement and recording consent' end, case when not coalesce((st->>'baseline')::boolean, false) then 'a baseline before session one' end,
        case when not coalesce((st->>'sessions_ok')::boolean, false) then 'four sessions with three commitments kept' end, case when not coalesce((st->>'office_ok')::boolean, false) then 'two office hours' end,
        case when not coalesce((st->>'closed')::boolean, false) then 'the number read again' end, case when not coalesce((st->>'signed')::boolean, false) then 'the mentor''s sign-off' end, case when coalesce(m->>'chairsign', '') = '' then 'your sign-off' end);
      if miss <> '' then raise exception 'Not ready for a certificate. Still to do: %', miss; end if;
      select public.dash_mail(data), data->>'name' into em, miss from public.dash_items where company = new.company and product = 'mentor' and kind = 'mmember' and id::text = m->>'member';
      if exists (select 1 from public.dash_items where company = new.company and product = 'mentor' and kind = 'certificate' and data->>'pairing' = d->>'pairing') then raise exception 'This match already has its certificate'; end if;
      new.data := d || jsonb_build_object('email', em, 'person', miss);
    else raise exception 'Name the match this certificate is for'; end if;
    perform pg_advisory_xact_lock(hashtext(new.company::text || 'mentor-cert'));
    select coalesce(max(substring(data->>'no' from 'DM-' || y || '-(\d+)$')::int), 0) + 1 into n from public.dash_items where company = new.company and product = 'mentor' and kind = 'certificate';
    new.data := new.data || jsonb_build_object('no', 'DM-' || y || '-' || lpad(n::text, 4, '0'), 'issued', coalesce(nullif(d->>'issued', ''), ((now() at time zone 'America/New_York')::date)::text), 'mentorOk', true, 'chairOk', true);
  end if;
  return new;
end $$;
drop trigger if exists dash_lm_guard on public.dash_items;
create trigger dash_lm_guard before insert or update on public.dash_items for each row when (new.product in ('learn','mentor')) execute function public.dash_lm_guard();

-- ---------------------------------------------------------------- 6 · the deletion the Chair carries out
create or replace function public.mentor_erase(c uuid, pid uuid, why text, evidence text) returns jsonb
language plpgsql volatile security definer set search_path = public as $$
declare p jsonb; lastd date; started date; n int; k int := 0; today date := (now() at time zone 'America/New_York')::date; due date;
begin
  if public.core_role(c) is distinct from 'owner' then raise exception 'Only the Chair deletes a mentorship record'; end if;
  if coalesce(btrim(evidence), '') = '' then raise exception 'Say how the deletion was checked'; end if;
  if why not in ('24 months after the last session', 'The member asked') then raise exception 'Give the reason'; end if;
  select data, created_at::date into p, started from public.dash_items where company = c and product = 'mentor' and kind = 'pairing' and id = pid;
  if p is null then raise exception 'That match is not here'; end if;
  if p->>'status' not in ('Completed', 'Ended') then raise exception 'End the match before its record is deleted'; end if;
  select max((data->>'date')::date) into lastd from public.dash_items where company = c and product = 'mentor' and kind = 'session' and data->>'pairing' = pid::text and data->>'date' ~ '^\d{4}-\d{2}-\d{2}$';
  due := (coalesce(lastd, started) + interval '24 months')::date;
  if why like '24%' and today < due then raise exception 'This record is kept until %', due; end if;
  if exists (select 1 from storage.objects o where o.bucket_id = 'dash-files' and o.name like c::text || '/mentor/%' and split_part(o.name, '/', 4) in
      (select id::text from public.dash_items where company = c and product = 'mentor' and (id = pid or data->>'pairing' = pid::text))) then raise exception 'Remove the files on this match and its sessions first'; end if;
  delete from public.dash_items where company = c and product = 'mentor' and kind = 'mfeedback' and data->>'session' in (select id::text from public.dash_items where company = c and product = 'mentor' and kind = 'session' and data->>'pairing' = pid::text);
  get diagnostics n = row_count; k := k + n;
  delete from public.dash_items where company = c and product = 'mentor' and kind in ('session','mgoal','mfeedback','msign') and data->>'pairing' = pid::text; get diagnostics n = row_count; k := k + n;
  delete from public.dash_items where company = c and product = 'mentor' and kind = 'pairing' and id = pid; k := k + 1;
  insert into public.dash_items(company, product, kind, data) values (c, 'mentor', 'erasure', jsonb_build_object('date', today, 'what', 'One match and everything under it', 'records', k, 'why', why, 'evidence', btrim(evidence), 'by', 'The Chair'));
  return jsonb_build_object('records', k);
end $$;

revoke all on function public.mentor_side(uuid, text), public.dash_row_ok(uuid, text, text, uuid, jsonb, text, text), public.dash_is_mentor_house(uuid), public.learn_quiz(uuid, uuid), public.learn_grade(uuid, uuid, jsonb), public.learn_ratings(uuid),
  public.mentor_steps(uuid, uuid), public.mentor_progress(uuid), public.mentor_erase(uuid, uuid, text, text), public.dash_lm_guard() from public, anon;
grant execute on function public.mentor_side(uuid, text), public.dash_row_ok(uuid, text, text, uuid, jsonb, text, text), public.dash_is_mentor_house(uuid), public.learn_quiz(uuid, uuid), public.learn_grade(uuid, uuid, jsonb), public.learn_ratings(uuid),
  public.mentor_steps(uuid, uuid), public.mentor_progress(uuid), public.mentor_erase(uuid, uuid, text, text) to authenticated;

-- ---------------------------------------------------------------- 7 · who holds what
insert into public.dash_entitlements(company, product, tier, status, trial_ends)
select '6b32e3a3-7f0c-43ab-a2eb-1495bbd21815', 'learn', 'pro', 'active', null where exists (select 1 from public.dash_companies where id = '6b32e3a3-7f0c-43ab-a2eb-1495bbd21815')
on conflict (company, product) do update set tier = 'pro', status = 'active', trial_ends = null, updated_at = now();
insert into public.dash_audit(company, who, what)
select '6b32e3a3-7f0c-43ab-a2eb-1495bbd21815', 'tedick@dashriteadvisory.com', 'DashRite set learn (Dash Learning and Development) to pro active (040, Chair order 1 Jan 2027)'
where exists (select 1 from public.dash_companies where id = '6b32e3a3-7f0c-43ab-a2eb-1495bbd21815')
  and not exists (select 1 from public.dash_audit where company = '6b32e3a3-7f0c-43ab-a2eb-1495bbd21815' and what like 'DashRite set learn (Dash Learning%');
-- Dash Mentorship: its own company, the Chair its owner. Made once; a program company that already holds the app is used as it is.
do $$ declare c uuid;
begin
  if not exists (select 1 from public.dash_companies where id = '6b32e3a3-7f0c-43ab-a2eb-1495bbd21815') then return; end if;
  if exists (select 1 from public.dash_companies x join public.dash_entitlements e on e.company = x.id and e.product = 'mentor' where x.name = 'Dash Mentorship') then return; end if;
  insert into public.dash_companies(name) values ('Dash Mentorship') returning id into c;
  insert into public.dash_members(company, email, name, role) values (c, 'tedick@dashriteadvisory.com', 'Timothy A. Edick', 'owner');
  insert into public.dash_entitlements(company, product, tier, status) values (c, 'mentor', 'pro', 'active');
  insert into public.dash_audit(company, who, what) values (c, 'tedick@dashriteadvisory.com', 'Dash Mentorship opened as its own company (040, Chair order 1 Jan 2027)');
end $$;

-- What the Chair should see: one line for each app, with its company and how many kinds of record it holds.
select e.product, x.name as company, e.tier, e.status, (select count(*) from public.dash_kind_rules k where k.product = e.product) as kinds
  from public.dash_entitlements e join public.dash_companies x on x.id = e.company where e.product in ('learn','mentor') order by 1, 2;
