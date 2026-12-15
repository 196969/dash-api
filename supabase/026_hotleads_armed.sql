-- 026 · Item 616 · an open counts only after the email has actually gone out.
-- Found 15 Dec 2026: the open image loads when a draft is opened in Outlook on the web (while it is built, and again when the
-- Chair opens it to press Send), so every draft counted the sender's own views as opens. From here a touch is "armed" when its
-- send is read from Sent Items; hl_open counts nothing on a touch that is not armed. Re-runnable.

-- 1 · the open: unarmed touches answer true (the token exists) but count nothing
create or replace function public.hl_open(t text) returns boolean
language plpgsql volatile security definer set search_path = public as $$
declare r public.dash_items%rowtype;
begin
  if t !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then return false; end if;
  select * into r from public.dash_items where product = 'growth' and kind = 'hltouch' and data->>'token' = t;
  if not found then return false; end if;
  -- not yet sent: the sender's own view of a draft is not an open
  if not (r.data ? 'armed_at') or (r.data->>'armed_at')::timestamptz > now() then return true; end if;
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

-- 2 · arming: a signed-in member marks a touch sent, at the time read from Sent Items. Only the newest unarmed touch for that
--     page, row and week is armed; an armed touch is never re-armed (so its opens are never reset).
create or replace function public.hl_arm(c uuid, pg text, k text, n int, at timestamptz default now())
returns boolean language plpgsql volatile security invoker set search_path = public as $$
declare r public.dash_items%rowtype;
begin
  select * into r from public.dash_items
   where company = c and product = 'growth' and kind = 'hltouch' and data->>'page' = pg and data->>'key' = k and (data->>'n')::int = n
     and not (data ? 'armed_at')
   order by created_at desc limit 1;
  if not found then return false; end if;
  update public.dash_items
     set data = (r.data - 'opens' - 'first_open' - 'last_open') || jsonb_build_object('armed_at', at::text, 'sent', (at at time zone 'UTC')::date::text, 'opens', 0),
         version = r.version + 1
   where company = c and id = r.id;
  return true;
end $$;
revoke all on function public.hl_arm(uuid, text, text, int, timestamptz) from public, anon;
grant execute on function public.hl_arm(uuid, text, text, int, timestamptz) to authenticated;

-- 3 · clear the self-opens already counted on touches that were never armed
update public.dash_items
   set data = (data - 'first_open' - 'last_open') || jsonb_build_object('opens', 0), version = version + 1
 where product = 'growth' and kind = 'hltouch' and not (data ? 'armed_at')
   and (coalesce((data->>'opens')::int, 0) <> 0 or data ? 'first_open');
