-- Item 661 (the Chair, 28 Dec 2026): Dash Raptor, Dash Books and QuickBooks linked. Safe to run more than once.
-- Receipts and journal entries join the QuickBooks queue from now on. What DashRite Advisory LLC already holds was entered in QuickBooks by hand
-- before this link, so it is marked as already there (baseline) and is never copied a second time.

create or replace function public.books_qbo_queue() returns trigger
language plpgsql security definer set search_path = public as $$
declare q public.dash_items%rowtype; st text;
begin
  if coalesce(current_setting('dash.qbo', true), '') = 'on' then return null; end if;   -- a write made by the mirror itself
  if exists (select 1 from public.dash_no_qbo where company = new.company) then return null; end if;   -- no QuickBooks for this company
  -- a receipt with nothing under Paid from is covered by a bank line or a journal entry: it is kept, not copied
  st := case when new.kind = 'receipt' and coalesce(new.data->>'paidfrom', '') = '' then 'Not copied' else 'Waiting' end;
  select * into q from public.dash_items where company = new.company and product = 'books' and kind = 'qbomirror' and data->>'item' = new.id::text;
  if not found then
    insert into public.dash_items(company, product, kind, data)
    values (new.company, 'books', 'qbomirror', jsonb_build_object('item', new.id::text, 'kind', new.kind, 'copy', new.data, 'version', new.version,
            'status', st, 'queued_at', now()::text));
  elsif (q.data->>'version')::int is distinct from new.version then
    update public.dash_items
       set data = (q.data - 'error') || jsonb_build_object('copy', new.data, 'version', new.version, 'status', case when coalesce(q.data->>'qbo_id', '') <> '' then 'Waiting' else st end, 'queued_at', now()::text),
           version = q.version + 1
     where company = q.company and id = q.id;
  end if;
  return null;
end $$;

-- everything DashRite Advisory LLC holds today is marked as already in QuickBooks, before the wider trigger is switched on
insert into public.dash_items(company, product, kind, data)
select i.company, 'books', 'qbomirror', jsonb_build_object('item', i.id::text, 'kind', i.kind, 'copy', i.data, 'version', i.version, 'status', 'Mirrored', 'baseline', true,
       'mirrored_at', now()::text, 'note', 'Entered in QuickBooks by hand before the link of 28 December 2026')
  from public.dash_items i join public.dash_companies c on c.id = i.company
 where c.name = 'DashRite Advisory LLC' and i.product = 'books' and i.kind in ('receipt', 'journal') and i.created_at < timestamptz '2026-12-28 12:30:00+00'
   and public.dash_qbo_allowed(i.company)
   and not exists (select 1 from public.dash_items m where m.company = i.company and m.product = 'books' and m.kind = 'qbomirror' and m.data->>'item' = i.id::text);

drop trigger if exists dash_items_books_qbo on public.dash_items;
create trigger dash_items_books_qbo after insert or update on public.dash_items
  for each row when (new.product = 'books' and new.kind in ('invoice','payment','bill','supplier','receipt','journal')) execute function public.books_qbo_queue();

-- The result: what is marked as already in QuickBooks, by kind. DashRite Advisory LLC should read receipt 32 and journal 26.
select c.name as company, m.data->>'kind' as record, count(*) as already_in_quickbooks
  from public.dash_items m join public.dash_companies c on c.id = m.company
 where m.product = 'books' and m.kind = 'qbomirror' and m.data->>'baseline' = 'true' group by 1, 2 order by 1, 2;
