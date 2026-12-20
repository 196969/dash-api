-- Item 646 · Files on records (the Chair's ruling, 20 Dec 2026). A private storage bucket, dash-files, holds files attached to Dash Core
-- records: <company>/<product>/<kind>/<record id>/<file>. Who may read, add and remove a file follows the record kind's own rules in
-- dash_kind_rules, through core_can, so a file is never wider than its record. 10 MB a file. Safe to run more than once.
insert into storage.buckets (id, name, public, file_size_limit)
values ('dash-files', 'dash-files', false, 10485760)
on conflict (id) do update set public = false, file_size_limit = 10485760;

create or replace function public.dash_file_can(path text, what text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare c uuid; p text := split_part(path, '/', 2); k text := split_part(path, '/', 3); r text := split_part(path, '/', 4);
begin
  begin c := split_part(path, '/', 1)::uuid; exception when others then return false; end;
  if p = '' or k = '' or r = '' or split_part(path, '/', 5) = '' then return false; end if;
  return public.core_can(c, p, k, what);
end $$;
revoke all on function public.dash_file_can(text, text) from public, anon;
grant execute on function public.dash_file_can(text, text) to authenticated;

drop policy if exists dash_files_read on storage.objects;
create policy dash_files_read on storage.objects for select to authenticated using (bucket_id = 'dash-files' and public.dash_file_can(name, 'read'));
drop policy if exists dash_files_add on storage.objects;
create policy dash_files_add on storage.objects for insert to authenticated with check (bucket_id = 'dash-files' and public.dash_file_can(name, 'write'));
drop policy if exists dash_files_remove on storage.objects;
create policy dash_files_remove on storage.objects for delete to authenticated using (bucket_id = 'dash-files' and public.dash_file_can(name, 'remove'));

-- Check after running: the bucket is private with its 10 MB limit, and the three rules are in place.
select b.id, b.public, b.file_size_limit, (select count(*) from pg_policies where schemaname = 'storage' and tablename = 'objects' and policyname like 'dash_files_%') as rules
  from storage.buckets b where b.id = 'dash-files';
