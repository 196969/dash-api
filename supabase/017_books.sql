-- Item 589 · Dash Books on Dash Core, with Payroll preparation (13 Dec 2026). Runs after 014_dash_items.sql. Re-runnable.
-- Roles: owner; admin is the payroll admin; manager is the bookkeeper or the outside accountant (free seat); member is staff, who add receipts only. Payroll preparation only: no Social Security number, bank account number or full EIN is a field anywhere, and nothing here files or pays a tax or moves wages.
-- Who may read, write and remove each kind; dash_items (014) enforces it for every record.
set client_min_messages = warning;
insert into public.dash_kind_rules(product, kind, read_roles, write_roles, remove_roles) values
  ('books','account', '{owner,admin,manager}', '{owner,admin,manager}', '{owner,admin}'),
  ('books','statement', '{owner,admin,manager}', '{owner,admin,manager}', '{owner,admin,manager}'),
  ('books','invoice', '{owner,admin,manager}', '{owner,admin,manager}', '{owner,admin}'),
  ('books','payment', '{owner,admin,manager}', '{owner,admin,manager}', '{owner,admin}'),
  ('books','bill', '{owner,admin,manager}', '{owner,admin,manager}', '{owner,admin}'),
  ('books','receipt', '{owner,admin,manager,member}', '{owner,admin,manager,member}', '{owner,admin,manager}'),
  ('books','subscription', '{owner,admin,manager}', '{owner,admin,manager}', '{owner,admin}'),
  ('books','journal', '{owner,admin,manager}', '{owner,admin,manager}', '{owner,admin}'),
  ('books','budget', '{owner,admin,manager}', '{owner,admin}', '{owner,admin}'),
  ('books','taxrate', '{owner,admin,manager}', '{owner,admin,manager}', '{owner,admin}'),
  ('books','employee', '{owner,admin}', '{owner,admin}', '{owner}'),
  ('books','payband', '{owner,admin}', '{owner,admin}', '{owner}'),
  ('books','timesheet', '{owner,admin}', '{owner,admin}', '{owner,admin}'),
  ('books','payrun', '{owner,admin,manager}', '{owner,admin}', '{owner}'),
  ('books','item', '{owner,admin,manager,member}', '{owner,admin,manager}', '{owner,admin}'),
  ('books','supplier', '{owner,admin,manager}', '{owner,admin,manager}', '{owner,admin}')
on conflict (product, kind) do update set read_roles = excluded.read_roles, write_roles = excluded.write_roles, remove_roles = excluded.remove_roles;
