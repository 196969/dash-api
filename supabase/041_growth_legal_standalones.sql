-- 041 · Item 665 · Dash Growth and Dash Legal stand alone; private notes for a leader (the Chair's order, 1 Jan 2027).
-- The apps are app-growth.html and app-legal.html. Records stay Dash Core items of products 'growth' and 'legal'; no record, kind or field on
-- file changes. What this adds:
--   1  settings for both apps, and one new kind, lnote, a leader's note about one person, in growth, legal, learn and mentor
--   2  who reads a note: the leader who wrote it and the company's owner (for DashRite, the Chair). The person it is about reads it only once it
--      is shared with them. No other admin, manager, member, guest or support session reads it, and it leaves no words in the audit trail
--   3  the same note in Dash Ascend, on its own table, by the same rule
--   4  a note is kept as written after its first day: then only sharing and the follow-up can change, and only the owner removes one
--   5  what Dash Growth refuses: a touch to someone who asked not to be contacted, and a buyer changing anything but their own open question
--   6  what Dash Legal refuses: a signature by anyone but the signer, a change to a signed line or a made decision, a requirement marked Met
--      with no official source, and a question for counsel closed without what counsel said
--   7  an outside guest no longer sees another guest's name or email
--   8  DashRite Advisory LLC holds Dash Legal (it already holds Dash Growth)
-- Run after 040. Re-runnable. Run once in the Supabase SQL editor; nothing else is needed.
set client_min_messages = warning;

-- ---------------------------------------------------------------- 1 · kinds
insert into public.dash_kind_rules(product, kind, read_roles, write_roles, remove_roles) values
  ('growth','setting', '{owner,admin,manager,member,guest}', '{owner,admin}', '{owner,admin}'),
  ('legal','setting',  '{owner,admin,manager,member,guest}', '{owner,admin}', '{owner,admin}'),
  ('growth','lnote',   '{owner,admin,manager,member}', '{owner,admin,manager}', '{owner}'),
  ('legal','lnote',    '{owner,admin,manager,member}', '{owner,admin,manager}', '{owner}'),
  ('learn','lnote',    '{owner,admin,manager,member}', '{owner,admin,manager}', '{owner}'),
  ('mentor','lnote',   '{owner,admin,manager,member}', '{owner,admin,manager}', '{owner}'),
  ('legal','approval', '{owner,admin,manager,member}', '{owner,admin,manager,member}', '{owner,admin}'),
  ('growth','dnc',     '{owner,admin,manager,member}', '{owner,admin,manager,member}', '{owner}')
on conflict (product, kind) do update set read_roles = excluded.read_roles, write_roles = excluded.write_roles, remove_roles = excluded.remove_roles;

-- ---------------------------------------------------------------- 2 · the row rule: 040's, with the leader's note first
create or replace function public.dash_row_ok(c uuid, p text, k text, i uuid, d jsonb, cby text, what text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare r text := public.core_role(c); me text := public.core_me(); mine boolean; side text;
begin
  if k = 'lnote' then   -- 041: the author and the owner; the person it is about once it is shared; nobody else, support included
    if r is null or me = '' then return false; end if;
    if what = 'write' then return r in ('owner','admin','manager') and lower(coalesce(cby, me)) = me; end if;
    if what = 'remove' then return r = 'owner'; end if;
    return r = 'owner' or (lower(coalesce(cby, '')) = me and r in ('admin','manager')) or (public.dash_mail(d) = me and d->>'shared' = 'true');
  end if;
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
         and ((product not in ('learn','mentor') and kind <> 'lnote') or public.dash_row_ok(company, product, kind, id, data, created_by, 'read')));
drop policy if exists dash_items_add on public.dash_items;
create policy dash_items_add on public.dash_items for insert to authenticated
  with check (public.core_can(company, product, kind, 'write') and version = 1 and ((product not in ('learn','mentor') and kind <> 'lnote') or public.dash_row_ok(company, product, kind, id, data, created_by, 'write')));
drop policy if exists dash_items_change on public.dash_items;
create policy dash_items_change on public.dash_items for update to authenticated
  using (public.core_can(company, product, kind, 'write') and (public.core_role(company) <> 'guest' or coalesce(data->'share', '[]'::jsonb) ? public.core_me())
         and ((product not in ('learn','mentor') and kind <> 'lnote') or public.dash_row_ok(company, product, kind, id, data, created_by, 'write')))
  with check (public.core_can(company, product, kind, 'write') and ((product not in ('learn','mentor') and kind <> 'lnote') or public.dash_row_ok(company, product, kind, id, data, created_by, 'write')));
drop policy if exists dash_items_remove on public.dash_items;
create policy dash_items_remove on public.dash_items for delete to authenticated
  using (public.core_can(company, product, kind, 'remove') and ((product not in ('learn','mentor') and kind <> 'lnote') or public.dash_row_ok(company, product, kind, id, data, created_by, case when kind = 'lnote' then 'remove' else 'write' end)));

-- A file on a note is read by the people who read the note.
create or replace function public.dash_file_can(path text, what text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare c uuid; p text := split_part(path, '/', 2); k text := split_part(path, '/', 3); r text := split_part(path, '/', 4); x record;
begin
  begin c := split_part(path, '/', 1)::uuid; exception when others then return false; end;
  if p = '' or k = '' or r = '' or split_part(path, '/', 5) = '' then return false; end if;
  if not public.core_can(c, p, k, what) then return false; end if;
  if p not in ('learn','mentor') and k <> 'lnote' then return true; end if;
  select id, data, created_by into x from public.dash_items where company = c and product = p and kind = k and id::text = r;
  if not found then return false; end if;
  return public.dash_row_ok(c, p, k, x.id, x.data, x.created_by, case when what = 'read' then 'read' else 'write' end);
end $$;

-- ---------------------------------------------------------------- 3 · the same note in Dash Ascend
-- The top of an Ascend company: the owner of its Dash Core company. A company that is not on Dash Core yet has no owner line, so its admin.
create or replace function public.ascend_top(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select case when c.core_company is not null then coalesce(public.core_role(c.core_company) = 'owner', false) else coalesce(public.ascend_is_admin(p_company), false) end
  from public.ascend_companies c where c.id = p_company $$;
alter table public.ascend_items drop constraint if exists ascend_items_kind_check;
alter table public.ascend_items add constraint ascend_items_kind_check check (kind in
  ('checkin','update','goal','review','praise','plan','feedback','oneonone','timeoff','ack','offboard','hrdate','safety','learned','opening','benefit','paperwork',
   'onboard','mgr90','annual','pip','skillwill','promo','stay','exitint','score','lnote'));
-- The rules on file are kept word for word and set aside for a note, which has its own four below.
do $$ declare p record; t text;
begin
  for p in select polname, pg_get_expr(polqual, polrelid) q, pg_get_expr(polwithcheck, polrelid) w from pg_policy where polrelid = 'public.ascend_items'::regclass and polname not like 'notes:%' loop
    if coalesce(p.q, '') like '%''lnote''%' or coalesce(p.w, '') like '%''lnote''%' then continue; end if;
    t := format('alter policy %I on public.ascend_items', p.polname);
    if p.q is not null then t := t || format(' using (kind <> ''lnote'' and (%s))', p.q); end if;
    if p.w is not null then t := t || format(' with check (kind <> ''lnote'' and (%s))', p.w); end if;
    execute t;
  end loop;
end $$;
drop policy if exists "notes: the author, the owner, and the person once shared" on public.ascend_items;
create policy "notes: the author, the owner, and the person once shared" on public.ascend_items for select to authenticated
  using (kind = 'lnote' and (author_id = public.ascend_me(company_id) or public.ascend_top(company_id) or (person_id = public.ascend_me(company_id) and data->>'shared' = 'true')));
drop policy if exists "notes: a leader writes about their own people" on public.ascend_items;
create policy "notes: a leader writes about their own people" on public.ascend_items for insert to authenticated
  with check (kind = 'lnote' and author_id = public.ascend_me(company_id) and person_id is not null and person_id <> public.ascend_me(company_id)
              and (public.ascend_manages(company_id, person_id) or public.ascend_is_admin(company_id)));
drop policy if exists "notes: the author shares or follows up" on public.ascend_items;
create policy "notes: the author shares or follows up" on public.ascend_items for update to authenticated
  using (kind = 'lnote' and author_id = public.ascend_me(company_id)) with check (kind = 'lnote' and author_id = public.ascend_me(company_id));
drop policy if exists "notes: the owner removes" on public.ascend_items;
create policy "notes: the owner removes" on public.ascend_items for delete to authenticated using (kind = 'lnote' and public.ascend_top(company_id));

-- ---------------------------------------------------------------- 4 · a note is kept as written
create or replace function public.dash_note_guard() returns trigger language plpgsql set search_path = public as $$
begin
  if coalesce(btrim(new.data->>'text'), '') = '' then raise exception 'A note needs its words'; end if;
  if tg_table_name = 'dash_items' and public.dash_mail(new.data) = '' then raise exception 'A note names the person it is about, by the email they sign in with'; end if;
  if tg_table_name = 'dash_items' and public.dash_mail(new.data) = public.core_me() then raise exception 'A leader''s note is about someone else'; end if;
  if tg_op = 'UPDATE' and old.created_at < now() - interval '24 hours'
     and (new.data - 'shared' - 'follow' - 'followed') is distinct from (old.data - 'shared' - 'follow' - 'followed') then
    raise exception 'A note is kept as written after its first day. Add another note instead'; end if;
  return new;
end $$;
drop trigger if exists dash_note_guard on public.dash_items;
create trigger dash_note_guard before insert or update on public.dash_items for each row when (new.kind = 'lnote') execute function public.dash_note_guard();
drop trigger if exists ascend_note_guard on public.ascend_items;
create trigger ascend_note_guard before insert or update on public.ascend_items for each row when (new.kind = 'lnote') execute function public.dash_note_guard();

-- A deletion in Dash Mentorship takes the leader's notes on that match with it.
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
  delete from public.dash_items where company = c and product = 'mentor' and kind in ('session','mgoal','mfeedback','msign','lnote') and data->>'pairing' = pid::text; get diagnostics n = row_count; k := k + n;
  delete from public.dash_items where company = c and product = 'mentor' and kind = 'pairing' and id = pid; k := k + 1;
  insert into public.dash_items(company, product, kind, data) values (c, 'mentor', 'erasure', jsonb_build_object('date', today, 'what', 'One match and everything under it', 'records', k, 'why', why, 'evidence', btrim(evidence), 'by', 'The Chair'));
  return jsonb_build_object('records', k);
end $$;

-- ---------------------------------------------------------------- 5 and 6 · what the two apps refuse
-- Has this prospect asked not to be contacted: on the list, answered No, or asked to stop at any touch.
create or replace function public.growth_stopped(c uuid, pid text) returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.dash_items p where p.company = c and p.product = 'growth' and p.kind = 'prospect' and p.id::text = pid and (p.data->>'consent' = 'No'
      or (public.dash_mail(p.data) <> '' and exists (select 1 from public.dash_items n where n.company = c and n.product = 'growth' and n.kind = 'dnc' and public.dash_mail(n.data) = public.dash_mail(p.data)))))
    or exists (select 1 from public.dash_items t where t.company = c and t.product = 'growth' and t.kind = 'touch' and t.data->>'prospect' = pid and t.data->>'outcome' = 'Asked to stop') $$;

create or replace function public.dash_gl_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare d jsonb := new.data; o jsonb := case when tg_op = 'UPDATE' then old.data else '{}'::jsonb end; r text := public.core_role(new.company); me text := public.core_me(); day text := ((now() at time zone 'America/New_York')::date)::text;
begin
  if coalesce(current_setting('dash.link', true), '') = 'on' then return new; end if;   -- a handoff between two Dash apps
  if new.product = 'growth' then
    if new.kind = 'touch' and tg_op = 'INSERT' and coalesce(d->>'prospect', '') <> '' and public.growth_stopped(new.company, d->>'prospect') then
      raise exception 'This person asked not to be contacted. No further touch is logged';
    elsif new.kind = 'prospect' and tg_op = 'UPDATE' and o->>'consent' = 'No' and d->>'consent' is distinct from 'No' and r is distinct from 'owner' then
      raise exception 'Only the owner changes a No';
    elsif new.kind = 'question' and r = 'guest' then
      if tg_op = 'INSERT' then
        if not exists (select 1 from public.dash_items x where x.company = new.company and x.product = 'growth' and x.kind in ('dataroom','question') and x.data->>'transaction' = d->>'transaction' and coalesce(x.data->'share', '[]'::jsonb) ? me) then
          raise exception 'You ask about a transaction that has been shared with you'; end if;
        new.data := (d - 'answer') || jsonb_build_object('status', 'Open', 'asker', me, 'share', jsonb_build_array(me));
      elsif coalesce(o->>'status', 'Open') <> 'Open' then raise exception 'An answered question is not changed. Ask another';
      else new.data := o || jsonb_build_object('q', d->>'q'); end if;
    end if;
    return new;
  end if;
  -- Dash Legal
  if new.kind = 'signature' then
    if tg_op = 'UPDATE' and o->>'status' in ('Signed', 'Signed elsewhere', 'Declined') then raise exception 'A finished signature is not changed. Ask for a new one'; end if;
    if tg_op = 'UPDATE' and public.dash_mail(o) = me and r in ('guest', 'member') then   -- a signer changes their answer and nothing else
      d := o || jsonb_strip_nulls(jsonb_build_object('status', d->'status', 'typed', d->'typed', 'consent', d->'consent'));
    elsif r = 'guest' then raise exception 'Only the person named signs'; end if;
    if d->>'status' in ('Signed', 'Declined') then
      if tg_op = 'INSERT' then raise exception 'A signature starts as a request'; end if;
      if public.dash_mail(o) is distinct from me then raise exception 'Only the person named signs, signed in as themselves'; end if;
      if d->>'status' = 'Signed' and (length(coalesce(btrim(d->>'typed'), '')) < 3 or coalesce(d->>'consent', '') not in ('true', 'Yes')) then raise exception 'Type your full name and agree to sign electronically'; end if;
      d := d || jsonb_build_object('signedAt', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'), 'signedBy', me);
    elsif d->>'status' = 'Signed elsewhere' then
      if coalesce(btrim(d->>'evidence'), '') = '' then raise exception 'Say where the signed copy is'; end if;
      d := d || jsonb_build_object('recordedBy', me, 'recordedOn', day);
    else d := d - 'typed' - 'signedAt' - 'signedBy'; end if;
    new.data := d;
  elsif new.kind = 'approval' then
    if tg_op = 'UPDATE' and o->>'decision' in ('Approved', 'Declined') then raise exception 'A decision is not edited. Ask for a new approval'; end if;
    if r = 'member' and coalesce(d->>'decision', 'Waiting') <> 'Waiting' then raise exception 'You ask; an approver decides'; end if;
    if d->>'decision' in ('Approved', 'Changes needed', 'Declined') then new.data := d || jsonb_build_object('decidedBy', me, 'decidedOn', day); else new.data := d - 'decidedBy' - 'decidedOn'; end if;
  elsif new.kind = 'stateline' then
    if d->>'status' = 'Met' and (coalesce(d->>'src', '') !~* '^https://' or coalesce(d->>'verified', '') !~ '^\d{4}-\d{2}-\d{2}$') then raise exception 'Met needs its official source and the date it was read. Without them it is Blind'; end if;
  elsif new.kind = 'gate' then
    if d->>'outcome' = 'Needs counsel' and coalesce(d->>'closed', '') <> '' and coalesce(btrim(d->>'said'), '') = '' then raise exception 'Say what counsel said before this is closed'; end if;
    if tg_op = 'UPDATE' and o->>'outcome' = 'Needs counsel' and d->>'outcome' is distinct from 'Needs counsel' and r is distinct from 'owner' then raise exception 'Only the owner changes an outcome held for counsel'; end if;
  elsif new.kind = 'memo' then
    if d->>'who' = 'Needs counsel' and coalesce(d->>'closed', '') <> '' and coalesce(btrim(d->>'answer'), '') = '' then raise exception 'Record the answer before this question is closed'; end if;
  end if;
  return new;
end $$;
drop trigger if exists dash_gl_guard on public.dash_items;
create trigger dash_gl_guard before insert or update on public.dash_items for each row when (new.product in ('growth','legal') and new.kind in ('touch','prospect','question','signature','approval','stateline','gate','memo')) execute function public.dash_gl_guard();

revoke all on function public.ascend_top(uuid), public.growth_stopped(uuid, text), public.dash_gl_guard(), public.dash_note_guard(), public.dash_row_ok(uuid, text, text, uuid, jsonb, text, text) from public, anon;
grant execute on function public.ascend_top(uuid), public.growth_stopped(uuid, text), public.dash_row_ok(uuid, text, text, uuid, jsonb, text, text) to authenticated;

-- ---------------------------------------------------------------- 7 · an outside guest (a buyer, a signer, outside counsel, a client contact) reads
-- their own line and the company's staff, and never another guest. Everyone else reads the list as before (040).
drop policy if exists dash_members_read on public.dash_members;
create policy dash_members_read on public.dash_members for select
  using (public.core_role(company) is not null and (email = public.core_me() or public.core_role(company) in ('owner','admin','support')
         or (not public.dash_is_mentor_house(company) and (public.core_role(company) <> 'guest' or role <> 'guest'))));

-- ---------------------------------------------------------------- 8 · who holds what
insert into public.dash_entitlements(company, product, tier, status, trial_ends)
select '6b32e3a3-7f0c-43ab-a2eb-1495bbd21815', x, 'pro', 'active', null from unnest(array['growth','legal']) x where exists (select 1 from public.dash_companies where id = '6b32e3a3-7f0c-43ab-a2eb-1495bbd21815')
on conflict (company, product) do update set tier = 'pro', status = 'active', trial_ends = null, updated_at = now();
insert into public.dash_audit(company, who, what)
select '6b32e3a3-7f0c-43ab-a2eb-1495bbd21815', 'tedick@dashriteadvisory.com', 'DashRite set legal (Dash Legal) to pro active (041, Chair order 1 Jan 2027)'
where exists (select 1 from public.dash_companies where id = '6b32e3a3-7f0c-43ab-a2eb-1495bbd21815')
  and not exists (select 1 from public.dash_audit where company = '6b32e3a3-7f0c-43ab-a2eb-1495bbd21815' and what like 'DashRite set legal (Dash Legal)%');

-- What the Chair should see: every Dash app, its company, and the seat you hold in it. Nine lines, eight apps (Dash Books serves two companies).
select * from (
  select case e.product when 'crm' then 'Dash Raptor' when 'books' then 'Dash Books' when 'growth' then 'Dash Growth' when 'legal' then 'Dash Legal' when 'learn' then 'Dash Learning and Development' when 'mentor' then 'Dash Mentorship' else e.product end as app,
         x.name as company, m.role as your_seat, e.status
    from public.dash_entitlements e join public.dash_companies x on x.id = e.company join public.dash_members m on m.company = x.id and m.active
   where m.email = 'tedick@dashriteadvisory.com' and e.product in ('crm','books','growth','legal','learn','mentor')
  union all select 'Dash Ascend', c.name, p.access, 'active' from public.ascend_companies c join public.ascend_people p on p.company_id = c.id and p.active where lower(p.email) = 'tedick@dashriteadvisory.com'
  union all select 'Dash Publishing', h.name, p.role, 'active' from public.pub_houses h join public.pub_people p on p.house_id = h.id where lower(p.email) = 'tedick@dashriteadvisory.com'
) z order by 1, 2;
