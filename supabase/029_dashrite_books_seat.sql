-- 029 · Item 620 · DashRite Advisory LLC holds Dash Books outright (15 Dec 2026, the Chair's ruling: Dash Books is the
-- books of record, QuickBooks Online its mirror). The firm held Dash Growth and Dash Ascend but no Books seat, so Dash Books
-- showed "Choose a company" with nothing to choose and the QuickBooks mirror had no company to connect to. Re-runnable.
insert into public.dash_entitlements(company, product, tier, status, trial_ends)
values ('6b32e3a3-7f0c-43ab-a2eb-1495bbd21815', 'books', 'pro', 'active', null)
on conflict (company, product) do update set tier = 'pro', status = 'active', trial_ends = null, updated_at = now();
insert into public.dash_audit(company, who, what)
values ('6b32e3a3-7f0c-43ab-a2eb-1495bbd21815', 'tedick@dashriteadvisory.com', 'DashRite set books to pro active (029, Chair ruling 15 Dec 2026)');
select product, tier, status from public.dash_entitlements where company = '6b32e3a3-7f0c-43ab-a2eb-1495bbd21815' order by product;
