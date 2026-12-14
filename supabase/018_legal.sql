-- Item 590 · Dash Legal on Dash Core (13 Dec 2026). Item 596: Transactions moved to Dash Growth (021_growth_and_gaps.sql). Runs after 014_dash_items.sql. Re-runnable.
-- Roles: owner; admin is the legal admin; manager is an approver; member a contributor; guest is outside counsel, who reads only what is shared with their email. Not legal advice.
-- Who may read, write and remove each kind; dash_items (014) enforces it for every record.
set client_min_messages = warning;
insert into public.dash_kind_rules(product, kind, read_roles, write_roles, remove_roles) values
  ('legal','contract', '{owner,admin,manager,member,guest}', '{owner,admin,manager,member}', '{owner,admin}'),
  ('legal','template', '{owner,admin,manager,member}', '{owner,admin}', '{owner,admin}'),
  ('legal','clause', '{owner,admin,manager,member}', '{owner,admin}', '{owner,admin}'),
  ('legal','approval', '{owner,admin,manager,member}', '{owner,admin,manager}', '{owner,admin}'),
  ('legal','signature', '{owner,admin,manager,member,guest}', '{owner,admin,manager,member,guest}', '{owner,admin}'),
  ('legal','obligation', '{owner,admin,manager,member}', '{owner,admin,manager,member}', '{owner,admin}'),
  ('legal','compliance', '{owner,admin,manager,member}', '{owner,admin,manager}', '{owner,admin}')
on conflict (product, kind) do update set read_roles = excluded.read_roles, write_roles = excluded.write_roles, remove_roles = excluded.remove_roles;
