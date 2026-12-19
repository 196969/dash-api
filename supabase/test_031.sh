#!/bin/bash
# HOT Leads vault (031) on a local Postgres 16: only an active firm member reads; anon and strangers read nothing; nobody writes from a browser.
set -u
DB=dash_vault31_test; P="psql -X -q -v ON_ERROR_STOP=0 -d $DB"
dropdb --if-exists $DB 2>/dev/null; createdb $DB
psql -X -q -d $DB <<'SQL' 2>/dev/null
create role anon nologin; create role authenticated nologin;
create schema auth;
create table auth.users (id uuid primary key);
create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
create function auth.jwt() returns jsonb language sql stable as $$ select jsonb_build_object('email', nullif(current_setting('request.jwt.claim.email', true), '')) $$;
grant usage on schema auth to anon, authenticated; grant execute on all functions in schema auth to anon, authenticated;
alter default privileges in schema public grant all on tables to anon, authenticated;
alter default privileges in schema public grant execute on functions to anon, authenticated;
grant usage on schema public to anon, authenticated;
SQL
D=$(dirname "$0")
for f in schema.sql 002_erp_foundation.sql 013_dash_core.sql; do psql -X -q -d $DB -f "$D/$f" >/dev/null 2>&1; done
psql -X -q -d $DB <<'SQL'
insert into public.dash_companies(id,name) values ('6b32e3a3-7f0c-43ab-a2eb-1495bbd21815','DashRite Advisory LLC'),('11111111-1111-1111-1111-111111111111','Other Co') on conflict do nothing;
insert into public.dash_members(company,email,user_id,role) values
 ('6b32e3a3-7f0c-43ab-a2eb-1495bbd21815','tedick@dashriteadvisory.com','00000000-0000-0000-0000-00000000000a','owner'),
 ('6b32e3a3-7f0c-43ab-a2eb-1495bbd21815','guest@x.test','00000000-0000-0000-0000-0000000000b2','guest'),
 ('6b32e3a3-7f0c-43ab-a2eb-1495bbd21815','gone@x.test','00000000-0000-0000-0000-0000000000b3','member'),
 ('11111111-1111-1111-1111-111111111111','other@x.test','00000000-0000-0000-0000-0000000000b4','owner');
update public.dash_members set active=false where email='gone@x.test';
SQL
for n in 1 2; do psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/031_hotleads_vault.sql" >/dev/null || { echo "031 FAILED (run $n)"; exit 1; }; done
psql -X -q -d $DB -c "insert into public.hl_vault(path,body,sha,bytes) values ('florida.html','<tr>Invicta</tr>',repeat('a',64),16)"
pass=0; fail=0
check(){ if [[ "$2" == *"$3"* ]]; then pass=$((pass+1)); echo "PASS  $1"; else fail=$((fail+1)); echo "FAIL  $1  (got: $2 | want: $3)"; fi; }
as(){ $P -t -A -c "begin; set local role authenticated; set local request.jwt.claim.sub = '$1'; set local request.jwt.claim.email = '$2'; $3; commit;" 2>&1 | grep -v '^$' | grep -v '^BEGIN\|^COMMIT' | tail -1; }
anon(){ $P -t -A -c "begin; set local role anon; $1; commit;" 2>&1 | grep -v '^$' | tail -1; }
check "1 the Chair reads the page" "$(as 00000000-0000-0000-0000-00000000000a tedick@dashriteadvisory.com "select body from public.hl_vault where path='florida.html'")" "Invicta"
check "2 a signed-out visitor reads nothing" "$(anon "select count(*) from public.hl_vault")" "denied"
check "3 a member of another company reads nothing" "$(as 00000000-0000-0000-0000-0000000000b4 other@x.test "select count(*) from public.hl_vault")" "0"
check "4 a guest of the firm reads nothing" "$(as 00000000-0000-0000-0000-0000000000b2 guest@x.test "select count(*) from public.hl_vault")" "0"
check "5 a deactivated member reads nothing" "$(as 00000000-0000-0000-0000-0000000000b3 gone@x.test "select count(*) from public.hl_vault")" "0"
check "6 a stranger with no membership reads nothing" "$(as 00000000-0000-0000-0000-0000000000c9 x@y.test "select count(*) from public.hl_vault")" "0"
check "7 the Chair cannot write from a browser" "$(as 00000000-0000-0000-0000-00000000000a tedick@dashriteadvisory.com "update public.hl_vault set body='x'")" "denied"
check "8 nor insert" "$(as 00000000-0000-0000-0000-00000000000a tedick@dashriteadvisory.com "insert into public.hl_vault(path,body,sha,bytes) values ('x.html','x',repeat('b',64),1)")" "denied"
check "9 the stand-in learns the Chair may read" "$(as 00000000-0000-0000-0000-00000000000a tedick@dashriteadvisory.com "select public.hl_vault_me()->>'reader'")" "true"
check "10 and a stranger may not" "$(as 00000000-0000-0000-0000-0000000000c9 x@y.test "select public.hl_vault_me()->>'reader'")" "false"
check "11 a bad path is refused" "$(psql -X -q -d $DB -c "insert into public.hl_vault(path,body,sha,bytes) values ('../x','x',repeat('c',64),1)" 2>&1)" "violates check"
echo "test_031: $pass passed, $fail failed"; dropdb $DB; [ $fail -eq 0 ]
