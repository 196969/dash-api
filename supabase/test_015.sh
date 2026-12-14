#!/bin/bash
# Row-level security tests for 015 to 019, the products on Dash Core (Items 587 to 591) on a local Postgres 16, with Supabase's auth stand-ins
# and Supabase's default wide grants made BEFORE the migrations run, so the policies, revokes and guards are what refuse.
# Each test states its expected answer.
set -u
DB=dash_products_test; P="psql -X -q -v ON_ERROR_STOP=0 -d $DB"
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
psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/014_dash_items.sql" >/dev/null || { echo "014 FAILED"; exit 1; }
for f in 015_mentorship.sql 016_client_portal.sql 017_books.sql 018_legal.sql 019_learning.sql 020_ascend_v6.sql 021_growth_and_gaps.sql 022_links_capture_sync_ascend.sql 023_cepo_legal_erp.sql; do for n in 1 2; do psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/$f" >/dev/null || { echo "$f FAILED"; exit 1; }; done; done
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
# Client Portal: a client contact (guest) reads and writes only what is shared with their email
CP=$(uuid "$(as $O1 "select public.dash_start_trial('Firm','portal')")"); as $O1 "select public.dash_set_member('$CP','mia@one.test','guest')" >/dev/null
ins $O1 $CP portal message '{"text":"For Mia","share":["mia@one.test"]}' >/dev/null; ins $O1 $CP portal message '{"text":"For someone else","share":["x@else.test"]}' >/dev/null
check "1 portal: a client reads only the message shared with them" "$(as $MB "select string_agg(data->>'text',',') from public.dash_items")" "For Mia"
check "2 portal: a client does not read another client's message" "$(as $MB "select count(*) from public.dash_items where data->>'text'='For someone else'")" "0"
check "3 portal: a client sends a message on their own thread" "$(ins $MB $CP portal message '{"text":"Reply","share":["mia@one.test"]}')" "message"
check "4 portal: a client cannot change an invoice" "$(ins $MB $CP portal invoice '{"share":["mia@one.test"]}')" "row-level security"
check "5 portal: a client cannot read the client list" "$(as $O1 "select 1" >/dev/null; ins $O1 $CP portal client '{"name":"Acme","share":["mia@one.test"]}' >/dev/null; as $MB "select count(*) from public.dash_items where kind='client'")" "0"
# Books: staff add receipts only; payroll is the owner's and the payroll admin's
BK=$(uuid "$(as $O2 "select public.dash_start_trial('Two Books','books')")"); as $O2 "select public.dash_set_member('$BK','ada@one.test','member')" >/dev/null; as $O2 "select public.dash_set_member('$BK','mia@one.test','manager')" >/dev/null
check "6 books: staff add a receipt" "$(ins $AD $BK books receipt '{"vendor":"Office Depot","amount":"42"}')" "receipt"
check "7 books: staff cannot read invoices" "$(ins $O2 $BK books invoice '{"no":"1001"}' >/dev/null; as $AD "select count(*) from public.dash_items where kind='invoice'")" "0"
check "8 books: staff cannot add an invoice" "$(ins $AD $BK books invoice '{}')" "row-level security"
check "9 books: the bookkeeper cannot read the employee file" "$(ins $O2 $BK books employee '{"name":"Lee","type":"W-2"}' >/dev/null; as $MB "select count(*) from public.dash_items where kind='employee'")" "0"
check "10 books: the bookkeeper reads the payroll register totals" "$(ins $O2 $BK books payrun '{"period":"2027-01","gross":"5000"}' >/dev/null; as $MB "select count(*) from public.dash_items where kind='payrun'")" "1"
check "11 books: the bookkeeper cannot post a payroll register" "$(ins $MB $BK books payrun '{}')" "row-level security"
# Growth, Acquisitions and exits (Item 596, moved from Legal): a buyer (guest) reads only the data room documents shared with them, and asks questions
LG=$(uuid "$(as $O1 "select public.dash_start_trial('Firm Growth','growth')")"); as $O1 "select public.dash_set_member('$LG','mia@one.test','guest')" >/dev/null
ins $O1 $LG growth dataroom '{"name":"Financials 2026","share":["mia@one.test"]}' >/dev/null; ins $O1 $LG growth dataroom '{"name":"Payroll detail","share":[]}' >/dev/null; ins $O1 $LG growth transaction '{"name":"Sale of One Co"}' >/dev/null
check "12 growth: a buyer reads the shared data room document" "$(as $MB "select string_agg(data->>'name',',') from public.dash_items where kind='dataroom'")" "Financials 2026"
check "13 growth: a buyer does not read the transaction record" "$(as $MB "select count(*) from public.dash_items where kind='transaction'")" "0"
check "14 growth: a buyer asks a question" "$(ins $MB $LG growth question '{"q":"Customer concentration?","share":["mia@one.test"]}')" "question"
check "15 growth: a buyer cannot add a data room document" "$(ins $MB $LG growth dataroom '{"share":["mia@one.test"]}')" "row-level security"
# Learning and Development: a learner records a completion and a sign-off, never a certificate
LD=$(uuid "$(as $O2 "select public.dash_start_trial('Two Learn','learn')")"); as $O2 "select public.dash_set_member('$LD','ada@one.test','member')" >/dev/null
check "16 learn: a learner records a completion" "$(ins $AD $LD learn completion '{"course":"x"}')" "completion"
check "17 learn: a learner signs a procedure as read" "$(ins $AD $LD learn signoff '{"procedure":"x"}')" "signoff"
check "18 learn: a learner cannot issue a certificate" "$(ins $AD $LD learn certificate '{}')" "row-level security"
check "19 learn: a learner cannot change a course" "$(ins $AD $LD learn course '{}')" "row-level security"
# Mentorship: invitation only, the Chair's company holds it outright; a member reads sessions, not pairings
MT=$(uuid "$(as $OP "select public.dash_operator_company('Dash Mentorship','mentor')")"); as $OP "select public.dash_set_member('$MT','mia@one.test','member')" >/dev/null; as $OP "select public.dash_set_member('$MT','ada@one.test','manager')" >/dev/null
ins $OP $MT mentor pairing '{"seat":"AI and Automation"}' >/dev/null
check "20 mentor: no self-serve trial" "$(as $O1 "select public.dash_start_trial('M','mentor')")" "no self-serve trial"
check "21 mentor: a mentor logs a session" "$(ins $AD $MT mentor session '{"topic":"Week one"}')" "session"
check "22 mentor: a member reads sessions" "$(as $MB "select count(*) from public.dash_items where kind='session'")" "1"
check "23 mentor: a member does not read pairings" "$(as $MB "select count(*) from public.dash_items where kind='pairing'")" "0"
check "24 mentor: only the Chair issues a certificate" "$(ins $AD $MT mentor certificate '{}')" "row-level security"
check "25 mentor: the Chair issues a certificate" "$(ins $OP $MT mentor certificate '{"person":"Mia"}')" "certificate"
# Item 596 · Dash Growth on Dash Core, and the gap kinds
check "26 growth: the sign-up gate lets a new owner start a Dash Growth trial" "$(hk new@growth.test growth start)" "{}"
check "27 growth: a stranger without an invitation is refused" "$(hk stranger@growth.test growth '')" "not on a Dash company list"
GR=$(uuid "$(as $O2 "select public.dash_start_trial('Two Growth','growth')")"); as $O2 "select public.dash_set_member('$GR','ada@one.test','member')" >/dev/null
check "28 growth: the owner adds a target account" "$(ins $O2 $GR growth account '{"name":"Gulfside Mechanical"}')" "account"
check "29 growth: a member logs a touch" "$(ins $AD $GR growth touch '{"channel":"Email"}')" "touch"
check "30 growth: a member cannot open a sale or purchase" "$(ins $AD $GR growth transaction '{"name":"x"}')" "row-level security"
check "31 growth: a member does not read Acquisitions and exits" "$(ins $O2 $GR growth transaction '{"name":"Sale"}' >/dev/null; as $AD "select count(*) from public.dash_items where kind='transaction'")" "0"
check "32 legal: Transactions are no longer a Legal kind" "$(ins $O1 $LG legal transaction '{}')" "violates"
LG2=$(uuid "$(as $O1 "select public.dash_start_trial('One Legal','legal')")")
check "33 legal: the owner records an entity" "$(ins $O1 $LG2 legal entity '{"name":"One LLC","state":"Florida"}')" "entity"
check "34 legal: the owner records a privacy request" "$(ins $O1 $LG2 legal privacy '{"who":"A customer","kind":"Delete my data"}')" "privacy"
check "35 crm: a service case is a CRM kind" "$(psql -X -t -A -d $DB -c "select count(*) from public.dash_kind_rules where (product,kind) in (('crm','case'),('books','asset'),('books','claim'),('portal','papproval'),('portal','meeting'),('learn','lclass'),('learn','skill'),('mentor','mgoal'),('mentor','mfeedback'))")" "9"
check "36 growth: an operator can grant Dash Growth outright" "$(as $OP "select public.dash_operator_grant('$GR','growth','pro','active'); select tier from public.dash_entitlements where company='$GR' and product='growth'")" "pro"
echo "----"; echo "passed $pass, failed $fail"; [ $fail -eq 0 ]
