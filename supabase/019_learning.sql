-- Item 591 · Dash Learning and Development on Dash Core (13 Dec 2026). Runs after 014_dash_items.sql. Re-runnable.
-- Roles: owner and admin; manager is an author and team manager; member is a learner. Completions and sign-offs are written by the learner; certificates by the admin.
-- Who may read, write and remove each kind; dash_items (014) enforces it for every record.
set client_min_messages = warning;
insert into public.dash_kind_rules(product, kind, read_roles, write_roles, remove_roles) values
  ('learn','course', '{owner,admin,manager,member}', '{owner,admin,manager}', '{owner,admin}'),
  ('learn','lesson', '{owner,admin,manager,member}', '{owner,admin,manager}', '{owner,admin,manager}'),
  ('learn','quiz', '{owner,admin,manager,member}', '{owner,admin,manager}', '{owner,admin,manager}'),
  ('learn','path', '{owner,admin,manager,member}', '{owner,admin,manager}', '{owner,admin}'),
  ('learn','assignment', '{owner,admin,manager,member}', '{owner,admin,manager}', '{owner,admin,manager}'),
  ('learn','completion', '{owner,admin,manager,member}', '{owner,admin,manager,member}', '{owner,admin}'),
  ('learn','procedure', '{owner,admin,manager,member}', '{owner,admin,manager}', '{owner,admin}'),
  ('learn','signoff', '{owner,admin,manager,member}', '{owner,admin,manager,member}', '{owner,admin}'),
  ('learn','certificate', '{owner,admin,manager,member}', '{owner,admin}', '{owner}')
on conflict (product, kind) do update set read_roles = excluded.read_roles, write_roles = excluded.write_roles, remove_roles = excluded.remove_roles;
