-- DashRite Dash ERP foundation (draft, 28 Nov 2026). Runs after schema.sql, in the Supabase SQL editor of the same project.
-- It turns Dash from one browser's book into a shared book for a firm: an organisation, its members and their roles,
-- every record the CRM and ERP keep, and an audit trail no one can edit. Row-level security decides who sees what;
-- the browser never decides access on its own.
--
-- Roles, highest first:
--   owner    runs the firm's book; adds and removes members; deletes records; reads the audit trail
--   partner  reads and writes everything; deletes records; reads the audit trail
--   staff    reads and writes everything; cannot delete, cannot manage members
--   client   reads only the records tagged with their own client reference; writes nothing
--   viewer   reads everything; writes nothing

create table if not exists public.organisations (
  id          uuid primary key default gen_random_uuid(),
  name        text not null check (length(name) between 1 and 200),
  created_by  uuid not null default auth.uid() references auth.users (id),
  created_at  timestamptz not null default now()
);

create table if not exists public.org_members (
  org_id      uuid not null references public.organisations (id) on delete cascade,
  user_id     uuid not null references auth.users (id) on delete cascade,
  role        text not null check (role in ('owner','partner','staff','client','viewer')),
  client_ref  text,                                  -- required for role client: which client's records they may read
  added_at    timestamptz not null default now(),
  primary key (org_id, user_id),
  check (role <> 'client' or client_ref is not null)
);
create index if not exists org_members_user on public.org_members (user_id);

-- One table for every kind of record, so the CRM and the ERP modules share one store, one set of rules and one trail.
create table if not exists public.entities (
  org_id      uuid not null references public.organisations (id) on delete cascade,
  id          uuid not null default gen_random_uuid(),
  kind        text not null check (kind ~ '^[a-z][a-z0-9_]{1,40}$'),   -- contact, deal, invoice, bill, vendor, purchase_order, item, budget_line ...
  client_ref  text,                                                     -- set when the record belongs to one client
  data        jsonb not null default '{}'::jsonb,
  version     integer not null default 1,
  created_by  uuid not null default auth.uid() references auth.users (id),
  created_at  timestamptz not null default now(),
  updated_by  uuid default auth.uid() references auth.users (id),
  updated_at  timestamptz not null default now(),
  primary key (org_id, id)
);
create index if not exists entities_kind on public.entities (org_id, kind);
create index if not exists entities_client on public.entities (org_id, client_ref);

-- Append-only. Written only by the trigger below; no policy lets anyone change or remove a row.
create table if not exists public.audit_log (
  id          bigint generated always as identity primary key,
  org_id      uuid not null references public.organisations (id) on delete cascade,
  at          timestamptz not null default now(),
  user_id     uuid,
  action      text not null check (action in ('insert','update','delete','member_add','member_change','member_remove')),
  kind        text,
  entity_id   uuid,
  before      jsonb,
  after       jsonb
);
create index if not exists audit_org_at on public.audit_log (org_id, at desc);

-- The signed-in user's role in an organisation, or null.
create or replace function public.dash_role(p_org uuid) returns text
language sql stable security definer set search_path = public as $$
  select m.role from public.org_members m where m.org_id = p_org and m.user_id = auth.uid();
$$;
create or replace function public.dash_client_ref(p_org uuid) returns text
language sql stable security definer set search_path = public as $$
  select m.client_ref from public.org_members m where m.org_id = p_org and m.user_id = auth.uid();
$$;

-- Whoever creates an organisation becomes its first owner.
create or replace function public.dash_org_created() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.org_members (org_id, user_id, role) values (new.id, new.created_by, 'owner');
  insert into public.audit_log (org_id, user_id, action, after) values (new.id, new.created_by, 'member_add', jsonb_build_object('role','owner'));
  return new;
end $$;
drop trigger if exists org_created on public.organisations;
create trigger org_created after insert on public.organisations for each row execute function public.dash_org_created();

-- Every record change writes the trail, stamps who and when, and bumps the version.
-- An update must carry the version it read; a stale write is refused, so two people cannot overwrite each other unseen.
create or replace function public.dash_entity_audit() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    new.created_by := auth.uid(); new.updated_by := auth.uid(); new.version := 1; new.created_at := now(); new.updated_at := now();
    insert into public.audit_log (org_id, user_id, action, kind, entity_id, after) values (new.org_id, auth.uid(), 'insert', new.kind, new.id, new.data);
    return new;
  elsif tg_op = 'UPDATE' then
    if new.org_id <> old.org_id or new.id <> old.id or new.created_by <> old.created_by then
      raise exception 'a record cannot move between organisations or change its author';
    end if;
    if new.version <> old.version then
      raise exception 'stale write: this record changed since it was read (version % now %)', new.version, old.version using errcode = '40001';
    end if;
    new.version := old.version + 1; new.updated_by := auth.uid(); new.updated_at := now();
    insert into public.audit_log (org_id, user_id, action, kind, entity_id, before, after) values (new.org_id, auth.uid(), 'update', new.kind, new.id, old.data, new.data);
    return new;
  else
    insert into public.audit_log (org_id, user_id, action, kind, entity_id, before) values (old.org_id, auth.uid(), 'delete', old.kind, old.id, old.data);
    return old;
  end if;
end $$;
drop trigger if exists entity_audit_ins on public.entities;
drop trigger if exists entity_audit_upd on public.entities;
drop trigger if exists entity_audit_del on public.entities;
create trigger entity_audit_ins before insert on public.entities for each row execute function public.dash_entity_audit();
create trigger entity_audit_upd before update on public.entities for each row execute function public.dash_entity_audit();
create trigger entity_audit_del after delete on public.entities for each row execute function public.dash_entity_audit();

-- Member changes are trailed too, and the last owner cannot be removed or demoted.
create or replace function public.dash_member_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare owners int;
begin
  if tg_op in ('UPDATE','DELETE') and old.role = 'owner' and (tg_op = 'DELETE' or new.role <> 'owner') then
    select count(*) into owners from public.org_members where org_id = old.org_id and role = 'owner';
    if owners <= 1 then raise exception 'an organisation keeps at least one owner'; end if;
  end if;
  if tg_op = 'INSERT' then
    insert into public.audit_log (org_id, user_id, action, after) values (new.org_id, auth.uid(), 'member_add', jsonb_build_object('user', new.user_id, 'role', new.role));
    return new;
  elsif tg_op = 'UPDATE' then
    insert into public.audit_log (org_id, user_id, action, before, after) values (new.org_id, auth.uid(), 'member_change', jsonb_build_object('role', old.role), jsonb_build_object('user', new.user_id, 'role', new.role));
    return new;
  else
    insert into public.audit_log (org_id, user_id, action, before) values (old.org_id, auth.uid(), 'member_remove', jsonb_build_object('user', old.user_id, 'role', old.role));
    return old;
  end if;
end $$;
drop trigger if exists member_guard_ins on public.org_members;
drop trigger if exists member_guard_upd on public.org_members;
drop trigger if exists member_guard_del on public.org_members;
create trigger member_guard_ins after insert on public.org_members for each row when (pg_trigger_depth() = 0) execute function public.dash_member_guard();
create trigger member_guard_upd before update on public.org_members for each row execute function public.dash_member_guard();
create trigger member_guard_del before delete on public.org_members for each row execute function public.dash_member_guard();

alter table public.organisations enable row level security;
alter table public.org_members   enable row level security;
alter table public.entities      enable row level security;
alter table public.audit_log     enable row level security;

drop policy if exists "orgs: members read" on public.organisations;
create policy "orgs: members read" on public.organisations for select to authenticated using (public.dash_role(id) is not null or created_by = auth.uid());
drop policy if exists "orgs: anyone signed in creates their own" on public.organisations;
create policy "orgs: anyone signed in creates their own" on public.organisations for insert to authenticated with check (created_by = auth.uid());
drop policy if exists "orgs: owner renames" on public.organisations;
create policy "orgs: owner renames" on public.organisations for update to authenticated using (public.dash_role(id) = 'owner') with check (public.dash_role(id) = 'owner');

drop policy if exists "members: firm reads its list" on public.org_members;
create policy "members: firm reads its list" on public.org_members for select to authenticated
  using (user_id = auth.uid() or public.dash_role(org_id) in ('owner','partner','staff','viewer'));
drop policy if exists "members: owner adds" on public.org_members;
create policy "members: owner adds" on public.org_members for insert to authenticated with check (public.dash_role(org_id) = 'owner');
drop policy if exists "members: owner changes" on public.org_members;
create policy "members: owner changes" on public.org_members for update to authenticated using (public.dash_role(org_id) = 'owner') with check (public.dash_role(org_id) = 'owner');
drop policy if exists "members: owner removes" on public.org_members;
create policy "members: owner removes" on public.org_members for delete to authenticated using (public.dash_role(org_id) = 'owner');

drop policy if exists "records: firm reads" on public.entities;
create policy "records: firm reads" on public.entities for select to authenticated
  using (public.dash_role(org_id) in ('owner','partner','staff','viewer')
         or (public.dash_role(org_id) = 'client' and client_ref is not null and client_ref = public.dash_client_ref(org_id)));
drop policy if exists "records: firm adds" on public.entities;
create policy "records: firm adds" on public.entities for insert to authenticated with check (public.dash_role(org_id) in ('owner','partner','staff'));
drop policy if exists "records: firm changes" on public.entities;
create policy "records: firm changes" on public.entities for update to authenticated
  using (public.dash_role(org_id) in ('owner','partner','staff')) with check (public.dash_role(org_id) in ('owner','partner','staff'));
drop policy if exists "records: owner and partner delete" on public.entities;
create policy "records: owner and partner delete" on public.entities for delete to authenticated using (public.dash_role(org_id) in ('owner','partner'));

drop policy if exists "audit: owner and partner read" on public.audit_log;
create policy "audit: owner and partner read" on public.audit_log for select to authenticated using (public.dash_role(org_id) in ('owner','partner'));
-- No insert, update or delete policy on audit_log: only the security-definer triggers write it, and nothing rewrites it.
revoke insert, update, delete, truncate on public.audit_log from anon, authenticated;
