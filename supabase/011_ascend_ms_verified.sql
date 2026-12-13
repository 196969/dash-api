-- Item 579b · Dash Ascend: Microsoft sign-ups need a verified email (13 Dec 2026). Runs after 010_ascend_v5.sql. Re-runnable.
-- Microsoft documents that the email claim in a Microsoft token can be set by the admin of any Microsoft tenant, so a list
-- keyed on email must not trust it on its own (the "nOAuth" pattern). The app registration sends the xms_edov claim; Supabase
-- turns it into user_metadata.email_verified. A Microsoft sign-up is created only when that is true (or Supabase has already
-- confirmed the email) and the email is on a company list. Anything else is refused with a pointer to the email link.
-- Dash Publishing's branch is kept word for word.
create or replace function public.dash_before_user_created(event jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare em text := lower(coalesce(event->'user'->>'email', ''));
        app text := coalesce(event->'user'->'user_metadata'->>'app', '');
        provider text := coalesce(event->'user'->'app_metadata'->>'provider', '');
        verified boolean := lower(coalesce(event->'user'->'user_metadata'->>'email_verified', '')) = 'true'
                            or coalesce(event->'user'->>'email_confirmed_at', '') <> '';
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
  return '{}'::jsonb;
end $$;
revoke execute on function public.dash_before_user_created(jsonb) from anon, authenticated, public;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'supabase_auth_admin') then
    execute 'grant execute on function public.dash_before_user_created(jsonb) to supabase_auth_admin';
  end if;
end $$;
