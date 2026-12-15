-- 025_hotleads_back.sql · Item 615 (15 Dec 2026): what happens after the hand-off flows back to the HOT Leads row.
-- Run after 024_hotleads.sql. Safe to run twice.
--
-- When a company that came from HOT Leads moves in the rest of the Dash family, its HOT Leads row (Dash Growth kind hlrow)
-- moves with it, so the market page, the scoreboard and every device show where the company stands:
--   Dash CRM deal      Qualified -> Meeting · Proposal or Negotiation -> Proposal · Won -> Won · Lost -> Lost
--   Client Portal      a meeting request Booked or Held -> Meeting
--   Dash Legal         a contract Signed, or a signature Signed on a contract -> Won
-- A row never moves backward (Lost is the one exception, and it never overwrites Won). Matching is by the company's name,
-- exactly as the hand-off wrote it. Every move is written to dash_link_log under the rule hl_back. Nothing is sent.
set client_min_messages = warning;

create or replace function public.hl_rank(s text) returns int language sql immutable as $$
  select case s when 'New' then 0 when 'Attempted' then 1 when 'Reached' then 2 when 'Replied' then 2 when 'Meeting' then 3
                when 'Proposal' then 4 when 'Handed to Dash CRM' then 4 when 'Won' then 6 else -1 end
$$;

-- move every HOT Leads row of this company named nm to stage st, forward only
create or replace function public.hl_back_move(c uuid, nm text, st text, why text) returns int
language plpgsql volatile security definer set search_path = public as $$
declare r record; n int := 0;
begin
  if coalesce(btrim(nm), '') = '' then return 0; end if;
  for r in select id, data from public.dash_items
            where company = c and product = 'growth' and kind = 'hlrow' and lower(btrim(data->>'company')) = lower(btrim(nm)) loop
    continue when r.data->>'stage' = st;
    continue when st = 'Lost' and r.data->>'stage' = 'Won';
    continue when st <> 'Lost' and public.hl_rank(st) <= public.hl_rank(r.data->>'stage');
    perform set_config('dash.link', 'on', true);
    update public.dash_items set data = data || jsonb_build_object('stage', st, 'stage_at', now(), 'moved_by', why), version = version + 1
     where company = c and id = r.id;
    perform set_config('dash.link', '', true);
    insert into public.dash_link_log(company, rule, source, target, note) values (c, 'hl_back', r.id, null, nm || ': HOT Leads stage ' || st || ' (' || why || ')');
    n := n + 1;
  end loop;
  return n;
end $$;
revoke all on function public.hl_back_move(uuid, text, text, text) from public, anon, authenticated;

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
      perform public.hl_back_move(new.company, nm, st, 'Dash CRM deal ' || (d->>'stage'));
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

drop trigger if exists dash_items_hl_back on public.dash_items;
create trigger dash_items_hl_back after insert or update on public.dash_items
  for each row when (new.product in ('crm','portal','legal')) execute function public.hl_back_links();
