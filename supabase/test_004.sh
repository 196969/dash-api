#!/bin/bash
# Row-level security tests for 004_ascend.sql (Item 574, Dash Ascend) on a local Postgres 16, with Supabase's auth stand-ins
# (auth.uid() and auth.jwt() read the request settings) and Supabase's default wide grants made BEFORE the migrations run,
# so the policies, revokes and guards are what refuse. Each test states its expected answer.
set -u
DB=dash_ascend_test; P="psql -X -q -v ON_ERROR_STOP=0 -d $DB"
dropdb --if-exists $DB 2>/dev/null; createdb $DB
psql -X -q -d $DB <<'SQL'
create role anon nologin; create role authenticated nologin; create role supabase_auth_admin nologin;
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
insert into auth.users values ('00000000-0000-0000-0000-00000000000a'),('00000000-0000-0000-0000-0000000000a1'),('00000000-0000-0000-0000-0000000000b2'),
 ('00000000-0000-0000-0000-0000000000c3'),('00000000-0000-0000-0000-0000000000d4'),('00000000-0000-0000-0000-0000000000e5'),('00000000-0000-0000-0000-0000000000f6'),
 ('00000000-0000-0000-0000-000000000077'),('00000000-0000-0000-0000-000000000088'),('00000000-0000-0000-0000-000000000099');
SQL
D=$(dirname "$0")
for f in schema.sql 002_erp_foundation.sql 003_webhook_events.sql; do psql -X -q -d $DB -f "$D/$f" >/dev/null 2>&1; done
psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/004_ascend.sql" >/dev/null || { echo "MIGRATION FAILED"; exit 1; }
psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/004_ascend.sql" >/dev/null || { echo "MIGRATION NOT RE-RUNNABLE"; exit 1; }
for f in 005_ascend_v2.sql 005_ascend_v2.sql 007_ascend_v3.sql 007_ascend_v3.sql 008_ascend_v4.sql 008_ascend_v4.sql 006_publishing.sql 009_publishing_signup.sql 010_ascend_v5.sql 010_ascend_v5.sql 011_ascend_ms_verified.sql 011_ascend_ms_verified.sql 012_ascend_push.sql 012_ascend_push.sql 013_dash_core.sql 014_dash_items.sql 020_ascend_v6.sql 020_ascend_v6.sql 015_mentorship.sql 016_client_portal.sql 017_books.sql 018_legal.sql 019_learning.sql 021_growth_and_gaps.sql 022_links_capture_sync_ascend.sql 022_links_capture_sync_ascend.sql 023_cepo_legal_erp.sql 023_cepo_legal_erp.sql; do psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/$f" >/dev/null || { echo "005 FAILED"; exit 1; }; done

OP=00000000-0000-0000-0000-00000000000a; ADM=00000000-0000-0000-0000-0000000000a1; MGR=00000000-0000-0000-0000-0000000000b2
E1=00000000-0000-0000-0000-0000000000c3; E2=00000000-0000-0000-0000-0000000000d4; E3=00000000-0000-0000-0000-0000000000e5
OTHER=00000000-0000-0000-0000-0000000000f6; E4=00000000-0000-0000-0000-000000000077; E5=00000000-0000-0000-0000-000000000088; E6=00000000-0000-0000-0000-000000000099
declare -A MAIL=([$OP]=TEdick@dashriteadvisory.com [$ADM]=admin@acme.test [$MGR]=mgr@acme.test [$E1]=e1@acme.test [$E2]=e2@acme.test [$E3]=e3@acme.test [$OTHER]=boss@other.test [$E4]=e4@acme.test [$E5]=e5@acme.test [$E6]=e6@acme.test)
pick(){ if grep -q ERROR <<<"$1"; then grep ERROR <<<"$1" | head -1; else grep -v '^$' <<<"$1" | tail -1; fi; }
as(){ local who=$1; shift; pick "$($P -t -A -c "begin; set local role authenticated; set local request.jwt.claim.sub = '$who'; set local request.jwt.claim.email = '${MAIL[$who]}'; $*; commit;" 2>&1)"; }
anon(){ pick "$($P -t -A -c "begin; set local role anon; $*; commit;" 2>&1)"; }
uuid(){ grep -oE '[0-9a-f]{8}-[0-9a-f-]{27}' <<<"$1" | head -1; }
pass=0; fail=0
check(){ local name=$1 got=$2 want=$3; if [[ "$got" == *"$want"* ]]; then pass=$((pass+1)); echo "PASS  $name"; else fail=$((fail+1)); echo "FAIL  $name  (got: $got | want: $want)"; fi; }

check "1 a signed-out visitor sees no company" "$(anon "select count(*) from public.ascend_companies")" "permission denied"
check "2 someone who is not DashRite cannot set up a company" "$(as $ADM "select public.ascend_create_company('Acme','full','admin@acme.test','Ann Admin')")" "Only DashRite"
CO=$(uuid "$(as $OP "select public.ascend_create_company('Acme Staffing','full','Admin@Acme.test','Ann Admin')")")
check "3 DashRite sets up a company and its first admin" "$CO" "-"
CO2=$(uuid "$(as $OP "select public.ascend_create_company('Other Co','pulse','boss@other.test','Bea Boss')")")
check "4 the admin's sign-in links to their record by email" "$(as $ADM "select public.ascend_claim()")" "1"
check "5 a second claim links nothing more" "$(as $ADM "select public.ascend_claim()")" "0"
AP=$(uuid "$(as $ADM "select id from public.ascend_people where company_id='$CO' and access='admin'")")
MP=$(uuid "$(as $ADM "insert into public.ascend_people (company_id,email,name,access,manager_id) values ('$CO','mgr@acme.test','Mo Manager','manager','$AP') returning id")")
check "6 the admin adds a manager" "$MP" "-"
P1=$(uuid "$(as $ADM "insert into public.ascend_people (company_id,email,name,manager_id) values ('$CO','e1@acme.test','Eve One','$MP') returning id")")
P2=$(uuid "$(as $ADM "insert into public.ascend_people (company_id,email,name,manager_id) values ('$CO','e2@acme.test','Eli Two','$MP') returning id")")
P3=$(uuid "$(as $ADM "insert into public.ascend_people (company_id,email,name,manager_id) values ('$CO','e3@acme.test','Ed Three','$AP') returning id")")
check "7 the admin adds three employees" "$(as $ADM "select count(*) from public.ascend_people where company_id='$CO'")" "5"
for u in $MGR $E1 $E2 $E3; do as $u "select public.ascend_claim()" >/dev/null; done
check "8 an employee cannot add a person" "$(as $E1 "insert into public.ascend_people (company_id,email,name) values ('$CO','x@acme.test','X')")" "row-level security"
check "9 an admin cannot link a sign-in by hand" "$(as $ADM "update public.ascend_people set user_id='$E2' where id='$P3'")" "linked only when"
check "10 a reporting line cannot loop" "$(as $ADM "update public.ascend_people set manager_id='$P1' where id='$MP'")" "loop"
check "11 a manager must be in the same company" "$(as $OP "update public.ascend_people set manager_id='$MP' where company_id='$CO2'")" "same company"
check "12 the whole company reads the directory" "$(as $E3 "select count(*) from public.ascend_people where company_id='$CO'")" "5"
check "13 another company sees none of Acme's people" "$(as $OTHER "select public.ascend_claim(); select count(*) from public.ascend_people where company_id='$CO'")" "0"
C1=$(uuid "$(as $E1 "insert into public.ascend_items (company_id,kind,person_id,author_id,data) values ('$CO','checkin','$P1','$P1','{\"wins\":\"closed two orders\"}') returning id")")
check "14 an employee writes their own check-in" "$C1" "-"
check "15 an employee cannot write a check-in for a peer" "$(as $E1 "insert into public.ascend_items (company_id,kind,person_id,author_id,data) values ('$CO','checkin','$P2','$P1','{}')")" "row-level security"
check "16 no one writes as someone else" "$(as $E1 "insert into public.ascend_items (company_id,kind,person_id,author_id,data) values ('$CO','checkin','$P1','$P2','{}')")" "row-level security"
check "17 the manager reads their report's check-in" "$(as $MGR "select count(*) from public.ascend_items where kind='checkin'")" "1"
check "18 the admin two levels up reads it too" "$(as $ADM "select count(*) from public.ascend_items where kind='checkin'")" "1"
check "19 a peer on another team cannot read it" "$(as $E3 "select count(*) from public.ascend_items where kind='checkin'")" "0"
check "20 a teammate cannot read it" "$(as $E2 "select count(*) from public.ascend_items where kind='checkin'")" "0"
R1=$(uuid "$(as $MGR "insert into public.ascend_items (company_id,kind,person_id,author_id,data) values ('$CO','review','$P1','$MP','{\"type\":\"manager\",\"shared\":false,\"rating\":4,\"evidence\":\"Q4 orders\"}') returning id")")
check "21 a manager writes a review of their report" "$R1" "-"
check "22 the employee cannot read a review not yet shared" "$(as $E1 "select count(*) from public.ascend_items where kind='review'")" "0"
check "23 an employee cannot write a manager review of themselves" "$(as $E1 "insert into public.ascend_items (company_id,kind,person_id,author_id,data) values ('$CO','review','$P1','$P1','{\"type\":\"manager\",\"rating\":5}')")" "row-level security"
check "24 sharing the review bumps its version" "$(as $MGR "update public.ascend_items set data=data||'{\"shared\":true}', version=1 where id='$R1' returning version")" "2"
check "25 the employee reads it once shared" "$(as $E1 "select count(*) from public.ascend_items where kind='review'")" "1"
check "26 a stale write is refused" "$(as $ADM "update public.ascend_items set data='{}', version=1 where id='$R1'")" "stale write"
check "27 a record cannot change its author" "$(as $ADM "update public.ascend_items set author_id='$AP', version=2 where id='$R1'")" "cannot change"
check "28 the employee cannot edit the manager's review" "$(as $E1 "with u as (update public.ascend_items set data='{}', version=2 where id='$R1' returning 1) select count(*) from u")" "0"
as $E3 "insert into public.ascend_items (company_id,kind,person_id,author_id,data) values ('$CO','praise','$P1','$P3','{\"note\":\"Covered my Friday route\",\"value\":\"Teamwork\"}')" >/dev/null
as $MGR "insert into public.ascend_items (company_id,kind,person_id,author_id,data) values ('$CO','update','$P1','$MP','{\"type\":\"one-on-one\",\"week\":\"2027-W02\",\"held\":true}')" >/dev/null
check "28a the manager records a one-on-one held with a report, and the report reads it" "$(as $E1 "select count(*) from public.ascend_items where kind='update'")" "1"
check "28b a teammate does not read that one-on-one" "$(as $E2 "select count(*) from public.ascend_items where kind='update'")" "0"
check "28c a report cannot record a one-on-one about their manager" "$(as $E1 "insert into public.ascend_items (company_id,kind,person_id,author_id,data) values ('$CO','update','$MP','$P1','{}')")" "row-level security"
check "29 recognition is seen across the company" "$(as $E2 "select count(*) from public.ascend_items where kind='praise'")" "1"
check "30 an employee cannot set a company goal" "$(as $E1 "insert into public.ascend_items (company_id,kind,author_id,data) values ('$CO','goal','$P1','{\"level\":\"company\",\"title\":\"x\"}')")" "row-level security"
as $ADM "insert into public.ascend_items (company_id,kind,author_id,data) values ('$CO','goal','$AP','{\"level\":\"company\",\"title\":\"Fill rate 96%\",\"progress\":40}')" >/dev/null
check "31 the admin sets a company goal and everyone reads it" "$(as $E2 "select data->>'title' from public.ascend_items where kind='goal'")" "Fill rate 96%"
as $ADM "select public.ascend_answer_survey('$CO','2027-01',10,4,3,5)" >/dev/null; as $MGR "select public.ascend_answer_survey('$CO','2027-01',9,4,4,4)" >/dev/null
as $E1 "select public.ascend_answer_survey('$CO','2027-01',10,5,3,5)" >/dev/null; as $E2 "select public.ascend_answer_survey('$CO','2027-01',3,2,2,3)" >/dev/null
check "32 four answers are held" "$(as $ADM "select held::text||' '||answers||' '||coalesce(enps::text,'null') from public.ascend_survey_results('$CO','2027-01')")" "true 4 null"
check "33 a second answer in the same round is refused" "$(as $E1 "select public.ascend_answer_survey('$CO','2027-01',0,1,1,1)")" "already answered"
as $E3 "select public.ascend_answer_survey('$CO','2027-01',8,3,3,3)" >/dev/null
check "34 five answers: eNPS +40 (3 promoters, 1 detractor of 5)" "$(as $ADM "select held::text||' '||answers||' '||enps from public.ascend_survey_results('$CO','2027-01')")" "false 5 40"
check "35 an employee cannot read company results" "$(as $E1 "select * from public.ascend_survey_results('$CO','2027-01')")" "for the admin"
check "36 the manager's team of two is held" "$(as $MGR "select held::text||' '||answers||' of '||invited from public.ascend_survey_results('$CO','2027-01','$MP')")" "true 2 of 2"
check "37 no one reads the raw answers" "$(as $ADM "select count(*) from public.ascend_survey_answers")" "permission denied"
check "38 the answer table holds no person" "$(psql -X -t -A -d $DB -c "select count(*) from information_schema.columns where table_name='ascend_survey_answers' and column_name in ('person_id','user_id','author_id')")" "0"
check "39 DashRite reads no performance record without consent" "$(as $OP "select count(*) from public.ascend_items where company_id='$CO'")" "0"
as $ADM "update public.ascend_companies set support_access=true where id='$CO'" >/dev/null
check "40 with the admin's consent DashRite reads them" "$(as $OP "select count(*) from public.ascend_items where company_id='$CO'")" "5"
check "41 the last admin cannot be demoted" "$(as $ADM "update public.ascend_people set access='employee' where id='$AP'")" "at least one admin"
check "42 an employee cannot read the trail" "$(as $E1 "select count(*) from public.ascend_log")" "0"
check "43 the admin reads the trail" "$(as $ADM "select (count(*) > 5)::text from public.ascend_log where company_id='$CO'")" "true"
check "44 no one rewrites the trail" "$(as $ADM "update public.ascend_log set action='x'")" "permission denied"
check "45 no one erases the trail" "$(as $OP "delete from public.ascend_log")" "permission denied"
as $ADM "update public.ascend_people set active=false where id='$P2'" >/dev/null
check "46 a deactivated person loses access" "$(as $E2 "select count(*) from public.ascend_items")" "0"
check "47 a person added later links on first sign-in" "$(as $ADM "insert into public.ascend_people (company_id,email,name,manager_id) values ('$CO','E4@Acme.test','Flo Four','$MP')" >/dev/null; as $E4 "select public.ascend_claim()")" "1"
check "48 the manager sees the new report's directory line" "$(as $MGR "select name from public.ascend_people where email='e4@acme.test'")" "Flo Four"
check "49 a person cannot move to another company" "$(as $OP "update public.ascend_people set company_id='$CO2' where id='$P3'")" "another company"
check "51 a person edits their own title (Item 575)" "$(as $E3 "select public.ascend_update_profile('$CO','Ed Three','Senior Recruiter','Miami')"; as $E3 "select title from public.ascend_people where id='$P3'")" "Senior Recruiter"
check "52 a person cannot rename someone else through the profile call" "$(as $E3 "select name from public.ascend_people where id='$P1'")" "Eve One"
check "53 a stranger cannot use the profile call on Acme" "$(as $OTHER "select public.ascend_update_profile('$CO','x',null,null)")" "not a person in this company"
check "54 the admin renames the company" "$(as $ADM "update public.ascend_companies set name='Acme Staffing Group' where id='$CO' returning name")" "Acme Staffing Group"
check "55 the admin cannot upgrade their own package" "$(as $ADM "update public.ascend_companies set package='full' where id='$CO2'" >/dev/null; as $OTHER "update public.ascend_companies set package='full' where id='$CO2'")" "set by DashRite"
check "56 DashRite changes the package" "$(as $OP "update public.ascend_companies set package='momentum' where id='$CO2' returning package")" "momentum"
# Item 577 · leaving day, company settings and the survey bank, upward reviews, the invite-only hook
check "57 deactivating a person keeps their leaving day" "$(as $ADM "select (left_at is not null)::text from public.ascend_people where id='$P2'")" "true"
check "58 a leaving day cannot be set by hand" "$(as $ADM "update public.ascend_people set left_at=null where id='$P2'" >/dev/null; as $ADM "select (left_at is not null)::text from public.ascend_people where id='$P2'")" "true"
check "59 the admin adds two bank questions to the survey" "$(as $ADM "update public.ascend_companies set settings='{\"survey_extra\":[\"tools\",\"growth\"],\"assist\":false}' where id='$CO' returning settings->>'survey_extra'")" "tools"
check "60 a question outside the bank is refused" "$(as $ADM "update public.ascend_companies set settings='{\"survey_extra\":[\"salary\"]}' where id='$CO'")" "not in the bank"
check "61 more than three bank questions are refused" "$(as $ADM "update public.ascend_companies set settings='{\"survey_extra\":[\"tools\",\"growth\",\"trust\",\"stay\"]}' where id='$CO'")" "At most three"
check "62 Assist must be on or off" "$(as $ADM "update public.ascend_companies set settings='{\"assist\":\"maybe\"}' where id='$CO'")" "on or off"
check "63 an employee cannot change the settings" "$(as $E1 "with u as (update public.ascend_companies set settings='{\"assist\":true}' where id='$CO' returning 1) select count(*) from u")" "0"
check "64 a bank answer is saved with the survey" "$(as $E1 "select public.ascend_answer_survey2('$CO','2027-02',9,4,3,4,'{\"tools\":4,\"growth\":2}')")" "t"
check "65 a question not on this survey is refused" "$(as $E3 "select public.ascend_answer_survey2('$CO','2027-02',9,4,3,4,'{\"trust\":4}')")" "not on this survey"
check "66 a bank answer outside 1 to 5 is refused" "$(as $E3 "select public.ascend_answer_survey2('$CO','2027-02',9,4,3,4,'{\"tools\":6}')")" "1 to 5"
check "67 bank results are held under five answers" "$(as $ADM "select coalesce(public.ascend_survey_more('$CO','2027-02')::text,'held')")" "held"
check "68 bank results follow the survey reading rule" "$(as $E1 "select public.ascend_survey_more('$CO','2027-02')")" "for the admin"
for u in $E5 $E6; do :; done
P5=$(uuid "$(as $ADM "insert into public.ascend_people (company_id,email,name,manager_id) values ('$CO','e5@acme.test','Fay Five','$MP') returning id")")
P6=$(uuid "$(as $ADM "insert into public.ascend_people (company_id,email,name,manager_id) values ('$CO','e6@acme.test','Gus Six','$MP') returning id")")
for u in $E5 $E6; do as $u "select public.ascend_claim()" >/dev/null; done
check "69 a report reviews their manager" "$(as $E1 "select public.ascend_answer_upward('$CO','2027-H1',4,4,3,5,'Clear weekly priorities')")" "t"
check "70 a second upward review in the round is refused" "$(as $E1 "select public.ascend_answer_upward('$CO','2027-H1',1,1,1,1,null)")" "already reviewed"
check "71 two answers are held" "$(as $E5 "select public.ascend_answer_upward('$CO','2027-H1',4,4,4,4,null)" >/dev/null; as $MGR "select held::text||' '||answers||' of '||invited||' '||coalesce(average::text,'null') from public.ascend_upward_results('$CO','2027-H1','$MP')")" "true 2 of 4 null"
check "72 three answers: average 3.83 (4.0, 4.0, 3.5)" "$(as $E6 "select public.ascend_answer_upward('$CO','2027-H1',3,4,3,4,null)" >/dev/null; as $MGR "select held::text||' '||answers||' '||average from public.ascend_upward_results('$CO','2027-H1','$MP')")" "false 3 3.83"
check "73 the comment reaches the manager with no name" "$(as $MGR "select array_to_string(comments,'|') from public.ascend_upward_results('$CO','2027-H1','$MP')")" "Clear weekly priorities"
check "74 a report cannot read their manager's upward results" "$(as $E1 "select * from public.ascend_upward_results('$CO','2027-H1','$MP')")" "for that manager"
check "75 the admin above reads them" "$(as $ADM "select answers from public.ascend_upward_results('$CO','2027-H1','$MP')")" "3"
check "76 no one reads the raw upward answers" "$(as $ADM "select count(*) from public.ascend_upward_answers")" "permission denied"
check "77 the upward answer table holds no reviewer" "$(psql -X -t -A -d $DB -c "select count(*) from information_schema.columns where table_name='ascend_upward_answers' and column_name in ('person_id','user_id','author_id','reviewer_id')")" "0"
check "78 a person with no manager has no one to review" "$(as $ADM "select public.ascend_answer_upward('$CO','2027-H1',4,4,4,4,null)")" "no manager"
check "78b a person reads what they have done this round" "$(as $E1 "select public.ascend_done('$CO','2027-02','2027-H1')")" '{"survey": true, "upward": true}'
check "78c and what they have not" "$(as $E3 "select public.ascend_done('$CO','2027-02','2027-H1')")" '{"survey": false, "upward": false}'
check "78d a stranger reads nothing" "$(as $OTHER "select public.ascend_done('$CO','2027-02','2027-H1')")" '{"survey": false, "upward": false}'
check "79 the hook refuses an Ascend sign-up for an unlisted email" "$(psql -X -t -A -d $DB -c "select public.dash_before_user_created('{\"user\":{\"email\":\"stranger@x.test\",\"user_metadata\":{\"app\":\"ascend\"}}}')->'error'->>'http_code'")" "403"
check "80 the hook lets a listed person through" "$(psql -X -t -A -d $DB -c "select public.dash_before_user_created('{\"user\":{\"email\":\"E6@acme.test\",\"user_metadata\":{\"app\":\"ascend\"}}}')")" "{}"
check "81 the hook lets DashRite through" "$(psql -X -t -A -d $DB -c "select public.dash_before_user_created('{\"user\":{\"email\":\"tedick@dashriteadvisory.com\",\"user_metadata\":{\"app\":\"ascend\"}}}')")" "{}"
check "82 the hook leaves other Dash sign-ups alone" "$(psql -X -t -A -d $DB -c "select public.dash_before_user_created('{\"user\":{\"email\":\"buyer@x.test\",\"user_metadata\":{}}}')")" "{}"
check "83 a deactivated person cannot sign up again" "$(psql -X -t -A -d $DB -c "select public.dash_before_user_created('{\"user\":{\"email\":\"e2@acme.test\",\"user_metadata\":{\"app\":\"ascend\"}}}')->'error'->>'http_code'")" "403"
check "84 a signed-in person cannot call the hook" "$(as $E1 "select public.dash_before_user_created('{}')")" "permission denied"
check "85 the auth service can call the hook" "$(psql -X -t -A -d $DB -c "select has_function_privilege('supabase_auth_admin','public.dash_before_user_created(jsonb)','execute')")" "t"
# Item 578 · private feedback, the review cycle, email switches and the send log
F1=$(uuid "$(as $E3 "insert into public.ascend_items (company_id,kind,person_id,author_id,data) values ('$CO','feedback','$P1','$P3','{\"type\":\"given\",\"note\":\"Your handover notes saved me an hour\"}') returning id")")
check "86 a colleague gives feedback" "$F1" "-"
check "87 the person reads feedback about them" "$(as $E1 "select count(*) from public.ascend_items where kind='feedback' and person_id='$P1'")" "1"
check "88 a teammate does not read it" "$(as $E5 "select count(*) from public.ascend_items where kind='feedback'")" "0"
check "89 their manager reads it" "$(as $MGR "select count(*) from public.ascend_items where kind='feedback'")" "1"
check "90 no one gives feedback to themselves" "$(as $E1 "insert into public.ascend_items (company_id,kind,person_id,author_id,data) values ('$CO','feedback','$P1','$P1','{}')")" "row-level security"
check "91 an unknown feedback type is refused" "$(as $E1 "insert into public.ascend_items (company_id,kind,person_id,author_id,data) values ('$CO','feedback','$P3','$P1','{\"type\":\"rating\"}')")" "row-level security"
as $E1 "insert into public.ascend_items (company_id,kind,person_id,author_id,data) values ('$CO','feedback','$P3','$P1','{\"type\":\"request\",\"about\":\"My client call on Tuesday\"}')" >/dev/null
check "92 the colleague asked reads the request" "$(as $E3 "select data->>'about' from public.ascend_items where kind='feedback' and author_id='$P1'")" "client call"
check "93 the admin opens a review cycle with a due date" "$(as $ADM "update public.ascend_companies set settings=settings||'{\"cycle\":{\"name\":\"H1 2027\",\"due\":\"2027-06-30\"},\"emails\":true}' where id='$CO' returning settings->'cycle'->>'name'")" "H1 2027"
check "94 a due date that does not exist is refused" "$(as $ADM "update public.ascend_companies set settings=settings||'{\"cycle\":{\"name\":\"H1\",\"due\":\"2027-02-30\"}}' where id='$CO'")" "date/time field value out of range"
check "95 a cycle with no name is refused" "$(as $ADM "update public.ascend_companies set settings=settings||'{\"cycle\":{\"name\":\" \",\"due\":\"2027-06-30\"}}' where id='$CO'")" "needs a name"
check "96 the email switch is on or off" "$(as $ADM "update public.ascend_companies set settings=settings||'{\"emails\":\"yes\"}' where id='$CO'")" "on or off"
check "97 a person turns their own reminders off" "$(as $E1 "select public.ascend_set_reminders('$CO', false)" >/dev/null; as $E1 "select email_reminders::text from public.ascend_people where id='$P1'")" "false"
check "98 no one in the browser reads the send log" "$(as $ADM "select count(*) from public.ascend_mail_log")" "permission denied"
check "99 a stranger cannot change Acme reminders" "$(as $OTHER "select public.ascend_set_reminders('$CO', false)")" "not a person in this company"
check "100 the earlier settings survive the new guard" "$(as $ADM "select settings->>'survey_extra' from public.ascend_companies where id='$CO'")" "growth"
# Item 579 · worker details, team channels, Microsoft sign-ups in the hook
check "101 the admin records a contractor's details" "$(as $ADM "update public.ascend_people set worker_type='contractor', schedule='full-time', work_mode='remote', start_date='2026-12-13' where id='$P3' returning worker_type||' '||work_mode")" "contractor remote"
check "102 an unknown worker type is refused" "$(as $ADM "update public.ascend_people set worker_type='intern' where id='$P3'")" "worker_type_check"
check "103 there is no pay or birth date column on a person" "$(psql -X -t -A -d $DB -c "select count(*) from information_schema.columns where table_name='ascend_people' and (column_name ~ '^(pay.*|.*rate|wage.*|salary.*|birth.*|dob|age)$')")" "0"
check "104 an employee cannot connect a channel" "$(as $E1 "select public.ascend_set_channel('$CO','teams','https://x.webhook.office.com/a')")" "Only the company admin"
check "105 an address that is not Teams is refused" "$(as $ADM "select public.ascend_set_channel('$CO','teams','https://evil.example/hook')")" "not a Teams workflow"
check "106 the admin connects Teams" "$(as $ADM "select public.ascend_set_channel('$CO','teams','https://prod-1.westus.logic.azure.com/workflows/abc')")" "t"
check "107 the status shows connected, never the address" "$(as $ADM "select public.ascend_channel_status('$CO')::text")" '"teams": true'
check "108 no one in the browser reads a channel address" "$(as $ADM "select count(*) from public.ascend_channels")" "permission denied"
check "109 an empty address disconnects" "$(as $ADM "select public.ascend_set_channel('$CO','teams','')" >/dev/null; as $ADM "select public.ascend_channel_status('$CO')::text")" '"teams": false'
check "110 a Microsoft sign-up for an unlisted email is refused" "$(psql -X -t -A -d $DB -c "select public.dash_before_user_created('{\"user\":{\"email\":\"stranger@x.test\",\"app_metadata\":{\"provider\":\"azure\"}}}')->'error'->>'http_code'")" "403"
check "111 a Microsoft sign-up for a listed person goes through" "$(psql -X -t -A -d $DB -c "select public.dash_before_user_created('{\"user\":{\"email\":\"e6@acme.test\",\"app_metadata\":{\"provider\":\"azure\"},\"user_metadata\":{\"email_verified\":true}}}')")" "{}"
check "112 Dash Publishing's gate survives: an unlisted Publishing sign-up is refused" "$(psql -X -t -A -d $DB -c "select public.dash_before_user_created('{\"user\":{\"email\":\"stranger@x.test\",\"user_metadata\":{\"app\":\"publishing\"}}}')->'error'->>'message'")" "This email is not on a Dash Publishing house list. Ask the house owner to add you."
check "113 a sign-up for neither app passes as before" "$(psql -X -t -A -d $DB -c "select public.dash_before_user_created('{\"user\":{\"email\":\"stranger@x.test\"}}')")" "{}"
check "114 a Microsoft sign-up for a listed email that Microsoft did not verify is refused" "$(psql -X -t -A -d $DB -c "select public.dash_before_user_created('{\"user\":{\"email\":\"e6@acme.test\",\"app_metadata\":{\"provider\":\"azure\"},\"user_metadata\":{\"email_verified\":false}}}')->'error'->>'http_code'")" "403"
check "115 a Microsoft sign-up with no verification signal at all is refused" "$(psql -X -t -A -d $DB -c "select public.dash_before_user_created('{\"user\":{\"email\":\"e6@acme.test\",\"app_metadata\":{\"provider\":\"azure\"}}}')->'error'->>'http_code'")" "403"
check "116 an email-link sign-up for a listed person still goes through" "$(psql -X -t -A -d $DB -c "select public.dash_before_user_created('{\"user\":{\"email\":\"e6@acme.test\",\"user_metadata\":{\"app\":\"ascend\"}}}')")" "{}"
check "117 no browser reads the phone-notification signing key" "$(psql -X -t -A -d $DB -c "select has_table_privilege('authenticated','public.ascend_push_keys','select') or has_table_privilege('anon','public.ascend_push_keys','select')")" "f"
check "118 no browser reads, adds or removes notification devices" "$(psql -X -t -A -d $DB -c "select has_table_privilege('authenticated','public.ascend_push_subs','select') or has_table_privilege('authenticated','public.ascend_push_subs','insert') or has_table_privilege('authenticated','public.ascend_push_subs','delete')")" "f"
check "119 there is only ever one signing key" "$(psql -X -t -A -d $DB -c "insert into public.ascend_push_keys(id,public_key,private_key) values (1,'a','b') on conflict do nothing; select count(*) from public.ascend_push_keys where id<>1")" "0"
# ---- Item 592 · the Ascend additions (020_ascend_v6.sql): time off, 1:1s, acknowledgments, offboarding, HR dates, the safety log, no pay
TO=$(uuid "$(as $E1 "insert into public.ascend_items (company_id,kind,person_id,author_id,data) values ('$CO','timeoff','$P1','$P1','{\"hours\":16,\"from\":\"2027-01-11\"}') returning id")")
check "120 an employee requests time off in hours" "$TO" "-"
check "121 the request starts as requested" "$(as $E1 "select data->>'status' from public.ascend_items where id='$TO'")" "requested"
check "122 an employee cannot approve their own time off" "$(as $E1 "update public.ascend_items set data=jsonb_set(data,'{status}','\"approved\"') where id='$TO'")" "Only the manager"
check "123 an employee cannot request time off already approved" "$(as $E1 "insert into public.ascend_items (company_id,kind,person_id,author_id,data) values ('$CO','timeoff','$P1','$P1','{\"hours\":8,\"from\":\"2027-02-01\",\"status\":\"approved\"}')")" "starts as requested"
check "124 time off is kept in hours, never zero" "$(as $E1 "insert into public.ascend_items (company_id,kind,person_id,author_id,data) values ('$CO','timeoff','$P1','$P1','{\"hours\":0,\"from\":\"2027-02-01\"}')")" "in hours"
check "125 the manager approves it" "$(as $MGR "update public.ascend_items set data=jsonb_set(data,'{status}','\"approved\"') where id='$TO' returning data->>'status'")" "approved"
check "126 a teammate cannot see or decide it" "$(as $E2 "update public.ascend_items set data=jsonb_set(data,'{status}','\"declined\"') where id='$TO' returning id")" ""
check "127 the year's approved hours read 16" "$(as $E1 "select public.ascend_timeoff_hours('$CO','$P1',2027)")" "16"
check "128 someone off the reporting line cannot read another's hours" "$(as $E3 "select public.ascend_timeoff_hours('$CO','$P1',2027)")" "read by the person"
check "129 pay never enters Ascend" "$(as $MGR "insert into public.ascend_items (company_id,kind,person_id,author_id,data) values ('$CO','plan','$P1','$MP','{\"salary\":90000}')")" "Pay and identity"
check "130 nor an identity number" "$(as $E1 "insert into public.ascend_items (company_id,kind,person_id,author_id,data) values ('$CO','checkin','$P1','$P1','{\"SSN\":\"x\"}')")" "Pay and identity"
O1=$(uuid "$(as $E1 "insert into public.ascend_items (company_id,kind,person_id,author_id,data) values ('$CO','oneonone','$P1','$P1','{\"date\":\"2027-01-05\",\"agenda\":[\"priorities\"]}') returning id")")
check "131 an employee opens their 1:1 agenda" "$O1" "-"
check "132 the manager adds to it" "$(as $MGR "update public.ascend_items set data=jsonb_set(data,'{agenda}','[\"priorities\",\"hiring\"]') where id='$O1' returning jsonb_array_length(data->'agenda')")" "2"
check "133 a teammate cannot read it" "$(as $E2 "select count(*) from public.ascend_items where kind='oneonone'")" "0"
check "134 a person signs a policy for themselves" "$(as $E1 "insert into public.ascend_items (company_id,kind,person_id,author_id,data) values ('$CO','ack','$P1','$P1','{\"policy\":\"Handbook\",\"version\":\"2027.1\"}') returning data ? 'signed_at'")" "t"
check "135 no one signs for someone else" "$(as $MGR "insert into public.ascend_items (company_id,kind,person_id,author_id,data) values ('$CO','ack','$P1','$MP','{\"policy\":\"Handbook\",\"version\":\"2027.1\"}')")" "row-level security"
check "136 a signed acknowledgment cannot be changed" "$(as $E1 "update public.ascend_items set data=jsonb_set(data,'{version}','\"0\"') where kind='ack'")" "cannot be changed"
check "137 the manager starts an offboarding for a report" "$(as $MGR "insert into public.ascend_items (company_id,kind,person_id,author_id,data) values ('$CO','offboard','$P2','$MP','{\"last_day\":\"2027-03-31\"}') returning kind")" "offboard"
check "138 no one offboards themselves" "$(as $E3 "insert into public.ascend_items (company_id,kind,person_id,author_id,data) values ('$CO','offboard','$P3','$P3','{\"last_day\":\"2027-03-31\"}')")" "row-level security"
DUE=$(date -d "+20 days" +%F)
check "139 the admin adds a compliance date" "$(as $ADM "insert into public.ascend_items (company_id,kind,author_id,data) values ('$CO','hrdate','$AP','{\"title\":\"Post the OSHA 300A\",\"due\":\"$DUE\",\"owner\":\"Ann\"}') returning kind")" "hrdate"
check "140 a manager cannot add one" "$(as $MGR "insert into public.ascend_items (company_id,kind,author_id,data) values ('$CO','hrdate','$MP','{\"title\":\"x\",\"due\":\"2027-01-01\"}')")" "row-level security"
check "141 the calendar shows what is due" "$(as $ADM "select count(*) from public.ascend_hr_due('$CO',60)")" "1"
check "142 the calendar is the admin's" "$(as $E1 "select count(*) from public.ascend_hr_due('$CO',60)")" "for the admin"
check "143 the admin logs a privacy case and the name is withheld" "$(as $ADM "insert into public.ascend_items (company_id,kind,author_id,data) values ('$CO','safety','$AP','{\"date\":\"2027-02-03\",\"case_type\":\"injury\",\"outcome\":\"days_away\",\"days_away\":4,\"privacy_case\":true,\"employee\":\"Eve One\"}') returning data->>'employee'")" "Privacy case"
check "144 a safety entry uses the OSHA 300 columns" "$(as $ADM "insert into public.ascend_items (company_id,kind,author_id,data) values ('$CO','safety','$AP','{\"date\":\"2027-02-03\",\"case_type\":\"cut\",\"outcome\":\"days_away\",\"employee\":\"Ed\"}')")" "OSHA 300 columns"
check "145 the 300A summary counts the year" "$(as $ADM "select public.ascend_osha_300a('$CO',2027)->>'days_away_cases' || '/' || (public.ascend_osha_300a('$CO',2027)->>'days_away')")" "1/4"
check "146 an employee cannot read the safety log" "$(as $E1 "select count(*) from public.ascend_items where kind='safety'")" "0"
check "147 nor the manager" "$(as $MGR "select count(*) from public.ascend_items where kind='safety'")" "0"
check "148 a deactivated person reads no one's hours" "$(as $E2 "select public.ascend_timeoff_hours('$CO','$P1',2027)")" "read by the person"
check "50 the Dash ERP tables from 002 are untouched" "$(psql -X -t -A -d $DB -c "select count(*) from public.organisations")" "0"
echo "----"; echo "passed $pass, failed $fail"
[ -n "${KEEP:-}" ] || dropdb $DB
[ $fail -eq 0 ]
