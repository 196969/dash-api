-- Item 645 · My account across the Dash apps (20 Dec 2026). The Chair: "go through every single setting ... look at all the profile settings".
-- A person may change the name others see on their own membership, in every company they belong to, and nothing else: their role and
-- access still change only through dash_set_member, by an owner or admin, never by themselves. Each change is written to the audit trail.
-- Safe to run more than once.
create or replace function public.dash_set_my_name(person_name text) returns int
language plpgsql volatile security definer set search_path = public as $$
declare nm text := nullif(btrim(coalesce(person_name, '')), ''); n int := 0; r record;
begin
  if public.core_me() = '' then raise exception 'Sign in first'; end if;
  if nm is null then raise exception 'Enter your name'; end if;
  if length(nm) > 80 then raise exception 'Keep your name to 80 characters'; end if;
  for r in select company from public.dash_members where email = public.core_me() and active and coalesce(name, '') <> nm loop
    update public.dash_members set name = nm where company = r.company and email = public.core_me();
    insert into public.dash_audit(company, who, what) values (r.company, public.core_me(), public.core_me() || ' changed their own name to ' || nm);
    n := n + 1;
  end loop;
  return n;
end $$;
revoke all on function public.dash_set_my_name(text) from public, anon;
grant execute on function public.dash_set_my_name(text) to authenticated;

-- Check after running: the function is there for signed-in people only.
select p.proname, has_function_privilege('authenticated', p.oid, 'execute') as signed_in, has_function_privilege('anon', p.oid, 'execute') as anonymous
  from pg_proc p where p.proname = 'dash_set_my_name';
