#!/bin/bash
# Row-level security tests for 006_publishing.sql (Item 576, Dash Publishing) on a local Postgres 16, with Supabase's auth stand-ins
# and Supabase's default wide grants made BEFORE the migrations run, so the policies, revokes and guards are what refuse.
# Each test states its expected answer.
set -u
DB=dash_publishing_test; P="psql -X -q -v ON_ERROR_STOP=0 -d $DB"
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
 ('00000000-0000-0000-0000-0000000000c2'),('00000000-0000-0000-0000-0000000000d9');
SQL
D=$(dirname "$0")
for f in schema.sql 002_erp_foundation.sql 003_webhook_events.sql 004_ascend.sql 005_ascend_v2.sql; do psql -X -q -d $DB -f "$D/$f" >/dev/null 2>&1; done
psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/006_publishing.sql" >/dev/null || { echo "MIGRATION FAILED"; exit 1; }
psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/006_publishing.sql" >/dev/null || { echo "MIGRATION NOT RE-RUNNABLE"; exit 1; }
for f in 007_ascend_v3.sql 008_ascend_v4.sql 009_publishing_signup.sql 009_publishing_signup.sql 010_ascend_v5.sql 011_ascend_ms_verified.sql 012_ascend_push.sql 013_dash_core.sql; do psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/$f" >/dev/null 2>&1 || { echo "$f FAILED"; exit 1; }; done

OWN=00000000-0000-0000-0000-00000000000a; STF=00000000-0000-0000-0000-0000000000b1; AU1=00000000-0000-0000-0000-0000000000c1
AU2=00000000-0000-0000-0000-0000000000c2; OUT=00000000-0000-0000-0000-0000000000d9
declare -A MAIL=([$OWN]=TEdick@dashriteadvisory.com [$STF]=editor@pub.test [$AU1]=ann@pub.test [$AU2]=bo@pub.test [$OUT]=stranger@else.test)
pick(){ if grep -q ERROR <<<"$1"; then grep ERROR <<<"$1" | head -1; else grep -v '^$' <<<"$1" | tail -1; fi; }
as(){ local who=$1; shift; pick "$($P -t -A -c "begin; set local role authenticated; set local request.jwt.claim.sub = '$who'; set local request.jwt.claim.email = '$(tr A-Z a-z <<<"${MAIL[$who]}")'; $*; commit;" 2>&1)"; }
anon(){ pick "$($P -t -A -c "begin; set local role anon; $*; commit;" 2>&1)"; }
uuid(){ grep -oE '[0-9a-f]{8}-[0-9a-f-]{27}' <<<"$1" | head -1; }
pass=0; fail=0
check(){ local name=$1 got=$2 want=$3; if [[ "$got" == *"$want"* ]]; then pass=$((pass+1)); echo "PASS  $name"; else fail=$((fail+1)); echo "FAIL  $name  (got: $got | want: $want)"; fi; }

check "1 a signed-out visitor sees no house" "$(anon "select count(*) from public.pub_houses")" "permission denied"
check "2 someone who is not the operator cannot set up a house" "$(as $STF "select public.pub_create_house('X','X','editor@pub.test','Ed')")" "Only the operator"
H=$(uuid "$(as $OWN "select public.pub_create_house('Dash Publishing LLC','Dash Publishing','tedick@dashriteadvisory.com','Timothy A. Edick')")")
check "3 the operator sets up the house and is its owner at once" "$(as $OWN "select role from public.pub_people where house_id='$H' and user_id='$OWN'")" "owner"
ME=$(uuid "$(as $OWN "select id from public.pub_people where house_id='$H' and role='owner'")")
SP=$(uuid "$(as $OWN "insert into public.pub_people (house_id,email,name,role) values ('$H','Editor@pub.test','Eda Editor','staff') returning id")")
A1=$(uuid "$(as $OWN "insert into public.pub_people (house_id,email,name,role) values ('$H','ann@pub.test','Ann Author','author') returning id")")
A2=$(uuid "$(as $OWN "insert into public.pub_people (house_id,email,name,role) values ('$H','bo@pub.test','Bo Author','author') returning id")")
check "4 the owner adds staff and two authors" "$(as $OWN "select count(*) from public.pub_people where house_id='$H'")" "4"
for u in $STF $AU1 $AU2; do as $u "select public.pub_claim()" >/dev/null; done
check "5 a sign-in is linked only by its own claim" "$(as $OWN "update public.pub_people set user_id='$OUT' where id='$A2'")" "linked only when"
check "6 staff cannot add a person" "$(as $STF "insert into public.pub_people (house_id,email,name) values ('$H','x@pub.test','X')")" "row-level security"
check "7 the last owner cannot be removed" "$(as $OWN "update public.pub_people set role='staff' where id='$ME'")" "keeps at least one owner"

T1=$(uuid "$(as $OWN "insert into public.pub_items (house_id,kind,author_id,entered_by,data) values ('$H','title','$A1','$ME','{\"title\":\"How to Do It from the Couch\",\"status\":\"Live\",\"split\":50}') returning id")")
T2=$(uuid "$(as $OWN "insert into public.pub_items (house_id,kind,author_id,entered_by,data) values ('$H','title','$A2','$ME','{\"title\":\"Book Two\",\"status\":\"Writing\",\"split\":40}') returning id")")
check "8 the owner adds two titles" "$T2" "-"
check "9 a royalty needs a number" "$(as $OWN "insert into public.pub_items (house_id,kind,title_id,entered_by,data) values ('$H','sale','$T1','$ME','{\"amount\":\"lots\",\"period\":\"2026-11\",\"units\":3}')")" "amount as a number"
check "10 a royalty needs its month" "$(as $OWN "insert into public.pub_items (house_id,kind,title_id,entered_by,data) values ('$H','sale','$T1','$ME','{\"amount\":12.5,\"period\":\"Nov\",\"units\":3}')")" "YYYY-MM"
as $OWN "insert into public.pub_items (house_id,kind,title_id,entered_by,data) values ('$H','sale','$T1','$ME','{\"amount\":120.50,\"period\":\"2026-11\",\"units\":40,\"channel\":\"KDP\"}')" >/dev/null
as $OWN "insert into public.pub_items (house_id,kind,title_id,entered_by,data) values ('$H','sale','$T2','$ME','{\"amount\":30,\"period\":\"2026-11\",\"units\":10,\"channel\":\"IngramSpark\"}')" >/dev/null
as $OWN "insert into public.pub_items (house_id,kind,title_id,entered_by,data) values ('$H','cost','$T1','$ME','{\"amount\":450,\"what\":\"Cover design\"}')" >/dev/null
as $OWN "insert into public.pub_items (house_id,kind,entered_by,data) values ('$H','reader','$ME','{\"name\":\"Ray Reader\",\"email\":\"ray@x.test\",\"kind\":\"ARC reader\"}')" >/dev/null
as $OWN "insert into public.pub_items (house_id,kind,title_id,entered_by,data) values ('$H','right','$T1','$ME','{\"right\":\"Audio\",\"status\":\"Available\"}')" >/dev/null
check "11 an author's share is a percent" "$(as $OWN "insert into public.pub_items (house_id,kind,author_id,entered_by,data) values ('$H','title','$A1','$ME','{\"title\":\"X\",\"split\":140}')")" "percent from 0 to 100"
check "12 the owner reads all money" "$(as $OWN "select count(*) from public.pub_items where house_id='$H' and kind in ('sale','cost')")" "3"
check "13 staff read no royalty" "$(as $STF "select count(*) from public.pub_items where kind='sale'")" "0"
check "14 staff read no cost" "$(as $STF "select count(*) from public.pub_items where kind='cost'")" "0"
check "15 staff read the titles" "$(as $STF "select count(*) from public.pub_items where kind='title'")" "2"
check "16 staff cannot add a royalty" "$(as $STF "insert into public.pub_items (house_id,kind,title_id,entered_by,data) values ('$H','sale','$T1','$SP','{\"amount\":1,\"period\":\"2026-12\",\"units\":1}')")" "row-level security"
check "17 staff add a reader" "$(uuid "$(as $STF "insert into public.pub_items (house_id,kind,entered_by,data) values ('$H','reader','$SP','{\"name\":\"Rae\",\"kind\":\"Reviewer\"}') returning id")")" "-"
check "18 an author reads only their own title" "$(as $AU1 "select string_agg(data->>'title', ',') from public.pub_items where kind='title'")" "How to Do It from the Couch"
check "19 an author reads no other author's title" "$(as $AU1 "select count(*) from public.pub_items where kind='title' and id='$T2'")" "0"
check "20 an author reads their own royalty line" "$(as $AU1 "select sum((data->>'amount')::numeric) from public.pub_items where kind='sale'")" "120.50"
check "21 an author reads no other author's royalty" "$(as $AU2 "select sum((data->>'amount')::numeric) from public.pub_items where kind='sale'")" "30"
check "22 an author reads no cost" "$(as $AU1 "select count(*) from public.pub_items where kind='cost'")" "0"
check "23 an author reads no reader list" "$(as $AU1 "select count(*) from public.pub_items where kind='reader'")" "0"
check "24 an author reads their title's rights" "$(as $AU1 "select count(*) from public.pub_items where kind='right'")" "1"
check "25 an author adds a launch task on their own title" "$(uuid "$(as $AU1 "insert into public.pub_items (house_id,kind,title_id,entered_by,data) values ('$H','task','$T1','$A1','{\"task\":\"Send ARC copies\",\"due\":\"2027-01-10\"}') returning id")")" "-"
check "26 an author cannot add a task on another's title" "$(as $AU1 "insert into public.pub_items (house_id,kind,title_id,entered_by,data) values ('$H','task','$T2','$A1','{\"task\":\"x\"}')")" "row-level security"
check "27 an author cannot add a royalty" "$(as $AU1 "insert into public.pub_items (house_id,kind,title_id,entered_by,data) values ('$H','sale','$T1','$A1','{\"amount\":9999,\"period\":\"2026-12\",\"units\":1}')")" "row-level security"
check "28 an author cannot change their own title" "$(as $AU1 "update public.pub_items set data = data || '{\"split\":90}' where id='$T1' returning id")" ""
check "29 the split is unchanged after the author's attempt" "$(as $OWN "select data->>'split' from public.pub_items where id='$T1'")" "50"
check "30 staff cannot move a title to another author" "$(as $STF "update public.pub_items set author_id='$A2' where id='$T1'")" "Only the owner changes"
check "31 a stale write is refused" "$(as $OWN "update public.pub_items set data = data || '{\"status\":\"Retired\"}', version = 0 where id='$T1'")" "stale write"
check "32 a record cannot move to another title" "$(as $OWN "update public.pub_items set title_id='$T2' where kind='right'")" "cannot change"
check "33 a stranger signed in sees nothing" "$(as $OUT "select count(*) from public.pub_items")" "0"
check "34 a stranger cannot claim a seat" "$(as $OUT "select public.pub_claim()")" "0"
check "35 the trail records every change" "$(as $OWN "select count(*) > 8 from public.pub_log where house_id='$H'")" "t"
check "36 nobody can edit the trail" "$(as $OWN "delete from public.pub_log")" "permission denied"
check "37 staff cannot read the trail" "$(as $STF "select count(*) from public.pub_log")" "0"
check "38 the owner records the EIN as on file, never the number" "$(as $OWN "select column_name from information_schema.columns where table_name='pub_houses' and column_name like '%ein%'")" "ein_on_file"
check "39 a title cannot carry a title_id" "$(as $OWN "insert into public.pub_items (house_id,kind,title_id,entered_by,data) values ('$H','title','$T1','$ME','{\"title\":\"Y\"}')")" "violates check constraint"
check "40 a royalty without a title is refused" "$(as $OWN "insert into public.pub_items (house_id,kind,entered_by,data) values ('$H','sale','$ME','{\"amount\":1,\"period\":\"2026-12\",\"units\":1}')")" "violates check constraint"
# Invite-only sign-up (Item 577 part 10, 009_publishing_signup.sql): the Before User Created hook, called as Supabase Auth calls it
hk(){ psql -X -q -t -A -d $DB -c "select public.dash_before_user_created('{\"user\":{\"email\":\"$1\",\"user_metadata\":{\"app\":\"$2\"}}}'::jsonb)" 2>&1; }
check "41 a Publishing sign-up off every list is refused" "$(hk nobody@else.test publishing)" "not on a Dash Publishing house list"
check "42 a person the owner added may sign up" "$(hk ann@pub.test publishing)" "{}"
check "43 the operator may sign up" "$(hk tedick@dashriteadvisory.com publishing)" "{}"
check "44 a removed person may not sign up" "$(as $OWN "update public.pub_people set active=false where id='$A2'" >/dev/null; hk bo@pub.test publishing)" "not on a Dash Publishing house list"
check "45 Dash Ascend's rule is unchanged" "$(hk nobody@else.test ascend)" "not on a Dash Ascend company list"
check "46 a sign-up with no app mark passes as before" "$(hk nobody@else.test '')" "{}"
check "47 a signed-in user cannot call the hook" "$(as $OUT "select public.dash_before_user_created('{}'::jsonb)")" "permission denied"
echo "----"; echo "passed $pass, failed $fail"; [ $fail -eq 0 ]
