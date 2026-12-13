#!/bin/bash
# Row-level security tests for 014_dash_items.sql (Item 586, Dash Core records) on a local Postgres 16, with Supabase's auth stand-ins
# and Supabase's default wide grants made BEFORE the migrations run, so the policies, revokes and guards are what refuse.
# Each test states its expected answer.
set -u
DB=dash_items_test; P="psql -X -q -v ON_ERROR_STOP=0 -d $DB"
dropdb --if-exists $DB 2>/dev/null; createdb $DB
psql -X -q -d $DB <<'SQL' 2>/dev/null
create role anon nologin; create role authenticated nologin;
SQL
psql -X -q -d $DB <<'SQL' 2>/dev/null
create schema auth;
create table auth.users (id uuid primary key);
create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
create function auth.jwt() returns jsonb language sql stable as $$ select jsonb_build_object('email', nullif(current_setting('request.jwt.claim.email', true), '')) $$;
grant usage on schema auth to anon, authenticated; grant execute on all functions in schema auth to anon, authenticated;
alter default privileges in schema public grant all on tables to anon, authenticated;
alter default privileges in schema public grant all on sequences to anon, authenticated;
alter default privileges in schema public grant execute on functions to anon, authenticated;
grant usage on schema public to anon, authenticated;
insert into auth.users values ('00000000-0000-0000-0000-00000000000a'),('00000000-0000-0000-0000-0000000000b1'),('00000000-0000-0000-0000-0000000000c1'),
insert into auth.users values ('00000000-0000-0000-0000-00000000000a'),('00000000-0000-0000-0000-0000000000b1'),('00000000-0000-0000-0000-0000000000c1'),
 ('00000000-0000-0000-0000-0000000000c2'),('00000000-0000-0000-0000-0000000000d9'),('00000000-0000-0000-0000-0000000000e1');
SQL
D=$(dirname "$0")
for f in schema.sql 002_erp_foundation.sql 003_webhook_events.sql 004_ascend.sql 005_ascend_v2.sql 006_publishing.sql 007_ascend_v3.sql 008_ascend_v4.sql 009_publishing_signup.sql 010_ascend_v5.sql 011_ascend_ms_verified.sql 012_ascend_push.sql; do psql -X -q -d $DB -f "$D/$f" >/dev/null 2>&1; done
psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/013_dash_core.sql" >/dev/null || { echo "013 FAILED"; exit 1; }
psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/014_dash_items.sql" >/dev/null || { echo "MIGRATION FAILED"; exit 1; }
psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/014_dash_items.sql" >/dev/null || { echo "MIGRATION NOT RE-RUNNABLE"; exit 1; }
OP=00000000-0000-0000-0000-00000000000a; O1=00000000-0000-0000-0000-0000000000b1; O2=00000000-0000-0000-0000-0000000000c1
MB=00000000-0000-0000-0000-0000000000c2; ST=00000000-0000-0000-0000-0000000000d9; AD=00000000-0000-0000-0000-0000000000e1
declare -A MAIL=([$OP]=TEdick@dashriteadvisory.com [$O1]=owner@one.test [$O2]=owner@two.test [$MB]=mia@one.test [$ST]=stranger@else.test [$AD]=ada@one.test)
pick(){ if grep -q ERROR <<<"$1"; then grep ERROR <<<"$1" | head -1; else grep -v '^$' <<<"$1" | tail -1; fi; }
as(){ local who=$1; shift; pick "$($P -t -A -c "begin; set local role authenticated; set local request.jwt.claim.sub = '$who'; set local request.jwt.claim.email = '$(tr A-Z a-z <<<"${MAIL[$who]}")'; $*; commit;" 2>&1)"; }
anon(){ pick "$($P -t -A -c "begin; set local role anon; $*; commit;" 2>&1)"; }
uuid(){ grep -oE '[0-9a-f]{8}-[0-9a-f-]{27}' <<<"$1" | head -1; }
hk(){ psql -X -q -t -A -d $DB -c "select public.dash_before_user_created('{\"user\":{\"email\":\"$1\",\"user_metadata\":{\"app\":\"$2\",\"trial\":\"$3\"}}}'::jsonb)" 2>&1; }
pass=0; fail=0
check(){ local name=$1 got=$2 want=$3; if [[ "$got" == *"$want"* ]]; then pass=$((pass+1)); echo "PASS  $name"; else fail=$((fail+1)); echo "FAIL  $name  (got: $got | want: $want)"; fi; }
C1=$(uuid "$(as $O1 "select public.dash_start_trial('One Co','crm')")"); C2=$(uuid "$(as $O2 "select public.dash_start_trial('Two Co','crm')")")
as $O1 "select public.dash_set_member('$C1','mia@one.test','member')" >/dev/null; as $O1 "select public.dash_set_member('$C1','ada@one.test','manager')" >/dev/null
D1=$(uuid "$(as $O1 "insert into public.dash_items(company,product,kind,data) values ('$C1','crm','deal','{\"name\":\"Big deal\",\"value\":5000}') returning id")")
check "1 the owner adds a deal" "$D1" "-"
check "2 the owner reads it" "$(as $O1 "select data->>'name' from public.dash_items where id='$D1'")" "Big deal"
check "3 a signed-out visitor reads nothing" "$(anon "select count(*) from public.dash_items")" "permission denied"
check "4 a stranger reads nothing" "$(as $ST "select count(*) from public.dash_items")" "0"
check "5 data wall: company two's owner reads none of company one" "$(as $O2 "select count(*) from public.dash_items where company='$C1'")" "0"
check "6 data wall: company two's owner cannot write into company one" "$(as $O2 "insert into public.dash_items(company,product,kind,data) values ('$C1','crm','deal','{}')")" "row-level security"
check "7 a rep (member) adds a contact" "$(as $MB "insert into public.dash_items(company,product,kind,data) values ('$C1','crm','contact','{\"name\":\"Pat\"}') returning kind")" "contact"
check "8 a rep cannot change the product catalog" "$(as $MB "insert into public.dash_items(company,product,kind,data) values ('$C1','crm','product','{}')")" "row-level security"
check "9 a rep cannot remove a deal" "$(as $MB "delete from public.dash_items where id='$D1' returning id")" ""
check "10 the deal is still there" "$(as $O1 "select count(*) from public.dash_items where id='$D1'")" "1"
check "11 a stale write is refused" "$(as $O1 "update public.dash_items set data='{\"name\":\"x\"}' where id='$D1'")" "Stale write refused"
check "12 a write that moves the version by one is kept" "$(as $MB "update public.dash_items set data=data||'{\"stage\":\"Proposal\"}', version=version+1 where id='$D1' returning version")" "2"
check "13 a record keeps its kind" "$(as $O1 "update public.dash_items set kind='quote', version=version+1 where id='$D1'")" "keeps its company"
check "14 an unknown kind is refused" "$(as $O1 "insert into public.dash_items(company,product,kind,data) values ('$C1','crm','spaceship','{}')")" "row-level security"
check "15 a rep cannot read the decision log" "$(as $O1 "insert into public.dash_items(company,product,kind,data) values ('$C1','crm','decision','{\"what\":\"Hire\"}')" >/dev/null; as $MB "select count(*) from public.dash_items where kind='decision'")" "0"
check "16 a manager reads the decision log" "$(as $AD "select count(*) from public.dash_items where kind='decision'")" "1"
check "17 a product the company does not hold is refused" "$(as $O1 "insert into public.dash_items(company,product,kind,data) values ('$C1','legal','contract','{}')")" "row-level security"
check "18 DashRite reads nothing while support access is off" "$(as $OP "select count(*) from public.dash_items where company='$C1'")" "0"
as $O1 "select public.dash_support_access('$C1',2)" >/dev/null
check "19 DashRite reads with support access on" "$(as $OP "select count(*) from public.dash_items where company='$C1'")" "3"
check "20 DashRite support never writes" "$(as $OP "insert into public.dash_items(company,product,kind,data) values ('$C1','crm','task','{}')")" "row-level security"
as $O1 "select public.dash_support_access('$C1',0)" >/dev/null
check "21 the trail names the change without its fields" "$(as $O1 "select count(*) from public.dash_audit where company='$C1' and what like 'insert crm deal%' and what not like '%Big deal%'")" "1"
psql -X -q -d $DB -c "update public.dash_entitlements set trial_ends=current_date-1 where company='$C1'" >/dev/null
check "22 after the trial ends the owner still reads (to download)" "$(as $O1 "select count(*) from public.dash_items where company='$C1'")" "3"
check "23 after the trial ends nobody writes" "$(as $O1 "insert into public.dash_items(company,product,kind,data) values ('$C1','crm','task','{}')")" "row-level security"
check "24 after the trial ends nobody removes" "$(as $O1 "delete from public.dash_items where id='$D1' returning id")" ""
check "25 only a DashRite operator grants a product" "$(as $O1 "select public.dash_operator_grant('$C1','crm','pro','active')")" "DashRite operators only"
M=$(uuid "$(as $OP "select public.dash_operator_company('DashRite Mentorship','mentor')")")
check "26 an operator creates the program company with the product active" "$(as $OP "select status from public.dash_entitlements where company='$M'")" "active"
check "27 a paid product writes again" "$(as $OP "select public.dash_operator_grant('$C1','crm','growth','active')" >/dev/null; as $O1 "insert into public.dash_items(company,product,kind,data) values ('$C1','crm','task','{\"title\":\"Call\"}') returning kind")" "task"
check "28 an oversized record is refused" "$(as $O1 "insert into public.dash_items(company,product,kind,data) values ('$C1','crm','task',jsonb_build_object('x',repeat('a',300000)))")" "check constraint"
check "29 a guest reads no CRM record" "$(as $O1 "select public.dash_set_member('$C1','mia@one.test','guest')" >/dev/null; as $MB "select count(*) from public.dash_items")" "0"
# Mutation control: a core_can that forgets the live-trial test must let a lapsed company write, and so be caught.
psql -X -q -d $DB -c "update public.dash_entitlements set status='trial', trial_ends=current_date-1 where company='$C1'" >/dev/null
psql -X -q -d $DB -c "create or replace function public.core_can(c uuid, p text, k text, what text) returns boolean language plpgsql stable security definer set search_path = public as \$\$ declare kr public.dash_kind_rules%rowtype; begin select * into kr from public.dash_kind_rules where product=p and kind=k; return public.core_role(c) = any(kr.write_roles) or (what='read' and public.core_role(c) is not null); end \$\$" >/dev/null
got=$(as $O1 "insert into public.dash_items(company,product,kind,data) values ('$C1','crm','task','{}') returning kind")
if [[ "$got" == *task* ]]; then pass=$((pass+1)); echo "PASS  30 mutation control: the planted check (ended trial ignored) is caught"; else fail=$((fail+1)); echo "FAIL  30 mutation control not caught ($got)"; fi
psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/014_dash_items.sql" >/dev/null
check "31 after the fix an ended trial writes nothing again" "$(as $O1 "insert into public.dash_items(company,product,kind,data) values ('$C1','crm','task','{}')")" "row-level security"
echo "----"; echo "passed $pass, failed $fail"; [ $fail -eq 0 ]
