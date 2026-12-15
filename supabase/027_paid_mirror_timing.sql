-- 027_paid_mirror_timing.sql · Item 617 (15 Dec 2026, the Chair's approval of 14:09 MT). Runs after 026_hotleads_armed.sql. Safe to run twice.
-- Chair's rulings carried here:
--   * Dash Books is the books of record; QuickBooks Online is its mirror. Whatever goes into Books is queued for QuickBooks,
--     one way only (Books -> QuickBooks), so the two never argue about which figure is right.
--   * Getting paid closes the loop: a Books invoice marked Paid moves the company's HOT Leads row to Client.
--   * Every touch can carry the minutes it took, so Velocity and return per hour stop reading Blind.
-- Nothing here sends, posts, pays or files. The mirror queue is drained only by a signed-in owner, admin or manager pressing
-- "Mirror to QuickBooks" in Dash Books; QuickBooks never emails a customer from it.
set client_min_messages = warning;

-- ---------------------------------------------------------------- 1 · the Client stage
create or replace function public.hl_rank(s text) returns int language sql immutable as $$
  select case s when 'New' then 0 when 'Attempted' then 1 when 'Reached' then 2 when 'Replied' then 2 when 'Meeting' then 3
                when 'Proposal' then 4 when 'Handed to Dash CRM' then 4 when 'Won' then 6 when 'Client' then 7 else -1 end
$$;

-- hl_stage_put as in 024, with Client among the stages
create or replace function public.hl_stage_put(c uuid, pg text, k text, company_name text, stage text, note text default null, seen_version int default null)
returns jsonb language plpgsql volatile security invoker set search_path = public as $$
declare r public.dash_items%rowtype;
begin
  if pg !~ '^[a-z0-9-]+\.html$' or coalesce(btrim(k), '') = '' or length(k) > 200 then raise exception 'A HOT Leads row is named by its page and its number'; end if;
  if stage not in ('New','Attempted','Reached','Replied','Meeting','Proposal','Won','Client','Lost','Not now','Stopped','Handed to Dash CRM') then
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

-- hl_back_move as in 025; Lost now overwrites neither Won nor Client
create or replace function public.hl_back_move(c uuid, nm text, st text, why text) returns int
language plpgsql volatile security definer set search_path = public as $$
declare r record; n int := 0;
begin
  if coalesce(btrim(nm), '') = '' then return 0; end if;
  for r in select id, data from public.dash_items
            where company = c and product = 'growth' and kind = 'hlrow' and lower(btrim(data->>'company')) = lower(btrim(nm)) loop
    continue when r.data->>'stage' = st;
    continue when st = 'Lost' and r.data->>'stage' in ('Won', 'Client');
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

-- a Books invoice marked Paid -> the customer's HOT Leads row moves to Client (the 025 trigger also listens to Books now)
create or replace function public.hl_back_paid() returns trigger
language plpgsql security definer set search_path = public as $$
declare d jsonb := new.data; o jsonb := case when tg_op = 'UPDATE' then old.data else '{}'::jsonb end;
begin
  if not public.dash_holds(new.company, 'growth') then return null; end if;
  if new.product = 'books' and new.kind = 'invoice' and d->>'status' = 'Paid' and coalesce(o->>'status', '') <> 'Paid' then
    perform public.hl_back_move(new.company, d->>'customer', 'Client', 'Dash Books invoice ' || coalesce(d->>'no', '') || ' paid');
  end if;
  return null;
end $$;
drop trigger if exists dash_items_hl_paid on public.dash_items;
create trigger dash_items_hl_paid after insert or update on public.dash_items
  for each row when (new.product = 'books' and new.kind = 'invoice') execute function public.hl_back_paid();

-- ---------------------------------------------------------------- 2 · the QuickBooks mirror queue
-- One queue record (books kind qbomirror) per Books record, holding the latest copy waiting to be mirrored.
-- A change made after a record was mirrored queues it again, with the QuickBooks id kept so the mirror updates, not duplicates.
insert into public.dash_kind_rules(product, kind, read_roles, write_roles, remove_roles) values
  ('books','qbomirror', '{owner,admin,manager}', '{owner,admin,manager}', '{owner,admin}')
on conflict (product, kind) do update set read_roles = excluded.read_roles, write_roles = excluded.write_roles, remove_roles = excluded.remove_roles;
create unique index if not exists dash_items_qbomirror_one
  on public.dash_items(company, (data->>'item')) where product = 'books' and kind = 'qbomirror';

create or replace function public.books_qbo_queue() returns trigger
language plpgsql security definer set search_path = public as $$
declare q public.dash_items%rowtype;
begin
  if coalesce(current_setting('dash.qbo', true), '') = 'on' then return null; end if;   -- a write made by the mirror itself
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
drop trigger if exists dash_items_books_qbo on public.dash_items;
create trigger dash_items_books_qbo after insert or update on public.dash_items
  for each row when (new.product = 'books' and new.kind in ('invoice','payment','bill','supplier')) execute function public.books_qbo_queue();

-- the mirror reports back: QuickBooks id and sync token, or the reason it was refused
create or replace function public.books_qbo_done(c uuid, item text, qbo_id text, sync_token text, err text default null)
returns boolean language plpgsql volatile security invoker set search_path = public as $$
declare q public.dash_items%rowtype;
begin
  select * into q from public.dash_items where company = c and product = 'books' and kind = 'qbomirror' and data->>'item' = item;
  if not found then return false; end if;
  update public.dash_items
     set data = case when coalesce(err, '') <> ''
                     then q.data || jsonb_build_object('status', 'Refused', 'error', left(err, 400), 'tried_at', now()::text)
                     else (q.data - 'error') || jsonb_strip_nulls(jsonb_build_object('status', 'Mirrored', 'qbo_id', qbo_id, 'sync_token', sync_token,
                          'mirrored_at', now()::text, 'mirrored_version', q.data->'version'))
                end,
         version = q.version + 1
   where company = c and id = q.id;
  return true;
end $$;
revoke all on function public.books_qbo_done(uuid, text, text, text, text) from public, anon;
grant execute on function public.books_qbo_done(uuid, text, text, text, text) to authenticated;

-- ---------------------------------------------------------------- 3 · cost by market (bills carry a market, e.g. "Florida")
create or replace function public.books_cost_by_market(c uuid, since date default date_trunc('year', current_date)::date)
returns table(market text, bills int, amount numeric) language sql stable security invoker set search_path = public as $$
  select coalesce(nullif(btrim(data->>'market'), ''), 'Not tagged'), count(*)::int,
         round(sum(coalesce(nullif(regexp_replace(coalesce(data->>'amount', ''), '[^0-9.\-]', '', 'g'), '')::numeric, 0)), 2)
    from public.dash_items
   where company = c and product = 'books' and kind = 'bill'
     and coalesce(nullif(data->>'date', '')::date, created_at::date) >= since
   group by 1 order by 3 desc
$$;
revoke all on function public.books_cost_by_market(uuid, date) from public, anon;
grant execute on function public.books_cost_by_market(uuid, date) to authenticated;

-- ---------------------------------------------------------------- 4 · minutes per touch
-- The page records how long a touch took (composer opened to sent, or call start to end) and writes it on the newest touch
-- for that row and week (no week given: the row's newest touch). Velocity and return per hour read these minutes.
create or replace function public.hl_touch_time(c uuid, pg text, k text, n int, secs int)
returns boolean language plpgsql volatile security invoker set search_path = public as $$
declare r public.dash_items%rowtype;
begin
  if secs is null or secs < 1 or secs > 4 * 3600 then raise exception 'A touch time is between 1 second and 4 hours'; end if;
  select * into r from public.dash_items
   where company = c and product = 'growth' and kind = 'hltouch' and data->>'page' = pg and data->>'key' = k and (n is null or (data->>'n')::int = n)
   order by created_at desc limit 1;
  if not found then return false; end if;
  update public.dash_items set data = r.data || jsonb_build_object('secs', coalesce((r.data->>'secs')::int, 0) + secs), version = r.version + 1
   where company = c and id = r.id;
  return true;
end $$;
revoke all on function public.hl_touch_time(uuid, text, text, int, int) from public, anon;
grant execute on function public.hl_touch_time(uuid, text, text, int, int) to authenticated;

-- ---------------------------------------------------------------- 5 · the mirror's own QuickBooks connection
-- Kept as a sealed blob only dash-api can open (TOKEN_KEY); readable and replaceable by the owner and admins of the firm.
-- QuickBooks rotates the refresh token on use, so the mirror writes the new blob back after every run.
insert into public.dash_kind_rules(product, kind, read_roles, write_roles, remove_roles) values
  ('books','qboconn', '{owner,admin,manager}', '{owner,admin,manager}', '{owner,admin}')
on conflict (product, kind) do update set read_roles = excluded.read_roles, write_roles = excluded.write_roles, remove_roles = excluded.remove_roles;

create or replace function public.books_qbo_conn_put(c uuid, blob text, realm text default null)
returns boolean language plpgsql volatile security invoker set search_path = public as $$
declare q public.dash_items%rowtype;
begin
  if coalesce(blob, '') = '' or length(blob) > 4000 then raise exception 'A QuickBooks connection is a sealed blob'; end if;
  select * into q from public.dash_items where company = c and product = 'books' and kind = 'qboconn' order by created_at limit 1;
  if not found then
    insert into public.dash_items(company, product, kind, data)
    values (c, 'books', 'qboconn', jsonb_strip_nulls(jsonb_build_object('blob', blob, 'realm', realm, 'saved_at', now()::text)));
  else
    update public.dash_items set data = q.data || jsonb_strip_nulls(jsonb_build_object('blob', blob, 'realm', realm, 'saved_at', now()::text)),
           version = q.version + 1
     where company = c and id = q.id;
  end if;
  return true;
end $$;
revoke all on function public.books_qbo_conn_put(uuid, text, text) from public, anon;
grant execute on function public.books_qbo_conn_put(uuid, text, text) to authenticated;
