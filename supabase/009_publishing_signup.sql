-- Item 576 · Dash Publishing on the Standalone Standard (part 10, invite-only sign-up), 13 Dec 2026. Runs after 008_ascend_v4.sql.
-- The Before User Created hook (dash_before_user_created, 007) now also answers for Dash Publishing: a sign-up the page marks with
-- user_metadata.app = 'publishing' is created only for the operator or a person a house owner has added. Dash Ascend's branch is
-- unchanged, word for word; every other sign-up passes as before.
create or replace function public.dash_before_user_created(event jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare em text := lower(coalesce(event->'user'->>'email', '')); app text := coalesce(event->'user'->'user_metadata'->>'app', '');
begin
  if app = 'ascend' then
    if exists (select 1 from public.ascend_operators o where o.email = em)
       or exists (select 1 from public.ascend_people p where p.email = em and p.active) then
      return '{}'::jsonb;
    end if;
    return jsonb_build_object('error', jsonb_build_object('http_code', 403,
      'message', 'This email is not on a Dash Ascend company list. Ask your company admin to add you.'));
  end if;
  if app = 'publishing' then
    if exists (select 1 from public.pub_operators o where o.email = em)
       or exists (select 1 from public.pub_people p where p.email = em and p.active) then
      return '{}'::jsonb;
    end if;
    return jsonb_build_object('error', jsonb_build_object('http_code', 403,
      'message', 'This email is not on a Dash Publishing house list. Ask the house owner to add you.'));
  end if;
  return '{}'::jsonb;
end $$;
revoke execute on function public.dash_before_user_created(jsonb) from anon, authenticated, public;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'supabase_auth_admin') then
    execute 'grant execute on function public.dash_before_user_created(jsonb) to supabase_auth_admin';
  end if;
end $$;
