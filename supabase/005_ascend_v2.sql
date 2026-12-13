-- Item 575 · Dash Ascend, world-class pass (13 Dec 2026). Runs after 004_ascend.sql, in the Supabase SQL editor.
-- 1. Each person edits their own name, title and location (never their access, manager or email).
-- 2. A company admin renames the company and decides DashRite support access; only DashRite changes the package or pauses it.

create or replace function public.ascend_update_profile(p_company uuid, p_name text, p_title text, p_location text) returns boolean
language plpgsql security definer set search_path = public as $$
declare me uuid;
begin
  me := public.ascend_me(p_company);
  if me is null then raise exception 'You are not a person in this company'; end if;
  if p_name is null or length(trim(p_name)) = 0 or length(p_name) > 200 then raise exception 'Your name is needed'; end if;
  update public.ascend_people set name = trim(p_name), title = nullif(trim(coalesce(p_title, '')), ''), location = nullif(trim(coalesce(p_location, '')), '')
  where id = me;
  return true;
end $$;
revoke execute on function public.ascend_update_profile(uuid, text, text, text) from anon, public;
grant execute on function public.ascend_update_profile(uuid, text, text, text) to authenticated;

create or replace function public.ascend_company_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if (new.package is distinct from old.package or new.active is distinct from old.active or new.created_by is distinct from old.created_by)
     and not public.ascend_is_operator() then
    raise exception 'The package and pause are set by DashRite';
  end if;
  if length(trim(new.name)) = 0 then raise exception 'The company needs a name'; end if;
  new.name := trim(new.name);
  return new;
end $$;
drop trigger if exists ascend_company_guard on public.ascend_companies;
create trigger ascend_company_guard before update on public.ascend_companies for each row execute function public.ascend_company_guard();
