-- DashRite Dash self-serve: the Supabase schema. Run once in the Supabase SQL editor of the new project.
-- Each customer sees and writes only their own rows (row-level security). A standalone's records can be saved
-- to the cloud only while the customer holds an active subscription that covers it; bundles cover their members.
-- Subscriptions are written only by dash-api's Stripe webhook, using the service-role key, never by a browser.

create table if not exists public.subscriptions (
  stripe_subscription_id text primary key,
  stripe_customer_id     text,
  user_id                uuid not null references auth.users (id) on delete cascade,
  product                text not null,
  status                 text not null,
  current_period_end     timestamptz,
  updated_at             timestamptz not null default now()
);
create index if not exists subscriptions_user on public.subscriptions (user_id);

create table if not exists public.bundle_members (
  bundle text not null,
  app    text not null,
  primary key (bundle, app)
);
insert into public.bundle_members (bundle, app) values
  ('essentials','books'),('essentials','command'),('essentials','portal'),
  ('professional','books'),('professional','command'),('professional','portal'),('professional','growth'),('professional','people'),
  ('professional','projects'),('professional','learn'),('professional','legal'),('professional','connectors'),
  ('rite','books'),('rite','command'),('rite','growth'),('rite','projects'),('rite','people'),('rite','learn'),
  ('rite','portal'),('rite','legal'),('rite','acquisitions'),('rite','connectors')
on conflict do nothing;

create table if not exists public.records (
  user_id    uuid not null default auth.uid() references auth.users (id) on delete cascade,
  app        text not null check (app in ('books','command','growth','projects','people','learn','portal','legal','acquisitions','connectors')),
  data       jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  primary key (user_id, app)
);

-- True when the signed-in customer holds an active subscription covering this standalone.
create or replace function public.dash_entitled(p_app text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.subscriptions s
    where s.user_id = auth.uid() and s.status in ('active','trialing')
      and (s.product = p_app or exists (select 1 from public.bundle_members b where b.bundle = s.product and b.app = p_app))
  );
$$;

alter table public.subscriptions  enable row level security;
alter table public.bundle_members enable row level security;
alter table public.records        enable row level security;

drop policy if exists "own subscriptions" on public.subscriptions;
create policy "own subscriptions" on public.subscriptions for select to authenticated using (user_id = auth.uid());

drop policy if exists "bundle list readable" on public.bundle_members;
create policy "bundle list readable" on public.bundle_members for select to authenticated using (true);

drop policy if exists "own records, read" on public.records;
create policy "own records, read" on public.records for select to authenticated using (user_id = auth.uid());
drop policy if exists "own records, add while subscribed" on public.records;
create policy "own records, add while subscribed" on public.records for insert to authenticated with check (user_id = auth.uid() and public.dash_entitled(app));
drop policy if exists "own records, change while subscribed" on public.records;
create policy "own records, change while subscribed" on public.records for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid() and public.dash_entitled(app));
drop policy if exists "own records, delete" on public.records;
create policy "own records, delete" on public.records for delete to authenticated using (user_id = auth.uid());
