#!/bin/bash
# Item 599 · tests for 023 (the CEPO and Dash Legal across the ERP: new kinds, fourteen links, Ascend people records) on a local Postgres 16 with
# and Supabase's default wide grants made BEFORE the migrations run, so the policies, revokes and guards are what refuse.
# Each test states its expected answer.
set -u
DB=dash_cepo_test; P="psql -X -q -v ON_ERROR_STOP=0 -d $DB"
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
 ('00000000-0000-0000-0000-0000000000c2'),('00000000-0000-0000-0000-0000000000d9'),('00000000-0000-0000-0000-0000000000e1');
SQL
D=$(dirname "$0")
for f in schema.sql 002_erp_foundation.sql 003_webhook_events.sql 004_ascend.sql 005_ascend_v2.sql 006_publishing.sql 007_ascend_v3.sql 008_ascend_v4.sql 009_publishing_signup.sql 010_ascend_v5.sql 011_ascend_ms_verified.sql 012_ascend_push.sql; do psql -X -q -d $DB -f "$D/$f" >/dev/null 2>&1; done
psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/013_dash_core.sql" >/dev/null || { echo "013 FAILED"; exit 1; }
psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/014_dash_items.sql" >/dev/null || { echo "014 FAILED"; exit 1; }
for f in 015_mentorship.sql 016_client_portal.sql 017_books.sql 018_legal.sql 019_learning.sql 020_ascend_v6.sql 021_growth_and_gaps.sql; do for n in 1 2; do psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/$f" >/dev/null || { echo "$f FAILED"; exit 1; }; done; done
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
ins(){ local who=$1 c=$2 p=$3 k=$4 d=$5; as $who "insert into public.dash_items(company,product,kind,data) values ('$c','$p','$k','$d') returning kind"; }
# An Ascend company set up before 022 runs, so the migration's join of existing companies is proved.
AC1=$(uuid "$(as $OP "select public.ascend_create_company('Old Ascend Co','full','owner@one.test','Olive Owner')")")
for n in 1 2; do psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/022_links_capture_sync_ascend.sql" >/dev/null || { echo "022 FAILED"; exit 1; }; done
sq(){ psql -X -t -A -d $DB -c "$1" 2>&1 | tail -1; }
# ---- Dash Ascend on Dash Core
CC1=$(sq "select core_company from public.ascend_companies where id='$AC1'")
for n in 1 2; do psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/023_cepo_legal_erp.sql" >/dev/null || { echo "023 FAILED"; exit 1; }; done
sq(){ psql -X -t -A -d $DB -c "$1" 2>&1 | tail -1; }
ains(){ local who=$1 k=$2 pid=$3 d=$4; as $who "insert into public.ascend_items(company_id,kind,person_id,author_id,data) values ('$AC1','$k',$pid,public.ascend_me('$AC1'),'$d') returning id"; }
CC1=$(sq "select core_company from public.ascend_companies where id='$AC1'")
as $O1 "select public.ascend_claim()" >/dev/null
as $O1 "insert into public.ascend_people(company_id,email,name,access) values ('$AC1','ada@one.test','Ada Lane','employee')" >/dev/null
as $AD "select public.ascend_claim()" >/dev/null
ADA=$(sq "select id from public.ascend_people where company_id='$AC1' and email='ada@one.test'")
as $O1 "select public.dash_add_trial('$CC1','growth'); select public.dash_add_trial('$CC1','crm'); select public.dash_add_trial('$CC1','books'); select public.dash_add_trial('$CC1','portal'); select public.dash_add_trial('$CC1','learn'); select public.dash_add_trial('$CC1','legal')" >/dev/null; sq "insert into public.dash_entitlements(company,product,status,tier) values ('$CC1','mentor','active','pro') on conflict do nothing" >/dev/null
check "1 kinds: the twenty-two new kinds are on the rules" "$(sq "select count(*) from public.dash_kind_rules where kind in ('stateline','gate','memo','counsel','classify','policystep','cepo','workforce','succession','hrplan','raci','empdoc','hirecamp','applicant','paychange','finalpay','tna','devpath','buddy','search','advisory','staffing')")" "22"
check "2 links: the link settings read twenty rules" "$(as $O1 "select jsonb_array_length(public.dash_links_read('$CC1')->'rules')")" "20"
check "3 links: an unknown link cannot be switched" "$(as $O1 "select public.dash_link_set('$CC1','nonsense',true)")" "Unknown link"
# ---- Dash Legal: privacy of the people and counsel records
ins $O1 $CC1 legal memo '{"q":"Is our noncompete enforceable in Texas?","who":"Needs counsel"}' >/dev/null
check "4 legal: the owner reads a counsel memo" "$(as $O1 "select count(*) from public.dash_items where kind='memo'")" "1"
check "5 legal: a member does not read counsel memos" "$(as $AD "select count(*) from public.dash_items where kind='memo'")" "0"
check "6 books: a member cannot write a pay change" "$(ins $AD $CC1 books paychange '{"person":"Ada Lane"}')" "row-level security"
# ---- crm_staffing_to_legal
ins $O1 $CC1 crm staffing '{"role":"Field technician","state":"Georgia","quarter":"2027 Q1","need":"2"}' >/dev/null
check "7 link: people needed on signed work are a workforce line, its state Blind" "$(sq "select (data->>'role')||' '||(data->>'need')||' '||(data->>'cleared') from public.dash_items where company='$CC1' and product='legal' and kind='workforce'")" "Field technician 2 Blind"
for a in 'Employer registration' 'Wage and hour' 'Hiring laws' 'Notices and posters'; do ins $O1 $CC1 legal stateline "{\"state\":\"Florida\",\"area\":\"$a\",\"req\":\"Read\",\"src\":\"https://example.gov\",\"verified\":\"2026-12-13\",\"status\":\"Met\"}" >/dev/null; done
ins $O1 $CC1 crm staffing '{"role":"Coordinator","state":"Florida","quarter":"2027 Q1","need":"1"}' >/dev/null
check "8 link: a state whose employer lines are all verified reads cleared" "$(sq "select data->>'cleared' from public.dash_items where company='$CC1' and kind='workforce' and data->>'role'='Coordinator'")" "Yes"
# ---- legal_workforce_to_ascend
WF=$(sq "select id from public.dash_items where company='$CC1' and kind='workforce' and data->>'role'='Coordinator'")
as $O1 "update public.dash_items set data = data || '{\"open\":\"Open the role in Ascend\"}', version = version + 1 where id='$WF'" >/dev/null
check "9 link: a workforce line opened in Ascend is an open role there" "$(sq "select (data->>'status')||' '||(data->>'source') from public.ascend_items where company_id='$AC1' and kind='opening' and data->>'role'='Coordinator'")" "Open Dash Legal workforce plan"
# ---- growth_applicant_to_ascend
APP=$(as $O1 "insert into public.dash_items(company,product,kind,data) values ('$CC1','growth','applicant','{\"name\":\"Rae Fox\",\"role\":\"coordinator\",\"status\":\"New\"}') returning id")
as $O1 "update public.dash_items set data = data || '{\"status\":\"Send to hiring\"}', version = version + 1 where id='$APP'" >/dev/null
check "10 link: a Growth applicant sent to hiring is on the Ascend role" "$(sq "select data->'applicants'->0->>'name' from public.ascend_items where company_id='$AC1' and kind='opening' and data->>'role'='Coordinator'")" "Rae Fox"
APP2=$(as $O1 "insert into public.dash_items(company,product,kind,data) values ('$CC1','growth','applicant','{\"name\":\"Lee Moss\",\"role\":\"Astronaut\",\"status\":\"Send to hiring\"}') returning id")
check "11 link: an applicant for a role not open is logged, not placed" "$(sq "select note from public.dash_link_log where source='$APP2'")" "No open Ascend role named Astronaut"
# ---- ascend_hire_onboard and ascend_hire_books
OPN=$(sq "select id from public.ascend_items where company_id='$AC1' and kind='opening' and data->>'role'='Coordinator'")
as $O1 "update public.ascend_items set data = jsonb_set(data,'{applicants}','[{\"name\":\"Rae Fox\",\"stage\":\"Hired\"}]') where id='$OPN'" >/dev/null
check "12 link: a hire is assigned onboarding training" "$(sq "select (data->>'who')||' · '||(select data->>'name' from public.dash_items c where c.id::text = r.data->>'course') from public.dash_items r where company='$CC1' and product='learn' and kind='required'")" "Rae Fox · New-hire onboarding"
check "13 link: a hire gets a buddy request in Mentorship" "$(sq "select (data->>'newhire')||' '||(data->>'status') from public.dash_items where company='$CC1' and product='mentor' and kind='buddy'")" "Rae Fox Needed"
check "14 link: a hire is on Books payroll with no rate" "$(sq "select (data->>'name')||' '||coalesce(data->>'rate','no rate') from public.dash_items where company='$CC1' and product='books' and kind='employee'")" "Rae Fox no rate"
as $O1 "update public.ascend_items set data = data || '{\"team\":\"Ops\"}' where id='$OPN'" >/dev/null
check "15 link: a later change to the role does not hire twice" "$(sq "select count(*) from public.dash_items where company='$CC1' and product in ('learn','mentor','books') and kind in ('required','buddy','employee')")" "3"
# ---- Ascend people records and their privacy
check "16 ascend: a person cannot place themselves on skill-will" "$(ains $AD skillwill "'$ADA'" '{"skill":"High","will":"High"}')" "row-level security"
check "17 ascend: the admin places a person on skill-will" "$(ains $O1 skillwill "'$ADA'" '{"skill":"High","will":"Low","approach":"Excite"}' >/dev/null; sq "select count(*) from public.ascend_items where kind='skillwill'")" "1"
check "18 ascend: the person always reads their own placement" "$(as $AD "select data->>'will' from public.ascend_items where kind='skillwill'")" "Low"
check "19 ascend: a placement needs High or Low" "$(ains $O1 skillwill "'$ADA'" '{"skill":"Medium","will":"High"}')" "High or Low"
ains $O1 pip "'$ADA'" '{"step":"5 Plan made together","shared":"2026-12-13"}' >/dev/null
check "20 ascend: the person reads their own improvement plan" "$(as $AD "select count(*) from public.ascend_items where kind='pip'")" "1"
ains $O1 exitint "'$ADA'" '{"reason":"Growth and career"}' >/dev/null
check "21 ascend: an exit interview is read by the admin" "$(as $O1 "select count(*) from public.ascend_items where kind='exitint'")" "1"
check "22 ascend: the person does not read their exit interview" "$(as $AD "select count(*) from public.ascend_items where kind='exitint'")" "0"
check "23 ascend: an employee cannot record a promotion" "$(ains $AD promo "'$ADA'" '{"type":"Vertical"}')" "row-level security"
check "24 ascend: an applicant score outside 1 to 5 is refused" "$(ains $O1 score null '{"s1":"6","s2":"3","s3":"3","s4":"3","s5":"3"}')" "scored 1 to 5"
check "25 ascend: pay never enters an Ascend record" "$(ains $O1 promo "'$ADA'" '{"type":"Vertical","salary":"90000"}')" "not kept in Dash Ascend"
# ---- the Ascend links
ains $O1 onboard "'$ADA'" '{"state":"Florida","phase":"Week one"}' >/dev/null
check "26 link: a start in a verified state clears the legal gate" "$(sq "select data->>'outcome' from public.dash_items where company='$CC1' and kind='gate' and data->>'action'='Hiring an employee' and data->>'states'='Florida'")" "Cleared"
ains $O1 onboard "'$ADA'" '{"state":"Texas","phase":"Week one"}' >/dev/null
check "27 link: a start in a Blind state needs counsel" "$(sq "select data->>'outcome' from public.dash_items where company='$CC1' and kind='gate' and data->>'states'='Texas'")" "Needs counsel"
ains $O1 annual "'$ADA'" '{"cycle":"2026","signed":"2026-12-13","dev":"Lead the Q1 client onboarding"}' >/dev/null
check "28 link: a signed review's development plan is a learning path" "$(sq "select (data->>'who')||' · '||(data->>'path') from public.dash_items where company='$CC1' and kind='devpath'")" "Ada Lane · Lead the Q1 client onboarding"
ains $O1 promo "'$ADA'" '{"type":"Vertical","from":"Coordinator","to":"Lead","status":"Approved","date":"2027-01-04"}' >/dev/null
check "29 link: an approved promotion is a pay change for the owner" "$(sq "select (data->>'to')||' '||(data->>'status') from public.dash_items where company='$CC1' and kind='paychange'")" "Lead For the owner"
ains $O1 stay "'$ADA'" '{"risk":"High","role":"Client lead"}' >/dev/null
check "30 link: a high flight risk opens a succession line" "$(sq "select (data->>'role')||' '||(data->>'ready') from public.dash_items where company='$CC1' and kind='succession'")" "Client lead None named"
as $O1 "insert into public.ascend_items(company_id,kind,person_id,author_id,data) values ('$AC1','offboard','$ADA',public.ascend_me('$AC1'),'{\"last_day\":\"2027-01-15\",\"steps\":[]}')" >/dev/null
check "31 link: an offboarding is a final-pay line in Books" "$(sq "select (data->>'last_day')||' '||(data->>'status') from public.dash_items where company='$CC1' and kind='finalpay'")" "2027-01-15 To prepare"
# ---- the Legal links
POL=$(as $O1 "insert into public.dash_items(company,product,kind,data) values ('$CC1','legal','policystep','{\"policy\":\"Remote work\",\"states\":\"Florida\"}') returning id")
as $O1 "update public.dash_items set data = data || '{\"published\":\"2026-12-13\"}', version = version + 1 where id='$POL'" >/dev/null
check "32 link: a published policy is an acknowledgment date in Ascend" "$(sq "select data->>'title' from public.ascend_items where company_id='$AC1' and kind='hrdate'")" "Collect acknowledgments: Remote work"
SL=$(sq "select id from public.dash_items where company='$CC1' and kind='stateline' and data->>'area'='Hiring laws'")
as $O1 "update public.dash_items set data = data || '{\"req\":\"Changed\"}', version = version + 1 where id='$SL'" >/dev/null
as $O1 "update public.dash_items set data = data || '{\"req\":\"Changed again\"}', version = version + 1 where id='$SL'" >/dev/null
check "33 link: each change to a requirement opens a gate check" "$(sq "select count(*) from public.dash_items where company='$CC1' and kind='gate' and data->>'action'='A requirement changed'")" "2"
ins $O1 $CC1 legal privacy '{"who":"Pat Lowe","email":"PAT@gulf.test","kind":"Stop contacting me"}' >/dev/null
check "34 link: a stop-contacting request is on the do-not-contact list" "$(sq "select (data->>'email')||' '||(data->>'source') from public.dash_items where company='$CC1' and kind='dnc'")" "pat@gulf.test Privacy request"
ins $O1 $CC1 portal advisory '{"deliv":"Succession plan"}' >/dev/null
check "35 link: an HR advisory request is a CRM task" "$(sq "select data->>'title' from public.dash_items where company='$CC1' and product='crm' and kind='task'")" "HR advisory request: Succession plan"
as $O1 "select public.dash_link_set('$CC1','portal_advisory_to_crm',false)" >/dev/null
ins $O1 $CC1 portal advisory '{"deliv":"Report pack"}' >/dev/null
check "36 link: a link switched off writes nothing" "$(sq "select count(*) from public.dash_items where company='$CC1' and product='crm' and kind='task'")" "1"
check "37 link: every new link's record reads as made by the link" "$(sq "select string_agg(distinct created_by, ',') from public.dash_items where company='$CC1' and kind in ('workforce','required','buddy','paychange','finalpay','succession','devpath','dnc')")" "Dash link"
check "38 link: a member cannot use the link writer" "$(as $AD "select public.dash_link_put('$CC1','legal','gate','{}')")" "permission denied"
echo "----"; echo "passed $pass, failed $fail"; [ $fail -eq 0 ]
