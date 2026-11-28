#!/bin/bash
# Row-level security tests for 002_erp_foundation.sql on a local Postgres 16, with Supabase's auth stand-ins and
# Supabase-style wide grants (so the policies, not missing grants, are what refuse). Each test states its expected answer.
set -u
DB=dash_erp_test; P="psql -X -q -v ON_ERROR_STOP=0 -d $DB"
dropdb --if-exists $DB 2>/dev/null; createdb $DB
psql -X -q -d $DB <<'SQL'
create role anon nologin; create role authenticated nologin;
create schema auth;
create table auth.users (id uuid primary key);
create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
grant usage on schema auth to anon, authenticated; grant execute on function auth.uid() to anon, authenticated;
insert into auth.users values ('00000000-0000-0000-0000-0000000000a1'),('00000000-0000-0000-0000-0000000000b2'),
 ('00000000-0000-0000-0000-0000000000c3'),('00000000-0000-0000-0000-0000000000d4'),('00000000-0000-0000-0000-0000000000e5'),('00000000-0000-0000-0000-0000000000f6');
SQL
psql -X -q -d $DB -f "$(dirname "$0")/schema.sql" >/dev/null
psql -X -q -d $DB -f "$(dirname "$0")/002_erp_foundation.sql" || { echo "MIGRATION FAILED"; exit 1; }
psql -X -q -d $DB -c "grant usage on schema public to anon, authenticated; grant all on all tables in schema public to anon, authenticated; grant all on all sequences in schema public to anon, authenticated; revoke insert, update, delete, truncate on public.audit_log from anon, authenticated;"
OWNER=00000000-0000-0000-0000-0000000000a1; STAFF=00000000-0000-0000-0000-0000000000b2; CLIENT=00000000-0000-0000-0000-0000000000c3
STRANGER=00000000-0000-0000-0000-0000000000d4; PARTNER=00000000-0000-0000-0000-0000000000e5; VIEWER=00000000-0000-0000-0000-0000000000f6
pick(){ if grep -q ERROR <<<"$1"; then grep ERROR <<<"$1" | head -1; else grep -v '^$' <<<"$1" | tail -1; fi; }
as(){ local who=$1; shift; pick "$($P -t -A -c "begin; set local role authenticated; set local request.jwt.claim.sub = '$who'; $*; commit;" 2>&1)"; }
anon(){ pick "$($P -t -A -c "begin; set local role anon; $*; commit;" 2>&1)"; }
pass=0; fail=0
check(){ local name=$1 got=$2 want=$3; if [[ "$got" == *"$want"* ]]; then pass=$((pass+1)); echo "PASS  $name"; else fail=$((fail+1)); echo "FAIL  $name  (got: $got | want: $want)"; fi; }

ORG=$(as $OWNER "insert into public.organisations (name) values ('DashRite Advisory') returning id" | grep -oE '[0-9a-f-]{36}' | head -1)
check "1 owner creates the firm and becomes its owner" "$(as $OWNER "select public.dash_role('$ORG')")" "owner"
as $OWNER "insert into public.org_members (org_id,user_id,role) values ('$ORG','$STAFF','staff'),('$ORG','$PARTNER','partner'),('$ORG','$VIEWER','viewer')" >/dev/null
as $OWNER "insert into public.org_members (org_id,user_id,role,client_ref) values ('$ORG','$CLIENT','client','everlast')" >/dev/null
check "2 owner adds four members" "$(as $OWNER "select count(*) from public.org_members where org_id='$ORG'")" "5"
check "3 staff cannot add a member" "$(as $STAFF "insert into public.org_members (org_id,user_id,role) values ('$ORG','$STRANGER','owner')")" "row-level security"
check "4 client role without a client reference is refused" "$(as $OWNER "insert into public.org_members (org_id,user_id,role) values ('$ORG','$STRANGER','client')")" "violates check constraint"
as $STAFF "insert into public.entities (org_id,kind,client_ref,data) values ('$ORG','deal','everlast','{\"name\":\"Everlast retainer\",\"value\":5250}'),('$ORG','deal','acme','{\"name\":\"Acme diagnostic\"}'),('$ORG','vendor',null,'{\"name\":\"Microsoft 365\"}')" >/dev/null
check "5 staff adds records" "$(as $STAFF "select count(*) from public.entities where org_id='$ORG'")" "3"
check "6 client sees only their own client's records" "$(as $CLIENT "select string_agg(data->>'name',',') from public.entities")" "Everlast retainer"
check "7 client sees no other client's record" "$(as $CLIENT "select count(*) from public.entities where client_ref='acme'")" "0"
check "8 client cannot write" "$(as $CLIENT "insert into public.entities (org_id,kind,client_ref,data) values ('$ORG','deal','everlast','{}')")" "row-level security"
check "9 viewer reads but cannot write" "$(as $VIEWER "with u as (update public.entities set data='{}' where kind='vendor' returning 1) select count(*) from u")" "0"
check "10 stranger sees nothing in the firm" "$(as $STRANGER "select count(*) from public.entities")" "0"
check "11 signed-out visitor sees nothing" "$(anon "select count(*) from public.entities")" "0"
check "12 stranger cannot write into the firm" "$(as $STRANGER "insert into public.entities (org_id,kind,data) values ('$ORG','deal','{}')")" "row-level security"
ID=$(as $STAFF "select id from public.entities where kind='vendor'" | grep -oE '[0-9a-f-]{36}' | head -1)
check "13 an update with the version it read succeeds and bumps it" "$(as $STAFF "update public.entities set data='{\"name\":\"Microsoft 365 Business\"}', version=1 where id='$ID' returning version")" "2"
check "14 a stale write is refused" "$(as $PARTNER "update public.entities set data='{\"name\":\"overwrite\"}', version=1 where id='$ID' returning version")" "stale write"
check "15 staff cannot delete" "$(as $STAFF "with d as (delete from public.entities where id='$ID' returning 1) select count(*) from d")" "0"
check "16 partner deletes" "$(as $PARTNER "with d as (delete from public.entities where id='$ID' returning 1) select count(*) from d")" "1"
check "17 the trail holds insert, update and delete for that record" "$(as $OWNER "select string_agg(action,',' order by id) from public.audit_log where entity_id='$ID'")" "insert,update,delete"
check "18 the trail names who changed it" "$(as $OWNER "select count(distinct user_id) from public.audit_log where entity_id='$ID'")" "2"
check "19 staff cannot read the trail" "$(as $STAFF "select count(*) from public.audit_log")" "0"
check "20 no one can rewrite the trail, not even the owner" "$(as $OWNER "update public.audit_log set action='insert' where entity_id='$ID'")" "permission denied"
check "21 no one can erase the trail" "$(as $OWNER "delete from public.audit_log")" "permission denied"
check "22 the trigger cannot be bypassed by forging a version or author" "$(as $STAFF "update public.entities set created_by='$STRANGER', version=1 where kind='deal' and client_ref='acme' returning 1")" "change its author"
check "23 the last owner cannot be removed" "$(as $OWNER "delete from public.org_members where org_id='$ORG' and user_id='$OWNER'")" "at least one owner"
check "24 a member change is trailed" "$(as $OWNER "update public.org_members set role='staff' where user_id='$PARTNER' returning role" >/dev/null; as $OWNER "select count(*) from public.audit_log where action='member_change'")" "1"
check "25 a record cannot move to another firm" "$(as $STAFF "update public.entities set org_id=gen_random_uuid() where client_ref='acme' returning 1")" "cannot move"
check "26 the standalone tables from schema.sql are untouched" "$(psql -X -t -A -d $DB -c "select count(*) from public.bundle_members")" "22"
echo "----"; echo "passed $pass, failed $fail"
dropdb $DB
