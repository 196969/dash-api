-- Item 596 · Dash Growth, the eighth Dash family product, and the gap records the Founders 72 review asked for (13 Dec 2026, the
-- Chair's ruling of 8:01 PM). Runs after 020_ascend_v6.sql, in the Supabase SQL editor. Re-runnable.
-- 1. Dash Growth joins Dash Core: the product lists accept 'growth', a new company's owner may start a 14-day trial of it, and the
--    sign-up gate lets its owners and invited members in, exactly as for the other products.
-- 2. Who may read, write and remove each Dash Growth kind (target accounts, prospects, cadences, touches, markets, campaigns, content,
--    networking, referrals) and Acquisitions and exits (moved from Dash Legal's Transactions: transactions, data room, buyer questions,
--    confidentiality, 100-day integration).
-- 3. The gap kinds: Dash Legal (entities, resolutions, trademarks and IP, disputes and claims, insurance, privacy requests), Dash CRM
--    (service cases), Dash Books (fixed assets, expense claims), Dash Client Portal (client approvals, meeting requests), Dash Learning
--    and Development (live sessions, the skills matrix), Dash Mentorship (measured goals, session feedback).
-- Nothing is deleted here. Dash Legal's five Transactions kinds were taken out of 018_legal.sql before it ran live; if 018 already ran,
-- those five rule rows stay and match no screen in Dash Legal (the Chair may remove them; the SQL is in the Item 596 build record).
set client_min_messages = warning;

alter table public.dash_entitlements drop constraint if exists dash_entitlements_product_check;
alter table public.dash_entitlements add constraint dash_entitlements_product_check check (product in ('crm','growth','ascend','books','legal','portal','learn','mentor'));
alter table public.dash_kind_rules drop constraint if exists dash_kind_rules_product_check;
alter table public.dash_kind_rules add constraint dash_kind_rules_product_check check (product in ('crm','growth','ascend','books','legal','portal','learn','mentor'));

create or replace function public.dash_start_trial(company_name text, p text) returns uuid
language plpgsql volatile security definer set search_path = public as $$
declare me text := public.core_me(); c uuid; n int;
begin
  if auth.uid() is null or me = '' then raise exception 'Sign in first'; end if;
  if p not in ('crm','growth','ascend','books','legal','portal','learn') then raise exception 'This product has no self-serve trial'; end if;
  if company_name is null or length(btrim(company_name)) not between 1 and 120 then raise exception 'Give the company a name (1 to 120 characters)'; end if;
  select count(*) into n from public.dash_members m join public.dash_companies x on x.id = m.company
   where m.email = me and m.role = 'owner' and x.created_at > now() - interval '1 day';
  if n >= 3 and not public.core_is_operator() then raise exception 'Three new companies a day at most; write to TEdick@dashriteadvisory.com for more'; end if;
  insert into public.dash_companies(name, created_by) values (btrim(company_name), auth.uid()) returning id into c;
  insert into public.dash_members(company, email, user_id, role) values (c, me, auth.uid(), 'owner');
  insert into public.dash_entitlements(company, product, tier, status, trial_ends) values (c, p, 'growth', 'trial', current_date + 14);
  insert into public.dash_audit(company, who, what) values (c, me, 'Company created; 14-day ' || p || ' trial started');
  return c;
end $$;

create or replace function public.dash_add_trial(c uuid, p text) returns void
language plpgsql volatile security definer set search_path = public as $$
begin
  if public.core_role(c) not in ('owner','admin') then raise exception 'Only the owner or an admin can add a product'; end if;
  if p not in ('crm','growth','ascend','books','legal','portal','learn') then raise exception 'This product has no self-serve trial'; end if;
  if exists (select 1 from public.dash_entitlements where company = c and product = p) then raise exception 'This company already has or had this product'; end if;
  insert into public.dash_entitlements(company, product, tier, status, trial_ends) values (c, p, 'growth', 'trial', current_date + 14);
  insert into public.dash_audit(company, who, what) values (c, public.core_me(), '14-day ' || p || ' trial started');
end $$;

create or replace function public.dash_before_user_created(event jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare em text := lower(coalesce(event->'user'->>'email', ''));
        app text := coalesce(event->'user'->'user_metadata'->>'app', '');
        provider text := coalesce(event->'user'->'app_metadata'->>'provider', '');
        verified boolean := lower(coalesce(event->'user'->'user_metadata'->>'email_verified', '')) = 'true'
                            or coalesce(event->'user'->>'email_confirmed_at', '') <> '';
        trial text := coalesce(event->'user'->'user_metadata'->>'trial', '');
begin
  -- Dash Publishing's branch (009_publishing_signup.sql), kept word for word.
  if app = 'publishing' then
    if exists (select 1 from public.pub_operators o where o.email = em)
       or exists (select 1 from public.pub_people p where p.email = em and p.active) then
      return '{}'::jsonb;
    end if;
    return jsonb_build_object('error', jsonb_build_object('http_code', 403,
      'message', 'This email is not on a Dash Publishing house list. Ask the house owner to add you.'));
  end if;
  -- Microsoft: the email must be one Microsoft vouches for.
  if provider = 'azure' and not verified then
    return jsonb_build_object('error', jsonb_build_object('http_code', 403,
      'message', 'Microsoft did not confirm this email address. Use "Email me a sign-in link" instead.'));
  end if;
  -- Dash Ascend: email links marked app = ascend, and every Microsoft sign-in (only Ascend offers Microsoft).
  if app = 'ascend' or provider = 'azure' then
    if exists (select 1 from public.ascend_operators o where o.email = em)
       or exists (select 1 from public.ascend_people p where p.email = em and p.active) then
      return '{}'::jsonb;
    end if;
    return jsonb_build_object('error', jsonb_build_object('http_code', 403,
      'message', 'This email is not on a Dash Ascend company list. Ask your company admin to add you.'));
  end if;
  -- Dash Core (Item 585): the customer products. A new company's owner may start a trial; everyone else is invited.
  if app in ('crm','growth','books','legal','portal','learn','mentor') then
    if exists (select 1 from public.dash_operators o where o.email = em)
       or exists (select 1 from public.dash_members m where m.email = em and m.active) then
      return '{}'::jsonb;
    end if;
    if trial = 'start' and app <> 'mentor' then
      return '{}'::jsonb;
    end if;
    return jsonb_build_object('error', jsonb_build_object('http_code', 403,
      'message', case when app = 'mentor' then 'Dash Mentorship is by invitation. Ask the Chair to add you.'
                      else 'This email is not on a Dash company list. Start a free trial, or ask your company owner to add you.' end));
  end if;
  return '{}'::jsonb;
end $$;
revoke execute on function public.dash_before_user_created(jsonb) from anon, authenticated, public;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'supabase_auth_admin') then
    execute 'grant execute on function public.dash_before_user_created(jsonb) to supabase_auth_admin';
  end if;
end $$;

create or replace function public.dash_operator_grant(c uuid, p text, t text, s text) returns void
language plpgsql volatile security definer set search_path = public as $$
begin
  if not public.core_is_operator() then raise exception 'DashRite operators only'; end if;
  if p not in ('crm','growth','ascend','books','legal','portal','learn','mentor') or t not in ('starter','growth','pro') or s not in ('trial','active','lapsed','cancelled') then raise exception 'Unknown product, tier or status'; end if;
  insert into public.dash_entitlements(company, product, tier, status, trial_ends) values (c, p, t, s, case when s = 'trial' then current_date + 14 end)
  on conflict (company, product) do update set tier = excluded.tier, status = excluded.status, trial_ends = excluded.trial_ends, updated_at = now();
  insert into public.dash_audit(company, who, what) values (c, public.core_me(), 'DashRite set ' || p || ' to ' || t || ' ' || s);
end $$;

insert into public.dash_kind_rules(product, kind, read_roles, write_roles, remove_roles) values
  ('growth','account', '{owner,admin,manager,member}', '{owner,admin,manager,member}', '{owner,admin}'),
  ('growth','prospect', '{owner,admin,manager,member}', '{owner,admin,manager,member}', '{owner,admin}'),
  ('growth','sequence', '{owner,admin,manager,member}', '{owner,admin,manager}', '{owner,admin}'),
  ('growth','touch', '{owner,admin,manager,member}', '{owner,admin,manager,member}', '{owner,admin}'),
  ('growth','market', '{owner,admin,manager,member}', '{owner,admin,manager}', '{owner,admin}'),
  ('growth','campaign', '{owner,admin,manager,member}', '{owner,admin,manager}', '{owner,admin}'),
  ('growth','content', '{owner,admin,manager,member}', '{owner,admin,manager,member}', '{owner,admin}'),
  ('growth','event', '{owner,admin,manager,member}', '{owner,admin,manager,member}', '{owner,admin}'),
  ('growth','referral', '{owner,admin,manager,member}', '{owner,admin,manager,member}', '{owner,admin}'),
  ('growth','transaction', '{owner,admin,manager}', '{owner,admin}', '{owner}'),
  ('growth','dataroom', '{owner,admin,manager,guest}', '{owner,admin,manager}', '{owner,admin}'),
  ('growth','question', '{owner,admin,manager,guest}', '{owner,admin,manager,guest}', '{owner,admin}'),
  ('growth','nda', '{owner,admin,manager}', '{owner,admin,manager}', '{owner,admin}'),
  ('growth','integration', '{owner,admin,manager}', '{owner,admin,manager}', '{owner,admin}'),
  ('legal','entity', '{owner,admin,manager,member}', '{owner,admin}', '{owner}'),
  ('legal','resolution', '{owner,admin,manager}', '{owner,admin}', '{owner}'),
  ('legal','ip', '{owner,admin,manager,member}', '{owner,admin,manager}', '{owner,admin}'),
  ('legal','matter', '{owner,admin,manager}', '{owner,admin,manager}', '{owner,admin}'),
  ('legal','insurance', '{owner,admin,manager,member}', '{owner,admin}', '{owner,admin}'),
  ('legal','privacy', '{owner,admin,manager}', '{owner,admin,manager}', '{owner,admin}'),
  ('crm','case', '{owner,admin,manager,member}', '{owner,admin,manager,member}', '{owner,admin}'),
  ('books','asset', '{owner,admin,manager}', '{owner,admin,manager}', '{owner,admin}'),
  ('books','claim', '{owner,admin,manager,member}', '{owner,admin,manager,member}', '{owner,admin}'),
  ('portal','papproval', '{owner,admin,manager,member,guest}', '{owner,admin,manager,member,guest}', '{owner,admin}'),
  ('portal','meeting', '{owner,admin,manager,member,guest}', '{owner,admin,manager,member,guest}', '{owner,admin}'),
  ('learn','lclass', '{owner,admin,manager,member}', '{owner,admin,manager}', '{owner,admin}'),
  ('learn','skill', '{owner,admin,manager,member}', '{owner,admin,manager}', '{owner,admin}'),
  ('mentor','mgoal', '{owner,admin,manager,member}', '{owner,admin,manager}', '{owner,admin}'),
  ('mentor','mfeedback', '{owner,admin,manager,member}', '{owner,admin,manager,member}', '{owner,admin}')
on conflict (product, kind) do update set read_roles = excluded.read_roles, write_roles = excluded.write_roles, remove_roles = excluded.remove_roles;
