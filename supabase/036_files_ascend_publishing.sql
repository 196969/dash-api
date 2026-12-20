-- Item 648 · Files and text alerts on Dash Ascend and Dash Publishing records (the Chair's ruling, 20 Dec 2026, 5:35 PM ET: "file attachments and text
-- alerts ... do it for Ascend and Publishing"). The same private bucket, dash-files, at <company or house>/<ascend|publishing>/<kind>/
-- <record id>/<file>. A file is never wider than its record: this check runs as the person asking, so the record's own row-level
-- security decides whether they can see it at all. Raptor and Books files keep 035's rules unchanged. Safe to run more than once.
create or replace function public.dash_file_can_ap(path text, what text) returns boolean
language plpgsql stable security invoker set search_path = public as $$
declare c uuid; r uuid; p text := split_part(path, '/', 2); k text := split_part(path, '/', 3); me uuid;
begin
  begin c := split_part(path, '/', 1)::uuid; r := split_part(path, '/', 4)::uuid; exception when others then return false; end;
  if k = '' or split_part(path, '/', 5) = '' or auth.uid() is null then return false; end if;
  if p = 'ascend' then
    me := public.ascend_me(c);
    if me is null and not (what = 'read' and public.ascend_support(c)) then return false; end if;
    if k = 'person' then   -- a person's own record: that person, the managers above them and the admins
      if not exists (select 1 from public.ascend_people x where x.id = r and x.company_id = c) then return false; end if;
      if what = 'remove' then return public.ascend_is_admin(c); end if;
      return public.ascend_is_admin(c) or r = me or public.ascend_manages(c, r) or (what = 'read' and public.ascend_support(c));
    end if;
    if not exists (select 1 from public.ascend_items x where x.id = r and x.company_id = c and x.kind = k) then return false; end if;
    if what = 'read' then return true; end if;
    if what = 'remove' then return public.ascend_is_admin(c); end if;
    return public.ascend_is_admin(c) or exists (select 1 from public.ascend_items x where x.id = r
      and (x.author_id = me or x.person_id = me or (x.person_id is not null and public.ascend_manages(c, x.person_id))));
  elsif p = 'publishing' then
    if public.pub_role(c) is null then return false; end if;
    if not exists (select 1 from public.pub_items x where x.id = r and x.house_id = c and x.kind = k) then return false; end if;
    if what = 'read' then return true; end if;
    if what = 'remove' then return public.pub_role(c) = 'owner'; end if;
    return public.pub_role(c) in ('owner', 'staff') or exists (select 1 from public.pub_items x where x.id = r
      and (x.author_id = public.pub_me(c) or (x.title_id is not null and public.pub_author_of(x.title_id) = public.pub_me(c))));
  end if;
  return false;
end $$;
revoke all on function public.dash_file_can_ap(text, text) from public, anon;
grant execute on function public.dash_file_can_ap(text, text) to authenticated;

-- One set of rules for the bucket: Ascend and Publishing paths go to the check above, every other path to 035's. Whoever added a
-- file may also remove it while they can still see its record.
drop policy if exists dash_files_read on storage.objects;
create policy dash_files_read on storage.objects for select to authenticated using (bucket_id = 'dash-files' and (case when split_part(name, '/', 2) in ('ascend', 'publishing') then public.dash_file_can_ap(name, 'read') else public.dash_file_can(name, 'read') end));
drop policy if exists dash_files_add on storage.objects;
create policy dash_files_add on storage.objects for insert to authenticated with check (bucket_id = 'dash-files' and (case when split_part(name, '/', 2) in ('ascend', 'publishing') then public.dash_file_can_ap(name, 'write') else public.dash_file_can(name, 'write') end));
drop policy if exists dash_files_remove on storage.objects;
create policy dash_files_remove on storage.objects for delete to authenticated using (bucket_id = 'dash-files' and (case when split_part(name, '/', 2) in ('ascend', 'publishing') then (public.dash_file_can_ap(name, 'remove') or (owner = auth.uid() and public.dash_file_can_ap(name, 'read'))) else public.dash_file_can(name, 'remove') end));


-- Text alerts for Dash Ascend and Dash Publishing (the same ruling). One short text a day, about 9 AM Eastern, to the number the company's
-- admin (Ascend) or the house owner (Publishing) saves, sent by dash-api's daily run through Twilio; nothing when nothing is waiting, never
-- twice a day. The number lives here, read and written only through the two calls below; nobody reads the table directly.
create table if not exists public.dash_sms (
  product    text not null check (product in ('ascend', 'publishing')),
  company    uuid not null,
  sms_to     text check (sms_to is null or sms_to ~ '^\+1[0-9]{10}$'),
  sms_on     boolean not null default true,
  sms_last   text,
  updated_at timestamptz not null default now(),
  primary key (product, company)
);
alter table public.dash_sms enable row level security;
revoke all on public.dash_sms from anon, authenticated;

create or replace function public.dash_sms_may(p_product text, p_company uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select case p_product when 'ascend' then coalesce(public.ascend_is_admin(p_company), false)
                        when 'publishing' then coalesce(public.pub_role(p_company) = 'owner', false) else false end;
$$;
create or replace function public.dash_sms_get(p_product text, p_company uuid) returns table (sms_to text, sms_on boolean)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.dash_sms_may(p_product, p_company) then raise exception 'Only the admin or the owner sets text alerts'; end if;
  return query select s.sms_to, s.sms_on from public.dash_sms s where s.product = p_product and s.company = p_company;
end $$;
create or replace function public.dash_sms_set(p_product text, p_company uuid, p_to text, p_on boolean) returns text
language plpgsql security definer set search_path = public as $$
declare d text := regexp_replace(coalesce(p_to, ''), '[^0-9]', '', 'g'); v text;
begin
  if not public.dash_sms_may(p_product, p_company) then raise exception 'Only the admin or the owner sets text alerts'; end if;
  if d = '' then v := null; elsif length(d) = 10 then v := '+1' || d; elsif length(d) = 11 and left(d, 1) = '1' then v := '+' || d;
  else raise exception 'Use a US number: ten digits'; end if;
  insert into public.dash_sms (product, company, sms_to, sms_on) values (p_product, p_company, v, coalesce(p_on, true))
  on conflict (product, company) do update set sms_to = excluded.sms_to, sms_on = excluded.sms_on, updated_at = now();
  return v;
end $$;
revoke all on function public.dash_sms_may(text, uuid), public.dash_sms_get(text, uuid), public.dash_sms_set(text, uuid, text, boolean) from public, anon;
grant execute on function public.dash_sms_get(text, uuid), public.dash_sms_set(text, uuid, text, boolean) to authenticated;

-- Check after running: three rules on the bucket, and the new check in place.
select (select count(*) from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname like 'dash_files_%') as rules,
       (select count(*) from pg_proc where proname = 'dash_file_can_ap') as ascend_publishing_check,
       (select count(*) from pg_proc where proname in ('dash_sms_get', 'dash_sms_set')) as text_alert_calls;
