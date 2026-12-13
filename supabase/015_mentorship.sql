-- Item 587 · Dash Mentorship on Dash Core (13 Dec 2026). Runs after 014_dash_items.sql. Re-runnable.
-- Roles: owner is the Chair (Chief Executive Member), admin an Executive Mentor, manager a mentor, member a member. Invitation only; no price is kept here (prices live in Dash House).
-- Who may read, write and remove each kind; dash_items (014) enforces it for every record.
set client_min_messages = warning;
insert into public.dash_kind_rules(product, kind, read_roles, write_roles, remove_roles) values
  ('mentor','seat', '{owner,admin,manager,member}', '{owner,admin}', '{owner}'),
  ('mentor','mentor', '{owner,admin,manager,member}', '{owner,admin}', '{owner}'),
  ('mentor','candidate', '{owner,admin}', '{owner,admin}', '{owner,admin}'),
  ('mentor','mmember', '{owner,admin,manager}', '{owner,admin}', '{owner}'),
  ('mentor','pairing', '{owner,admin,manager}', '{owner,admin}', '{owner}'),
  ('mentor','session', '{owner,admin,manager,member}', '{owner,admin,manager}', '{owner,admin}'),
  ('mentor','post', '{owner,admin,manager}', '{owner,admin,manager}', '{owner,admin}'),
  ('mentor','event', '{owner,admin,manager,member}', '{owner,admin}', '{owner}'),
  ('mentor','registration', '{owner,admin}', '{owner,admin}', '{owner,admin}'),
  ('mentor','certificate', '{owner,admin,manager}', '{owner}', '{owner}'),
  ('mentor','feature', '{owner,admin}', '{owner,admin}', '{owner}'),
  ('mentor','decision', '{owner,admin,manager}', '{owner,admin}', '{owner}'),
  ('mentor','mirror', '{owner,admin}', '{owner,admin}', '{owner}')
on conflict (product, kind) do update set read_roles = excluded.read_roles, write_roles = excluded.write_roles, remove_roles = excluded.remove_roles;
