-- 032 · Item 642 · Dash Raptor stands alone (the Chair's order, 20 Dec 2026, 9:35 AM ET: "a world-class operating CRM system, standalone,
-- that can eventually be sold ... a login, everything that is the same setup as the current Ascend, but in the image of Raptor CRM").
-- The standalone app is app-raptor.html (raptor.dashriteadvisory.com once its address is live). Its records are Dash Core items of
-- product 'crm', so nothing here makes a new table. What changes:
--   1  four new kinds for Dash Raptor, each with who may read, write and remove it:
--        lead        names not yet qualified           read and write: every member; remove: owner, admin, manager
--        sequence    a plan of weekly touches          read: every member; write: owner, admin, manager; remove: owner, admin
--        enrollment  one contact in one sequence       read and write: every member; remove: owner, admin, manager
--        setting     stages, win chances and lists     read: every member; write and remove: owner, admin
--   2  DashRite Advisory LLC holds Dash Raptor (crm) pro, active, so HOT Leads hand-offs land in the firm's own Raptor
--      (the growth_to_crm link only runs for a company holding crm), with an audit row
--   3  a Raptor deal moved to "Meeting held" or "Proposal sent" (the standalone's stage names) moves its HOT Leads row back,
--      as Qualified and Proposal already did. The function is 031's definition with those two names added.
-- Re-runnable. Run once in the Supabase SQL editor; nothing else is needed.

insert into public.dash_kind_rules(product, kind, read_roles, write_roles, remove_roles) values
  ('crm','lead',       '{owner,admin,manager,member}', '{owner,admin,manager,member}', '{owner,admin,manager}'),
  ('crm','sequence',   '{owner,admin,manager,member}', '{owner,admin,manager}',        '{owner,admin}'),
  ('crm','enrollment', '{owner,admin,manager,member}', '{owner,admin,manager,member}', '{owner,admin,manager}'),
  ('crm','setting',    '{owner,admin,manager,member}', '{owner,admin}',                '{owner,admin}')
on conflict (product, kind) do update set read_roles = excluded.read_roles, write_roles = excluded.write_roles, remove_roles = excluded.remove_roles;

insert into public.dash_entitlements(company, product, tier, status, trial_ends)
select '6b32e3a3-7f0c-43ab-a2eb-1495bbd21815', 'crm', 'pro', 'active', null
where exists (select 1 from public.dash_companies where id = '6b32e3a3-7f0c-43ab-a2eb-1495bbd21815')
on conflict (company, product) do update set tier = 'pro', status = 'active', trial_ends = null, updated_at = now();
insert into public.dash_audit(company, who, what)
select '6b32e3a3-7f0c-43ab-a2eb-1495bbd21815', 'tedick@dashriteadvisory.com', 'DashRite set crm (Dash Raptor) to pro active (032, Chair order 20 Dec 2026)'
where exists (select 1 from public.dash_companies where id = '6b32e3a3-7f0c-43ab-a2eb-1495bbd21815')
  and not exists (select 1 from public.dash_audit where company = '6b32e3a3-7f0c-43ab-a2eb-1495bbd21815' and what like 'DashRite set crm (Dash Raptor)%');

create or replace function public.hl_back_links() returns trigger
language plpgsql security definer set search_path = public as $$
declare d jsonb := new.data; o jsonb := case when tg_op = 'UPDATE' then old.data else '{}'::jsonb end; nm text; st text;
begin
  if coalesce(current_setting('dash.link', true), '') = 'on' then return null; end if;
  if not public.dash_holds(new.company, 'growth') then return null; end if;
  if new.product = 'crm' and new.kind = 'deal' and coalesce(d->>'stage', '') <> coalesce(o->>'stage', '') then
    st := case d->>'stage' when 'Qualified' then 'Meeting' when 'Meeting held' then 'Meeting' when 'Proposal' then 'Proposal' when 'Proposal sent' then 'Proposal' when 'Negotiation' then 'Proposal'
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

select kind, write_roles, remove_roles from public.dash_kind_rules where product = 'crm' and kind in ('lead','sequence','enrollment','setting') order by kind;
