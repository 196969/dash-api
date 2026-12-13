#!/bin/bash
# Row-level security tests for 013_dash_core.sql (Item 585, Dash Core) on a local Postgres 16, with Supabase's auth stand-ins
# and Supabase's default wide grants made BEFORE the migrations run, so the policies, revokes and guards are what refuse.
# Each test states its expected answer.
set -u
DB=dash_core_test; P="psql -X -q -v ON_ERROR_STOP=0 -d $DB"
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
psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/013_dash_core.sql" >/dev/null || { echo "MIGRATION FAILED"; exit 1; }
psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/013_dash_core.sql" >/dev/null || { echo "MIGRATION NOT RE-RUNNABLE"; exit 1; }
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

check "1 a signed-out visitor sees no company" "$(anon "select count(*) from public.dash_companies")" "permission denied"
C1=$(uuid "$(as $O1 "select public.dash_start_trial('One Co','crm')")")
check "2 a signed-in person starts a Dash CRM trial" "$C1" "-"
check "3 the owner reads the company" "$(as $O1 "select name from public.dash_companies")" "One Co"
check "4 the trial is 14 days of Growth" "$(as $O1 "select tier||' '||status||' '||(trial_ends-current_date) from public.dash_entitlements where company='$C1'")" "growth trial 14"
check "5 a stranger reads no company" "$(as $ST "select count(*) from public.dash_companies")" "0"
check "6 a stranger reads no people" "$(as $ST "select count(*) from public.dash_members")" "0"
check "7 a stranger reads no products" "$(as $ST "select count(*) from public.dash_entitlements")" "0"
C2=$(uuid "$(as $O2 "select public.dash_start_trial('Two Co','books')")")
check "8 data wall: owner one cannot read company two" "$(as $O1 "select count(*) from public.dash_companies where id='$C2'")" "0"
check "9 data wall: owner two cannot read company one's people" "$(as $O2 "select count(*) from public.dash_members where company='$C1'")" "0"
check "10 the owner cannot write a product row directly" "$(as $O1 "insert into public.dash_entitlements(company,product,status) values ('$C1','legal','active')")" "permission denied"
check "11 the owner cannot mark the trial paid" "$(as $O1 "update public.dash_entitlements set status='active' where company='$C1'")" "permission denied"
check "12 the owner is entitled to Dash CRM" "$(as $O1 "select public.core_entitled('$C1','crm')")" "t"
check "13 a stranger is not entitled to company one's CRM" "$(as $ST "select public.core_entitled('$C1','crm')")" "f"
check "14 Dash Mentorship has no self-serve trial" "$(as $O1 "select public.dash_start_trial('Mentor Co','mentor')")" "no self-serve trial"
check "15 the owner invites Mia as a member" "$(as $O1 "select public.dash_set_member('$C1','Mia@One.test','member')")" ""
check "16 Mia now reads company one" "$(as $MB "select name from public.dash_companies")" "One Co"
check "17 a member cannot invite anyone" "$(as $MB "select public.dash_set_member('$C1','x@one.test','member')")" "Only the owner or an admin"
check "18 nobody changes their own access" "$(as $O1 "select public.dash_set_member('$C1','owner@one.test','member')")" "cannot change your own access"
check "19 an admin cannot make an owner" "$(as $O1 "select public.dash_set_member('$C1','ada@one.test','admin')" >/dev/null; as $AD "select public.dash_set_member('$C1','mia@one.test','owner')")" "Only an owner can make another owner"
check "20 an admin cannot demote the owner" "$(as $AD "select public.dash_set_member('$C1','owner@one.test','member')")" "Only an owner can change an owner"
check "21 the owner removes Mia" "$(as $O1 "select public.dash_set_member('$C1','mia@one.test','member',false)")" ""
check "22 a removed person reads nothing" "$(as $MB "select count(*) from public.dash_companies")" "0"
check "23 a removed person is not entitled" "$(as $MB "select public.core_entitled('$C1','crm')")" "f"
check "24 a second Dash CRM trial on the same company is refused" "$(as $O1 "select public.dash_add_trial('$C1','crm')")" "already has or had"
check "25 the owner adds a Dash Books trial" "$(as $O1 "select public.dash_add_trial('$C1','books')")" ""
check "26 the switcher lists both products" "$(as $O1 "select string_agg(product||':'||status,',') from public.dash_my_products()")" "books:trial,crm:trial"
check "27 a member cannot export the company" "$(as $AD "select public.dash_set_member('$C1','mia@one.test','member',true)" >/dev/null; as $MB "select coalesce(public.dash_export('$C1')::text,'none')")" "none"
check "28 the owner exports people, products and the trail, without user ids" "$(as $O1 "select (public.dash_export('$C1')->'people'->0 ? 'user_id')::text || jsonb_array_length(public.dash_export('$C1')->'products')")" "false2"
check "29 DashRite cannot read a company while support access is off" "$(as $OP "select count(*) from public.dash_companies where id='$C1'")" "0"
check "30 only the owner switches support access" "$(as $AD "select public.dash_support_access('$C1',3)")" "Only the owner"
check "31 the owner switches support access on for 3 days" "$(as $O1 "select public.dash_support_access('$C1',3)")" ""
check "32 DashRite now reads the company" "$(as $OP "select name from public.dash_companies where id='$C1'")" "One Co"
check "33 support access lasts at most 14 days" "$(as $O1 "select public.dash_support_access('$C1',30)")" "0 to 14 days"
check "34 the owner switches support access off" "$(as $O1 "select public.dash_support_access('$C1',0)"; as $OP "select count(*) from public.dash_companies where id='$C1'")" "0"
check "35 the audit trail cannot be edited" "$(as $O1 "update public.dash_audit set what='x'")" "permission denied"
check "36 the trail names each change" "$(as $O1 "select count(*) from public.dash_audit where company='$C1'")" "8"
check "37 a member does not read the trail" "$(as $MB "select count(*) from public.dash_audit")" "0"
psql -X -q -d $DB -c "update public.dash_entitlements set trial_ends=current_date-1 where company='$C1' and product='crm'" >/dev/null
check "38 an ended trial is not entitled" "$(as $O1 "select public.core_entitled('$C1','crm')")" "f"
check "39 the switcher says lapsed" "$(as $O1 "select status from public.dash_my_products() where product='crm'")" "lapsed"
check "40 a blank company name is refused" "$(as $ST "select public.dash_start_trial('  ','crm')")" "Give the company a name"
as $ST "select public.dash_start_trial('S1','crm')" >/dev/null; as $ST "select public.dash_start_trial('S2','crm')" >/dev/null; as $ST "select public.dash_start_trial('S3','crm')" >/dev/null
check "41 three new companies a day at most" "$(as $ST "select public.dash_start_trial('S4','crm')")" "Three new companies a day"
check "42 a signed-out visitor cannot start a trial" "$(anon "select public.dash_start_trial('X','crm')")" "permission denied"
check "43 hook: a stranger on Dash CRM without a trial mark is refused" "$(hk nobody@else.test crm '')" "Start a free trial"
check "44 hook: a stranger starting a Dash CRM trial may sign up" "$(hk nobody@else.test crm start)" "{}"
check "45 hook: Dash Mentorship is invitation only" "$(hk nobody@else.test mentor start)" "by invitation"
check "46 hook: an invited person may sign up for Dash Books" "$(hk mia@one.test books '')" "{}"
check "47 hook: a removed person may not" "$(as $O1 "select public.dash_set_member('$C1','mia@one.test','member',false)" >/dev/null; hk mia@one.test books '')" "not on a Dash company list"
check "48 hook: Dash Publishing's rule is unchanged" "$(hk nobody@else.test publishing '')" "not on a Dash Publishing house list"
check "49 hook: Dash Ascend's rule is unchanged" "$(hk nobody@else.test ascend start)" "not on a Dash Ascend company list"
check "50 hook: a sign-up with no app mark passes as before" "$(hk nobody@else.test '' '')" "{}"
check "51 a signed-in user cannot call the hook" "$(as $ST "select public.dash_before_user_created('{}'::jsonb)")" "permission denied"
# Mutation control: a dash_role that forgets the active flag must be caught by check 22's question.
psql -X -q -d $DB -c "create or replace function public.core_role(c uuid) returns text language sql stable security definer set search_path = public as \$\$ select (select m.role from public.dash_members m where m.company = c and m.email = public.core_me()) \$\$" >/dev/null
got=$(as $MB "select count(*) from public.dash_companies")
if [[ "$got" != "0" ]]; then pass=$((pass+1)); echo "PASS  52 mutation control: the planted role check (active ignored) is caught"; else fail=$((fail+1)); echo "FAIL  52 mutation control not caught"; fi
psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/013_dash_core.sql" >/dev/null
check "53 after the fix a removed person reads nothing again" "$(as $MB "select count(*) from public.dash_companies")" "0"
echo "----"; echo "passed $pass, failed $fail"; [ $fail -eq 0 ]
