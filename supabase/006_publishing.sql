-- Item 576 · Dash Publishing, the standalone software (13 Dec 2026). Runs after schema.sql and 002 to 005, in the Supabase SQL
-- editor of the same project. Chair ruling 13 Dec 2026: Dash Publishing LLC stays outside the Dash House (Rulebook MB19) and gets its
-- own standalone in the Dash family, built the way Dash Ascend was (app-publishing.html): its own sign-in, its own records, nothing
-- shared with DashRite's firm book. When the LLC moves to a project of its own, these tables move with it unchanged.
--
-- Who is who:
--   operator  the person who sets up a publishing house (an email in pub_operators) and becomes its first owner.
--   owner     runs the house: every title, every royalty and cost, the people, the rights.
--   staff     editors and marketers: titles, launch tasks, readers and rights. Never a royalty or a cost.
--   author    their own titles, the launch tasks and rights of those titles, and the royalty lines of those titles. Nothing else.
-- Row-level security decides who sees what; the browser never decides access on its own. Sign-in is by emailed link (Supabase Auth).

create extension if not exists pgcrypto;

-- ---------------------------------------------------------------- tables
create table if not exists public.pub_operators (
  email text primary key check (email = lower(email))
);
insert into public.pub_operators (email) values ('tedick@dashriteadvisory.com') on conflict do nothing;   -- the Chair's work address (Chair ruling, 13 Dec 2026)

create table if not exists public.pub_houses (
  id          uuid primary key default gen_random_uuid(),
  name        text not null check (length(name) between 1 and 200),      -- e.g. Dash Publishing LLC
  imprint     text,                                                         -- e.g. Dash Publishing
  state       text,                                                         -- state of formation, once filed
  ein_on_file boolean not null default false,                               -- whether the EIN is on file; the number itself is never stored here
  active      boolean not null default true,
  created_by  uuid default auth.uid(),
  created_at  timestamptz not null default now()
);

create table if not exists public.pub_people (
  id          uuid primary key default gen_random_uuid(),
  house_id    uuid not null references public.pub_houses (id) on delete cascade,
  user_id     uuid references auth.users (id) on delete set null,          -- set only by pub_claim(), when that person signs in
  email       text not null check (email = lower(email) and email like '%_@_%'),
  name        text not null check (length(name) between 1 and 200),
  role        text not null default 'author' check (role in ('owner','staff','author')),
  active      boolean not null default true,
  created_at  timestamptz not null default now(),
  unique (house_id, email)
);
create index if not exists pub_people_user on public.pub_people (user_id);

-- Every record is one row: a title, a royalty line (sale), a cost, a launch task, a reader, a right.
-- A sale, a task and a right belong to a title; a cost may belong to a title or to the house.
create table if not exists public.pub_items (
  id          uuid primary key default gen_random_uuid(),
  house_id    uuid not null references public.pub_houses (id) on delete cascade,
  kind        text not null check (kind in ('title','sale','cost','task','reader','right')),
  title_id    uuid references public.pub_items (id) on delete cascade,
  author_id   uuid references public.pub_people (id) on delete set null,   -- a title's author (a person in the house); null on other kinds
  entered_by  uuid not null references public.pub_people (id) on delete cascade,
  data        jsonb not null default '{}'::jsonb,
  version     integer not null default 1,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  check ((kind = 'title' and title_id is null) or (kind in ('sale','task','right') and title_id is not null) or kind in ('cost','reader')),
  check (kind = 'title' or author_id is null)
);
create index if not exists pub_items_house on public.pub_items (house_id, kind);
create index if not exists pub_items_title on public.pub_items (title_id);

create table if not exists public.pub_log (
  id        bigserial primary key,
  house_id  uuid not null,                     -- no foreign key: the trail outlives a removed house
  at        timestamptz not null default now(),
  user_id   uuid default auth.uid(),
  action    text not null,
  what      text,
  record_id uuid,
  detail    jsonb
);
create index if not exists pub_log_house on public.pub_log (house_id, at desc);

-- ---------------------------------------------------------------- who is the caller
create or replace function public.pub_email() returns text
language sql stable as $$ select lower(coalesce(auth.jwt() ->> 'email', '')) $$;

create or replace function public.pub_is_operator() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.pub_operators o where o.email = public.pub_email() and o.email <> '');
$$;

create or replace function public.pub_me(p_house uuid) returns uuid
language sql stable security definer set search_path = public as $$
  select p.id from public.pub_people p where p.house_id = p_house and p.user_id = auth.uid() and p.active and auth.uid() is not null limit 1;
$$;

create or replace function public.pub_role(p_house uuid) returns text
language sql stable security definer set search_path = public as $$
  select p.role from public.pub_people p where p.house_id = p_house and p.user_id = auth.uid() and p.active and auth.uid() is not null limit 1;
$$;

-- The author of a title. Called from the policies below, which cannot read pub_items themselves.
create or replace function public.pub_author_of(p_title uuid) returns uuid
language sql stable security definer set search_path = public as $$
  select t.author_id from public.pub_items t where t.id = p_title and t.kind = 'title';
$$;

-- ---------------------------------------------------------------- guards
create or replace function public.pub_people_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare owners int;
begin
  if tg_op in ('INSERT','UPDATE') then
    new.email := lower(trim(new.email));
    if tg_op = 'UPDATE' and new.house_id <> old.house_id then raise exception 'A person cannot move to another house'; end if;
    if (tg_op = 'INSERT' and new.user_id is not null or tg_op = 'UPDATE' and new.user_id is distinct from old.user_id)
       and coalesce(current_setting('pub.claim', true), '') <> 'on' then
      raise exception 'A sign-in is linked only when that person signs in';
    end if;
  end if;
  if tg_op = 'DELETE' or (tg_op = 'UPDATE' and old.role = 'owner' and old.active and (new.role <> 'owner' or not new.active)) then
    if old.role = 'owner' and old.active then
      select count(*) into owners from public.pub_people where house_id = old.house_id and role = 'owner' and active and id <> old.id;
      if owners = 0 and exists (select 1 from public.pub_houses where id = old.house_id) then raise exception 'A house keeps at least one owner'; end if;
    end if;
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end $$;
drop trigger if exists pub_people_guard on public.pub_people;
create trigger pub_people_guard before insert or update or delete on public.pub_people for each row execute function public.pub_people_guard();

-- Records: the one who enters is the caller, a record never moves house or changes kind, title or author by stealth,
-- a figure is a number, and a stale write is refused.
create or replace function public.pub_items_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.kind in ('sale','cost') then
    if jsonb_typeof(new.data->'amount') is distinct from 'number' then raise exception 'A royalty or a cost needs its amount as a number'; end if;
  end if;
  if new.kind = 'sale' then
    if coalesce(new.data->>'period', '') !~ '^[0-9]{4}-[0-9]{2}$' then raise exception 'A royalty line needs its month, YYYY-MM'; end if;
    if jsonb_typeof(new.data->'units') is distinct from 'number' then raise exception 'A royalty line needs its units as a number'; end if;
  end if;
  if new.kind = 'title' and new.data ? 'split' and (jsonb_typeof(new.data->'split') <> 'number' or (new.data->>'split')::numeric not between 0 and 100) then
    raise exception 'An author''s share is a percent from 0 to 100';
  end if;
  if new.title_id is not null and not exists (select 1 from public.pub_items t where t.id = new.title_id and t.kind = 'title' and t.house_id = new.house_id) then
    raise exception 'That title is not in this house';
  end if;
  if new.author_id is not null and not exists (select 1 from public.pub_people p where p.id = new.author_id and p.house_id = new.house_id) then
    raise exception 'That author is not in this house';
  end if;
  if tg_op = 'INSERT' then
    if not exists (select 1 from public.pub_people p where p.id = new.entered_by and p.house_id = new.house_id) then raise exception 'Not a person in this house'; end if;
    new.version := 1; new.created_at := now(); new.updated_at := now();
    return new;
  end if;
  if new.house_id <> old.house_id or new.kind <> old.kind or new.title_id is distinct from old.title_id or new.entered_by <> old.entered_by then
    raise exception 'A record cannot change its house, kind, title or who entered it';
  end if;
  if new.author_id is distinct from old.author_id and public.pub_role(new.house_id) is distinct from 'owner' then
    raise exception 'Only the owner changes a title''s author';
  end if;
  if new.version <> old.version then raise exception 'stale write: someone saved this record after you opened it'; end if;
  new.version := old.version + 1; new.updated_at := now(); new.created_at := old.created_at;
  return new;
end $$;
drop trigger if exists pub_items_guard on public.pub_items;
create trigger pub_items_guard before insert or update on public.pub_items for each row execute function public.pub_items_guard();

create or replace function public.pub_trail() returns trigger
language plpgsql security definer set search_path = public as $$
declare j jsonb;
begin
  if tg_op = 'DELETE' then j := to_jsonb(old); else j := to_jsonb(new); end if;
  insert into public.pub_log (house_id, user_id, action, what, record_id, detail)
  values ((j->>'house_id')::uuid, auth.uid(), lower(tg_op), tg_table_name, (j->>'id')::uuid,
          case when tg_table_name = 'pub_items' then jsonb_build_object('kind', j->'kind')
               else jsonb_build_object('email', j->'email', 'role', j->'role', 'active', j->'active') end);
  return null;
end $$;
drop trigger if exists pub_people_trail on public.pub_people;
create trigger pub_people_trail after insert or update or delete on public.pub_people for each row execute function public.pub_trail();
drop trigger if exists pub_items_trail on public.pub_items;
create trigger pub_items_trail after insert or update or delete on public.pub_items for each row execute function public.pub_trail();

-- ---------------------------------------------------------------- functions the app calls
-- An operator sets up a house and its first owner in one step. When the owner's email is the operator's own, the sign-in is linked at once.
create or replace function public.pub_create_house(p_name text, p_imprint text, p_owner_email text, p_owner_name text) returns uuid
language plpgsql security definer set search_path = public as $$
declare hid uuid; em text := lower(trim(p_owner_email));
begin
  if not public.pub_is_operator() then raise exception 'Only the operator sets up a publishing house'; end if;
  insert into public.pub_houses (name, imprint, created_by) values (p_name, p_imprint, auth.uid()) returning id into hid;
  if em = public.pub_email() and auth.uid() is not null then perform set_config('pub.claim', 'on', true); end if;
  insert into public.pub_people (house_id, email, name, role, user_id)
  values (hid, em, p_owner_name, 'owner', case when em = public.pub_email() then auth.uid() end);
  perform set_config('pub.claim', '', true);
  insert into public.pub_log (house_id, user_id, action, what, detail) values (hid, auth.uid(), 'insert', 'pub_houses', jsonb_build_object('name', p_name));
  return hid;
end $$;

create or replace function public.pub_claim() returns integer
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if auth.uid() is null or public.pub_email() = '' then return 0; end if;
  perform set_config('pub.claim', 'on', true);
  update public.pub_people set user_id = auth.uid() where user_id is null and active and email = public.pub_email();
  get diagnostics n = row_count;
  perform set_config('pub.claim', '', true);
  return n;
end $$;

-- ---------------------------------------------------------------- row-level security
alter table public.pub_operators enable row level security;
alter table public.pub_houses    enable row level security;
alter table public.pub_people    enable row level security;
alter table public.pub_items     enable row level security;
alter table public.pub_log       enable row level security;

drop policy if exists "operators: an operator reads the list" on public.pub_operators;
create policy "operators: an operator reads the list" on public.pub_operators for select to authenticated using (public.pub_is_operator());

drop policy if exists "houses: members and the operator read" on public.pub_houses;
create policy "houses: members and the operator read" on public.pub_houses for select to authenticated
  using (public.pub_me(id) is not null or public.pub_is_operator());
drop policy if exists "houses: the owner changes" on public.pub_houses;
create policy "houses: the owner changes" on public.pub_houses for update to authenticated
  using (public.pub_role(id) = 'owner') with check (public.pub_role(id) = 'owner');

drop policy if exists "people: the house reads its directory" on public.pub_people;
create policy "people: the house reads its directory" on public.pub_people for select to authenticated
  using (public.pub_me(house_id) is not null or user_id = auth.uid());
drop policy if exists "people: the owner adds" on public.pub_people;
create policy "people: the owner adds" on public.pub_people for insert to authenticated with check (public.pub_role(house_id) = 'owner');
drop policy if exists "people: the owner changes" on public.pub_people;
create policy "people: the owner changes" on public.pub_people for update to authenticated
  using (public.pub_role(house_id) = 'owner') with check (public.pub_role(house_id) = 'owner');
drop policy if exists "people: the owner removes" on public.pub_people;
create policy "people: the owner removes" on public.pub_people for delete to authenticated using (public.pub_role(house_id) = 'owner');

-- Reading: the owner reads everything; staff read everything but money; an author reads their own titles, those titles'
-- tasks and rights, and their royalty lines. Costs and the reader list are never an author's.
drop policy if exists "items: who may read" on public.pub_items;
create policy "items: who may read" on public.pub_items for select to authenticated using (
  public.pub_role(house_id) = 'owner'
  or (public.pub_role(house_id) = 'staff' and kind in ('title','task','reader','right'))
  or (public.pub_role(house_id) = 'author' and kind in ('title','task','right','sale')
      and public.pub_me(house_id) is not null
      and (case when kind = 'title' then author_id else public.pub_author_of(title_id) end) = public.pub_me(house_id))
);
-- Writing: the owner writes everything; staff write everything but money; an author writes launch tasks on their own titles.
drop policy if exists "items: who may add" on public.pub_items;
create policy "items: who may add" on public.pub_items for insert to authenticated with check (
  entered_by = public.pub_me(house_id) and (
    public.pub_role(house_id) = 'owner'
    or (public.pub_role(house_id) = 'staff' and kind in ('title','task','reader','right'))
    or (public.pub_role(house_id) = 'author' and kind = 'task'
        and public.pub_author_of(title_id) = public.pub_me(house_id))
  )
);
drop policy if exists "items: who may change" on public.pub_items;
create policy "items: who may change" on public.pub_items for update to authenticated
  using (public.pub_role(house_id) = 'owner' or (public.pub_role(house_id) = 'staff' and kind in ('title','task','reader','right'))
         or (public.pub_role(house_id) = 'author' and kind = 'task' and entered_by = public.pub_me(house_id)))
  with check (public.pub_role(house_id) = 'owner' or (public.pub_role(house_id) = 'staff' and kind in ('title','task','reader','right'))
         or (public.pub_role(house_id) = 'author' and kind = 'task' and entered_by = public.pub_me(house_id)));
drop policy if exists "items: who may remove" on public.pub_items;
create policy "items: who may remove" on public.pub_items for delete to authenticated
  using (public.pub_role(house_id) = 'owner' or (public.pub_role(house_id) = 'staff' and kind in ('title','task','reader','right')));

drop policy if exists "log: the owner reads" on public.pub_log;
create policy "log: the owner reads" on public.pub_log for select to authenticated using (public.pub_role(house_id) = 'owner');

revoke insert, update, delete, truncate on public.pub_log from anon, authenticated;
revoke insert, update, delete, truncate on public.pub_operators from anon, authenticated;
revoke all on public.pub_houses, public.pub_people, public.pub_items, public.pub_log, public.pub_operators from anon;
revoke execute on function public.pub_create_house(text, text, text, text), public.pub_claim() from anon, public;
grant execute on function public.pub_create_house(text, text, text, text), public.pub_claim() to authenticated;
