-- Item 588 · Dash Client Portal on Dash Core (13 Dec 2026). Runs after 014_dash_items.sql. Re-runnable.
-- Roles: owner and admin run the firm's portal, manager and member are firm staff, guest is a client contact, who reads and writes only what is shared with their email.
-- Who may read, write and remove each kind; dash_items (014) enforces it for every record.
set client_min_messages = warning;
insert into public.dash_kind_rules(product, kind, read_roles, write_roles, remove_roles) values
  ('portal','client', '{owner,admin,manager,member}', '{owner,admin,manager,member}', '{owner,admin}'),
  ('portal','message', '{owner,admin,manager,member,guest}', '{owner,admin,manager,member,guest}', '{owner,admin}'),
  ('portal','file', '{owner,admin,manager,member,guest}', '{owner,admin,manager,member}', '{owner,admin,manager}'),
  ('portal','intake', '{owner,admin,manager,member,guest}', '{owner,admin,manager,member,guest}', '{owner,admin}'),
  ('portal','ptask', '{owner,admin,manager,member,guest}', '{owner,admin,manager,member,guest}', '{owner,admin,manager}'),
  ('portal','invoice', '{owner,admin,manager,member,guest}', '{owner,admin}', '{owner,admin}'),
  ('portal','report', '{owner,admin,manager,member,guest}', '{owner,admin,manager}', '{owner,admin}'),
  ('portal','dealview', '{owner,admin,manager,guest}', '{owner,admin}', '{owner,admin}')
on conflict (product, kind) do update set read_roles = excluded.read_roles, write_roles = excluded.write_roles, remove_roles = excluded.remove_roles;
