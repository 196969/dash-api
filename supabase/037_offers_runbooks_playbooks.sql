-- Item 649 · 20 Dec 2026 · offers, revenue follow-ups, repeat-job runbooks and playbook paths in the Dash family apps.
--   Dash Growth:     offer    (the offer ladder: free, low, mid, high, enterprise and licensing) — everyone reads; owner, admin, manager write.
--                    revfu    (revenue follow-ups: drafted and sent dates; Dash never sends) — everyone reads and writes; owner, admin remove.
--   Dash Learning and Development: runbook (repeat jobs in eight steps) and pbpath (playbook paths: run, hand on, sell) — everyone reads; owner, admin, manager write.
--   Dash Mentorship: pbpath — the same rules.
-- Rules only: nothing else changes. Re-runnable. Run once in the Supabase SQL editor; nothing else is needed.

insert into public.dash_kind_rules(product, kind, read_roles, write_roles, remove_roles) values
  ('growth','offer',   '{owner,admin,manager,member}', '{owner,admin,manager}',        '{owner,admin}'),
  ('growth','revfu',   '{owner,admin,manager,member}', '{owner,admin,manager,member}', '{owner,admin}'),
  ('learn','runbook',  '{owner,admin,manager,member}', '{owner,admin,manager}',        '{owner,admin}'),
  ('learn','pbpath',   '{owner,admin,manager,member}', '{owner,admin,manager}',        '{owner,admin}'),
  ('mentor','pbpath',  '{owner,admin,manager,member}', '{owner,admin,manager}',        '{owner,admin}')
on conflict (product, kind) do update set read_roles = excluded.read_roles, write_roles = excluded.write_roles, remove_roles = excluded.remove_roles;

select count(*) as item_649_rules from public.dash_kind_rules
 where (product, kind) in (('growth','offer'),('growth','revfu'),('learn','runbook'),('learn','pbpath'),('mentor','pbpath'));
