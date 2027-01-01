-- Item 666 · the Chair's order of 1 Jan 2027: one title and one level of right in every Dash app. Owner, everywhere.
-- Dash Ascend stopped at Admin. It gains Owner, above Admin, the same top seat as every other app. Nothing is removed. Re-runnable.
-- ---------------------------------------------------------------- 1 · Dash Ascend gains Owner
alter table public.ascend_people drop constraint if exists ascend_people_access_check;
alter table public.ascend_people add constraint ascend_people_access_check check (access in ('owner','admin','manager','employee'));

create or replace function public.ascend_is_admin(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.ascend_people p
                 where p.company_id = p_company and p.user_id = auth.uid() and p.active and p.access in ('owner','admin') and auth.uid() is not null);
$$;
create or replace function public.ascend_is_owner(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.ascend_people p
                 where p.company_id = p_company and p.user_id = auth.uid() and p.active and p.access = 'owner' and auth.uid() is not null);
$$;
create or replace function public.ascend_top(p_company uuid) returns boolean language sql stable security definer set search_path = public as $$
  select public.ascend_is_owner(p_company)
      or coalesce((select case when c.core_company is not null then coalesce(public.core_role(c.core_company) = 'owner', false) else public.ascend_is_admin(p_company) end
                     from public.ascend_companies c where c.id = p_company), false) $$;
create or replace function public.dash_ascend_admin(a uuid) returns uuid language sql stable security definer set search_path = public as $$
  select id from public.ascend_people where company_id = a and active and access in ('owner','admin') order by (access = 'owner') desc, created_at limit 1 $$;

create or replace function public.ascend_people_guard() returns trigger language plpgsql security definer set search_path = public as $$
declare cur uuid; steps int := 0; tops int; may boolean;
begin
  if tg_op in ('INSERT','UPDATE') then
    new.email := lower(trim(new.email));
    if tg_op = 'UPDATE' and new.company_id <> old.company_id then raise exception 'A person cannot move to another company'; end if;
    if tg_op = 'UPDATE' and new.user_id is distinct from old.user_id and coalesce(current_setting('ascend.claim', true), '') <> 'on' then
      raise exception 'A sign-in is linked only when that person signs in';
    end if;
    if tg_op = 'INSERT' and new.user_id is not null and coalesce(current_setting('ascend.claim', true), '') <> 'on' then
      raise exception 'A sign-in is linked only when that person signs in';
    end if;
    if new.manager_id is not null then
      if new.manager_id = new.id then raise exception 'A person cannot report to themselves'; end if;
      if not exists (select 1 from public.ascend_people m where m.id = new.manager_id and m.company_id = new.company_id) then
        raise exception 'The manager must be in the same company';
      end if;
      cur := new.manager_id;
      while cur is not null and steps < 50 loop
        if cur = new.id then raise exception 'That manager would make the reporting line loop'; end if;
        select manager_id into cur from public.ascend_people where id = cur; steps := steps + 1;
      end loop;
    end if;
  end if;
  -- Only an owner makes, changes or removes an owner. (No signed-in person: a script, or a whole company being removed.)
  may := auth.uid() is null or coalesce(current_setting('ascend.claim', true), '') = 'on' or public.ascend_is_operator();
  if not may and tg_op = 'INSERT' and new.access = 'owner' and not public.ascend_is_owner(new.company_id) then raise exception 'Only an owner makes another owner'; end if;
  if not may and tg_op = 'UPDATE' and new.access = 'owner' and old.access <> 'owner' and not public.ascend_is_owner(old.company_id) then raise exception 'Only an owner makes another owner'; end if;
  if not may and tg_op in ('UPDATE','DELETE') and old.access = 'owner' and not public.ascend_is_owner(old.company_id) then raise exception 'Only an owner changes an owner'; end if;
  -- Every company keeps at least one active owner or admin, and a company that has an owner keeps one.
  if tg_op = 'DELETE' or (tg_op = 'UPDATE' and old.access in ('owner','admin') and old.active and (new.access <> old.access or not new.active)) then
    if old.access in ('owner','admin') and old.active and exists (select 1 from public.ascend_companies where id = old.company_id) then
      if old.access = 'owner' then
        select count(*) into tops from public.ascend_people where company_id = old.company_id and access = 'owner' and active and id <> old.id;
        if tops = 0 then raise exception 'A company keeps at least one owner'; end if;
      elsif tg_op = 'DELETE' or new.access <> 'owner' or not new.active then
        select count(*) into tops from public.ascend_people where company_id = old.company_id and access in ('owner','admin') and active and id <> old.id;
        if tops = 0 then raise exception 'A company keeps at least one admin'; end if;
      end if;
    end if;
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end $$;

-- An Ascend owner is the owner in Dash Core too. A company's first admin keeps becoming its Core owner, as before.
create or replace function public.ascend_core_member(p public.ascend_people, c uuid, first_admin boolean) returns void language plpgsql security definer set search_path = public as $$
declare want text := case when p.access = 'owner' then 'owner' when p.access = 'admin' then case when first_admin then 'owner' else 'admin' end when p.access = 'manager' then 'manager' else 'member' end;
begin
  insert into public.dash_members(company, email, user_id, name, role, active) values (c, p.email, p.user_id, left(p.name, 120), want, p.active)
    on conflict (company, email) do update set
      name = coalesce(public.dash_members.name, excluded.name),
      user_id = coalesce(public.dash_members.user_id, excluded.user_id),
      role = case when public.dash_role_rank(excluded.role) > public.dash_role_rank(public.dash_members.role) then excluded.role else public.dash_members.role end,
      active = excluded.active;
end $$;
-- The person a company is set up for is its Owner in Dash Ascend, as in every other app.
create or replace function public.ascend_create_company(p_name text, p_package text, p_admin_email text, p_admin_name text) returns uuid language plpgsql security definer set search_path = public as $$
declare cid uuid;
begin
  if not public.ascend_is_operator() then raise exception 'Only DashRite sets up a company'; end if;
  insert into public.ascend_companies (name, package, created_by) values (p_name, coalesce(p_package, 'full'), auth.uid()) returning id into cid;
  insert into public.ascend_people (company_id, email, name, access) values (cid, lower(trim(p_admin_email)), p_admin_name, 'owner');
  insert into public.ascend_log (company_id, user_id, action, what, detail) values (cid, auth.uid(), 'insert', 'ascend_companies', jsonb_build_object('name', p_name, 'package', p_package));
  return cid;
end $$;

-- ---------------------------------------------------------------- 2 · the Chair's seat stays Owner
-- In DashRite's own three companies, nobody can lower, switch off or remove the Chair's seat, in any app, and it cannot be added back at less than Owner.
create or replace function public.dash_chair_seat() returns trigger language plpgsql security definer set search_path = public as $$
declare o jsonb := case when tg_op = 'INSERT' then '{}'::jsonb else to_jsonb(old) end; n jsonb := case when tg_op = 'DELETE' then '{}'::jsonb else to_jsonb(new) end;
        chair text := 'tedick@dashriteadvisory.com'; home boolean;
begin
  if lower(coalesce(o->>'email','')) <> chair and lower(coalesce(n->>'email','')) <> chair then return case when tg_op = 'DELETE' then old else new end; end if;
  home := case tg_table_name
    when 'dash_members' then coalesce(o->>'company', n->>'company') in ('6b32e3a3-7f0c-43ab-a2eb-1495bbd21815','7537efbe-4c65-45ed-a17c-42b2f9a0661c','da39192f-f68c-4e29-853e-56cf57d44f09')
      and exists (select 1 from public.dash_companies where id = coalesce(o->>'company', n->>'company')::uuid)
    when 'ascend_people' then exists (select 1 from public.ascend_companies c where c.id = coalesce(o->>'company_id', n->>'company_id')::uuid and c.core_company = '6b32e3a3-7f0c-43ab-a2eb-1495bbd21815')
    else exists (select 1 from public.pub_houses h where h.id = coalesce(o->>'house_id', n->>'house_id')::uuid and h.name = 'Dash Publishing LLC') end;
  if home and (tg_op = 'DELETE' or lower(coalesce(n->>'email','')) <> chair or coalesce(n->>'role', n->>'access') is distinct from 'owner' or (n->>'active')::boolean is not true) then
    raise exception 'The Chair is the Owner in every Dash app, and that seat does not change';
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end $$;

-- His Ascend seat becomes Owner; then the seats are held.
update public.ascend_people p set access = 'owner' from public.ascend_companies c
 where c.id = p.company_id and c.core_company = '6b32e3a3-7f0c-43ab-a2eb-1495bbd21815' and lower(p.email) = 'tedick@dashriteadvisory.com' and p.access <> 'owner';
drop trigger if exists dash_chair_seat on public.dash_members;
create trigger dash_chair_seat before insert or update or delete on public.dash_members for each row execute function public.dash_chair_seat();
drop trigger if exists zz_dash_chair_seat on public.ascend_people;
create trigger zz_dash_chair_seat before insert or update or delete on public.ascend_people for each row execute function public.dash_chair_seat();
drop trigger if exists zz_dash_chair_seat on public.pub_people;
create trigger zz_dash_chair_seat before insert or update or delete on public.pub_people for each row execute function public.dash_chair_seat();

-- ---------------------------------------------------------------- 3 · one list that shows it, for this build and every later one
create or replace function public.dash_chair_seats() returns table(app text, company text, your_seat text, status text) language sql stable security definer set search_path = public as $$
  select case e.product when 'crm' then 'Dash Raptor' when 'books' then 'Dash Books' when 'growth' then 'Dash Growth' when 'legal' then 'Dash Legal' when 'learn' then 'Dash Learning and Development' when 'mentor' then 'Dash Mentorship' else e.product end,
         x.name, initcap(m.role), e.status
    from public.dash_entitlements e join public.dash_companies x on x.id = e.company join public.dash_members m on m.company = x.id and m.active
   where m.email = 'tedick@dashriteadvisory.com' and e.product <> 'ascend'
  union all select 'Dash Ascend', c.name, initcap(p.access), 'active' from public.ascend_companies c join public.ascend_people p on p.company_id = c.id and p.active where lower(p.email) = 'tedick@dashriteadvisory.com'
  union all select 'Dash Publishing', h.name, initcap(p.role), 'active' from public.pub_houses h join public.pub_people p on p.house_id = h.id and p.active where lower(p.email) = 'tedick@dashriteadvisory.com'
  order by 1, 2 $$;
revoke all on function public.ascend_is_owner(uuid), public.dash_chair_seat(), public.dash_chair_seats(), public.ascend_core_member(public.ascend_people, uuid, boolean) from public, anon, authenticated;
grant execute on function public.ascend_is_owner(uuid) to authenticated;

-- What the Chair should see: nine lines, eight apps, and the word Owner on every one.
select * from public.dash_chair_seats();
