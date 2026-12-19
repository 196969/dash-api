-- 031 · HOT Leads behind the firm's sign-in (Chair's ruling, 19 Dec 2026, 12:38 PM ET: "Do your recommendation").
-- The market pages and their data files leave the public site. Each file's full text is kept here, in hl_vault, and the public
-- site keeps only a small stand-in that signs the reader in and reads the file from this table. Row-level security decides who
-- reads: an active owner, admin, manager or member of DashRite Advisory LLC in dash_members. Today that is the Chair alone; he
-- adds anyone else in Dash CRM. Nobody writes from a browser: only the service role writes, through dash-api, after GitHub proves
-- the upload comes from the private HOT Leads repository (an OIDC token, so no key is handed to anyone). Re-runnable. Nothing is
-- sent to anyone.

create table if not exists public.hl_vault (
  path text primary key check (path ~ '^[A-Za-z0-9._-]+$' and length(path) <= 120),
  body text not null,
  enc text not null default 'utf8' check (enc in ('utf8', 'base64')),
  sha text not null check (sha ~ '^[0-9a-f]{64}$'),
  bytes int not null check (bytes >= 0),
  commit_sha text,
  updated_at timestamptz not null default now()
);
alter table public.hl_vault enable row level security;

-- who may read: an active owner, admin, manager or member of DashRite Advisory LLC (by user id, or by the signed-in email)
create or replace function public.hl_vault_reader() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.dash_members m
    where m.company = '6b32e3a3-7f0c-43ab-a2eb-1495bbd21815'::uuid
      and m.active
      and m.role in ('owner', 'admin', 'manager', 'member')
      and (m.user_id = auth.uid() or m.email = lower(coalesce(auth.jwt() ->> 'email', '')))
  )
$$;
revoke all on function public.hl_vault_reader() from public;
grant execute on function public.hl_vault_reader() to authenticated;

drop policy if exists hl_vault_read on public.hl_vault;
create policy hl_vault_read on public.hl_vault for select to authenticated using (public.hl_vault_reader());
revoke all on public.hl_vault from anon, authenticated;
grant select on public.hl_vault to authenticated;

-- the stand-in asks first whether this reader may read at all, so it can say so plainly instead of showing an empty page
create or replace function public.hl_vault_me() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('reader', public.hl_vault_reader(), 'files', (select count(*) from public.hl_vault),
                            'updated', (select max(updated_at) from public.hl_vault))
$$;
revoke all on function public.hl_vault_me() from public;
grant execute on function public.hl_vault_me() to authenticated;

-- result: the table, the policy and who reads today
select 'hl_vault ready' as step,
       (select count(*) from public.hl_vault) as files_now,
       (select string_agg(m.email || ' (' || m.role || ')', ', ') from public.dash_members m
         where m.company = '6b32e3a3-7f0c-43ab-a2eb-1495bbd21815'::uuid and m.active and m.role in ('owner','admin','manager','member')) as readers;
