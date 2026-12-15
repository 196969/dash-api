-- Item 613 · HOT Leads on Dash Core (15 Dec 2026, the Chair's order of 06:38 MT). Runs after 023_cepo_legal_erp.sql. Re-runnable.
-- Founders 72 applied as principles: nothing here sends, posts or pays. The HOT Leads pages stay public and keep no prospect data
-- server-side beyond what a signed-in member of the firm writes; every record sits under Dash Core's row-level security.
--   1  two Dash Growth kinds: hlrow (one per HOT Leads company row: its stage, shared by every device and person) and hltouch
--      (one per touch sent: the week, the channel, a hash of the address, an open token and the opens counted against it)
--   2  hl_stage_put: set a row's stage; the same row is updated in place, never duplicated, and a stale write is refused
--   3  hl_touch_log: record a touch and return its open token for the tracking image
--   4  hl_open: the tracking image's call; callable without signing in, and it can only count an open on a token that exists
--   5  hl_handoff: a HOT Leads row becomes a Dash Growth target account marked "Handed to Dash CRM", which the existing
--      growth_to_crm link turns into a CRM company and its contacts; from there crm_won_to_books and books_to_portal carry it on
set client_min_messages = warning;

-- ---------------------------------------------------------------- 1 · the kinds
insert into public.dash_kind_rules(product, kind, read_roles, write_roles, remove_roles) values
  ('growth','hlrow',   '{owner,admin,manager,member}', '{owner,admin,manager,member}', '{owner,admin}'),
  ('growth','hltouch', '{owner,admin,manager,member}', '{owner,admin,manager,member}', '{owner,admin}')
on conflict (product, kind) do update set read_roles = excluded.read_roles, write_roles = excluded.write_roles, remove_roles = excluded.remove_roles;

create unique index if not exists dash_items_hlrow_one
  on public.dash_items(company, (data->>'page'), (data->>'key')) where product = 'growth' and kind = 'hlrow';
create unique index if not exists dash_items_hltouch_token
  on public.dash_items((data->>'token')) where product = 'growth' and kind = 'hltouch';

-- ---------------------------------------------------------------- 2 · the stage, shared across devices
create or replace function public.hl_stage_put(c uuid, pg text, k text, company_name text, stage text, note text default null, seen_version int default null)
returns jsonb language plpgsql volatile security invoker set search_path = public as $$
declare r public.dash_items%rowtype;
begin
  if pg !~ '^[a-z0-9-]+\.html$' or coalesce(btrim(k), '') = '' or length(k) > 200 then raise exception 'A HOT Leads row is named by its page and its number'; end if;
  if stage not in ('New','Attempted','Reached','Replied','Meeting','Proposal','Won','Lost','Not now','Stopped','Handed to Dash CRM') then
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

-- ---------------------------------------------------------------- 3 · a touch and its open token
create or replace function public.hl_touch_log(c uuid, pg text, k text, n int, channel text, address text default null, sent date default current_date)
returns uuid language plpgsql volatile security invoker set search_path = public as $$
declare t uuid := gen_random_uuid();
begin
  if n not between 1 and 6 then raise exception 'A touch is numbered 1 to 6'; end if;
  if channel not in ('email','call') then raise exception 'A touch is an email or a call'; end if;
  insert into public.dash_items(company, product, kind, data)
  values (c, 'growth', 'hltouch', jsonb_strip_nulls(jsonb_build_object('page', pg, 'key', k, 'n', n, 'channel', channel, 'sent', sent::text,
          'addr_hash', case when coalesce(address, '') = '' then null else md5(lower(btrim(address))) end,
          'token', t::text, 'opens', 0)));
  return t;
end $$;

-- ---------------------------------------------------------------- 4 · the open, counted without signing in
create or replace function public.hl_open(t text) returns boolean
language plpgsql volatile security definer set search_path = public as $$
declare r public.dash_items%rowtype;
begin
  if t !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then return false; end if;
  select * into r from public.dash_items where product = 'growth' and kind = 'hltouch' and data->>'token' = t;
  if not found then return false; end if;
  -- an image fetched again inside a minute (a preview pane, a proxy) is the same open
  if r.data ? 'last_open' and (r.data->>'last_open')::timestamptz > now() - interval '1 minute' then return true; end if;
  update public.dash_items
     set data = r.data || jsonb_build_object('opens', coalesce((r.data->>'opens')::int, 0) + 1,
                                             'first_open', coalesce(r.data->>'first_open', now()::text), 'last_open', now()::text),
         version = r.version + 1
   where company = r.company and id = r.id;
  return true;
end $$;
revoke all on function public.hl_open(text) from public;
grant execute on function public.hl_open(text) to anon, authenticated;

-- ---------------------------------------------------------------- 5 · the hand-off to Dash Growth and on to Dash CRM
create or replace function public.hl_handoff(c uuid, pg text, k text, d jsonb) returns uuid
language plpgsql volatile security invoker set search_path = public as $$
declare a uuid; nm text := btrim(coalesce(d->>'company', ''));
begin
  if nm = '' then raise exception 'A hand-off names the company'; end if;
  select id into a from public.dash_items where company = c and product = 'growth' and kind = 'account' and lower(btrim(data->>'name')) = lower(nm) limit 1;
  if a is null then
    insert into public.dash_items(company, product, kind, data)
    values (c, 'growth', 'account', jsonb_strip_nulls(jsonb_build_object('name', nm, 'industry', d->>'industry', 'city', d->>'city', 'state', d->>'state',
            'source', 'HOT Leads', 'status', 'Researching', 'hl', pg || '#' || k)))
    returning id into a;
  end if;
  if coalesce(d->>'dm', '') <> '' then
    insert into public.dash_items(company, product, kind, data)
    select c, 'growth', 'prospect', jsonb_strip_nulls(jsonb_build_object('name', d->>'dm', 'title', d->>'title', 'email', nullif(lower(btrim(coalesce(d->>'email', ''))), ''),
           'phone', d->>'phone', 'account', a::text, 'consent', d->>'consent', 'source', 'HOT Leads'))
    where not exists (select 1 from public.dash_items where company = c and product = 'growth' and kind = 'prospect' and data->>'account' = a::text
                      and lower(btrim(data->>'name')) = lower(btrim(d->>'dm')));
  end if;
  -- the status change is what the growth_to_crm link listens for
  update public.dash_items set data = data || '{"status":"Handed to Dash CRM"}'::jsonb, version = version + 1
   where company = c and id = a and coalesce(data->>'status', '') <> 'Handed to Dash CRM';
  perform public.hl_stage_put(c, pg, k, nm, 'Handed to Dash CRM', null, null);
  return a;
end $$;

revoke all on function public.hl_stage_put(uuid, text, text, text, text, text, int) from public, anon;
revoke all on function public.hl_touch_log(uuid, text, text, int, text, text, date) from public, anon;
revoke all on function public.hl_handoff(uuid, text, text, jsonb) from public, anon;
grant execute on function public.hl_stage_put(uuid, text, text, text, text, text, int) to authenticated;
grant execute on function public.hl_touch_log(uuid, text, text, int, text, text, date) to authenticated;
grant execute on function public.hl_handoff(uuid, text, text, jsonb) to authenticated;
