-- 028_clicks_variants_owners.sql · Item 618 (15 Dec 2026, the Chair's approval of 14:37 MT). Runs after 027_paid_mirror_timing.sql. Safe to run twice.
--   1  hl_click: a link in a tracked email goes through dash-api (/api/c/<token>?u=<address>); the click is counted on the touch,
--      only once the touch is marked sent (armed, 026), so the sender's own tests never count. Callable without signing in, and it can
--      only count on a token that exists. Link scanners in some mail systems click every link on arrival: a click inside the first
--      two minutes after the send is kept apart as "scanned", not counted as a person.
--   2  hl_touch_tag: a touch carries the subject-line variant it went out with (A or B), so replies can be compared by variant.
--   3  hl_row_owner: a HOT Leads row carries the firm member who works it, so the Scoreboard and Today can show work by person.
-- Nothing here sends anything.
set client_min_messages = warning;

create or replace function public.hl_click(t text) returns boolean
language plpgsql volatile security definer set search_path = public as $$
declare r public.dash_items%rowtype; scanned boolean;
begin
  if t !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then return false; end if;
  select * into r from public.dash_items where product = 'growth' and kind = 'hltouch' and data->>'token' = t;
  if not found then return false; end if;
  if not (r.data ? 'armed_at') then return true; end if;   -- a draft's link, tried by its sender: not counted
  scanned := (r.data->>'armed_at')::timestamptz > now() - interval '2 minutes';
  update public.dash_items
     set data = r.data || case when scanned
                               then jsonb_build_object('scans', coalesce((r.data->>'scans')::int, 0) + 1)
                               else jsonb_build_object('clicks', coalesce((r.data->>'clicks')::int, 0) + 1,
                                                       'first_click', coalesce(r.data->>'first_click', now()::text), 'last_click', now()::text) end,
         version = r.version + 1
   where company = r.company and id = r.id;
  return true;
end $$;
revoke all on function public.hl_click(text) from public;
grant execute on function public.hl_click(text) to anon, authenticated;

create or replace function public.hl_touch_tag(c uuid, pg text, k text, n int, variant text)
returns boolean language plpgsql volatile security invoker set search_path = public as $$
declare r public.dash_items%rowtype;
begin
  if variant !~ '^[A-Z]$' then raise exception 'A variant is one capital letter'; end if;
  select * into r from public.dash_items
   where company = c and product = 'growth' and kind = 'hltouch' and data->>'page' = pg and data->>'key' = k and (n is null or (data->>'n')::int = n)
   order by created_at desc limit 1;
  if not found then return false; end if;
  update public.dash_items set data = r.data || jsonb_build_object('variant', variant), version = r.version + 1 where company = c and id = r.id;
  return true;
end $$;
revoke all on function public.hl_touch_tag(uuid, text, text, int, text) from public, anon;
grant execute on function public.hl_touch_tag(uuid, text, text, int, text) to authenticated;

create or replace function public.hl_row_owner(c uuid, pg text, k text, company_name text, owner_email text)
returns boolean language plpgsql volatile security invoker set search_path = public as $$
declare r public.dash_items%rowtype; em text := nullif(lower(btrim(coalesce(owner_email, ''))), '');
begin
  if em is not null and em !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'An owner is a firm member''s email'; end if;
  if pg !~ '^[a-z0-9-]+\.html$' or coalesce(btrim(k), '') = '' then raise exception 'A HOT Leads row is named by its page and its number'; end if;
  select * into r from public.dash_items where company = c and product = 'growth' and kind = 'hlrow' and data->>'page' = pg and data->>'key' = k;
  if not found then
    insert into public.dash_items(company, product, kind, data)
    values (c, 'growth', 'hlrow', jsonb_strip_nulls(jsonb_build_object('page', pg, 'key', k, 'company', company_name, 'stage', 'New', 'owner', em, 'stage_at', now())));
  else
    update public.dash_items set data = case when em is null then r.data - 'owner' else r.data || jsonb_build_object('owner', em) end, version = r.version + 1
     where company = c and id = r.id;
  end if;
  return true;
end $$;
revoke all on function public.hl_row_owner(uuid, text, text, text, text) from public, anon;
grant execute on function public.hl_row_owner(uuid, text, text, text, text) to authenticated;
