-- 033 · Item 643 · Dash Books stands alone (the Chair's order, 20 Dec 2026, 10:19 AM ET: "create dash books ... every single step that
-- we just did ... in the image of ... the overall dash CRM"; his answers: rebuild to Raptor depth, DashRite then Dash Publishing LLC,
-- keep the QuickBooks mirror, books.dashriteadvisory.com). The standalone app is app-dashbooks.html. Its records are the Dash Core items
-- of product 'books' already on file (017, 027, 030), so nothing here makes a new table. What changes:
--   1  two new kinds:  setting  the company behind the books and the date the books are closed through
--                                 read: owner, admin, manager; write and remove: owner, admin
--                      close    one line per month closed or reopened, with who, when and why
--                                 read: owner, admin, manager; write: owner, admin; remove: nobody
--   2  closed months are enforced here, not only in the page: a books record dated on or before the closed-through date cannot be added,
--      changed or removed by anyone. To correct a closed month, an owner or admin moves the date back on Close the month (kept in close).
--      Hand-offs from other Dash apps (Dash Raptor, Dash Ascend, Dash Publishing) are never refused; they land and show on Today.
--   3  DashRite Advisory LLC and Dash Publishing LLC both keep Dash Books pro, active (029 and 030 granted them); checked, not changed.
-- Re-runnable. Run once in the Supabase SQL editor; nothing else is needed.

insert into public.dash_kind_rules(product, kind, read_roles, write_roles, remove_roles) values
  ('books','setting', '{owner,admin,manager}', '{owner,admin}', '{owner,admin}'),
  ('books','close',   '{owner,admin,manager}', '{owner,admin}', '{}')
on conflict (product, kind) do update set read_roles = excluded.read_roles, write_roles = excluded.write_roles, remove_roles = excluded.remove_roles;

create or replace function public.books_date_of(k text, d jsonb) returns date language sql immutable as $$
  select case
    when k in ('statement','invoice','payment','bill','receipt','journal','claim','credit') and coalesce(d->>'date','') ~ '^\d{4}-\d{2}-\d{2}' then left(d->>'date', 10)::date
    when k in ('payrun','timesheet') and coalesce(d->>'period','') ~ '^\d{4}-\d{2}-\d{2}' then left(d->>'period', 10)::date
  end
$$;

create or replace function public.books_lock_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare c uuid := coalesce(new.company, old.company); lk date; dn date; do_ date;
begin
  if coalesce(new.product, old.product) <> 'books' then return coalesce(new, old); end if;
  if coalesce(current_setting('dash.link', true), '') = 'on' then return coalesce(new, old); end if;   -- hand-offs from other Dash apps land
  select case when coalesce(data->>'lock_date','') ~ '^\d{4}-\d{2}-\d{2}$' then (data->>'lock_date')::date end into lk
    from public.dash_items where company = c and product = 'books' and kind = 'setting' and data->>'key' = 'books' limit 1;
  if lk is null then return coalesce(new, old); end if;
  if tg_op <> 'DELETE' then dn := public.books_date_of(new.kind, new.data); end if;
  if tg_op <> 'INSERT' then do_ := public.books_date_of(old.kind, old.data); end if;
  if (dn is not null and dn <= lk) or (do_ is not null and do_ <= lk) then
    raise exception 'That month is closed (books closed through %). Reopen it on Close the month first.', to_char(lk, 'YYYY-MM-DD');
  end if;
  return coalesce(new, old);
end $$;
drop trigger if exists dash_items_books_lock on public.dash_items;
create trigger dash_items_books_lock before insert or update or delete on public.dash_items for each row execute function public.books_lock_guard();

select c.name, e.product, e.tier, e.status from public.dash_entitlements e join public.dash_companies c on c.id = e.company
 where e.product = 'books' and (e.company = '6b32e3a3-7f0c-43ab-a2eb-1495bbd21815' or c.name = 'Dash Publishing LLC') order by c.name;
