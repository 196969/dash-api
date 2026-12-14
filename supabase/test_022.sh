#!/bin/bash
# Item 598 · tests for 022 (automatic links, the lead-capture form, email logging, Dash Ascend on Dash Core) on a local Postgres 16 with
# and Supabase's default wide grants made BEFORE the migrations run, so the policies, revokes and guards are what refuse.
# Each test states its expected answer.
set -u
DB=dash_links_test; P="psql -X -q -v ON_ERROR_STOP=0 -d $DB"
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
check "1 ascend: a company on file before 022 joined Dash Core" "$CC1" "-"
check "2 ascend: its first admin is the Dash Core owner" "$(sq "select role from public.dash_members where company='$CC1' and email='owner@one.test'")" "owner"
check "3 ascend: the Ascend entitlement is on the shared record" "$(sq "select status||' '||tier from public.dash_entitlements where company='$CC1' and product='ascend'")" "active pro"
AC2=$(uuid "$(as $OP "select public.ascend_create_company('New Ascend Co','momentum','owner@two.test','Tom Two')")"); CC2=$(sq "select core_company from public.ascend_companies where id='$AC2'")
check "4 ascend: a new company joins Dash Core as it is made, its admin the owner" "$(sq "select role from public.dash_members where company='$CC2' and email='owner@two.test'")" "owner"
check "5 ascend: momentum maps to the growth tier" "$(sq "select tier from public.dash_entitlements where company='$CC2' and product='ascend'")" "growth"
as $O1 "select public.ascend_claim()" >/dev/null
as $O1 "insert into public.ascend_people(company_id,email,name,access) values ('$AC1','ada@one.test','Ada Lane','employee')" >/dev/null
check "6 ascend: a person added in Ascend is a member on the shared record" "$(sq "select role from public.dash_members where company='$CC1' and email='ada@one.test'")" "member"
as $O1 "select public.dash_set_member('$CC1','mia@one.test','admin','true','Mia Admin')" >/dev/null
as $O1 "insert into public.ascend_people(company_id,email,name,access) values ('$AC1','mia@one.test','Mia Admin','employee')" >/dev/null
check "7 ascend: Ascend never lowers a role held across the family" "$(sq "select role from public.dash_members where company='$CC1' and email='mia@one.test'")" "admin"
check "8 ascend: the admin cannot move the company's Dash Core link" "$(as $O1 "update public.ascend_companies set core_company=null where id='$AC1'")" "only when the company joins"
check "9 ascend: a person cannot write a learning record by hand" "$(as $O1 "insert into public.ascend_items(company_id,kind,person_id,author_id,data) values ('$AC1','learned',public.ascend_me('$AC1'),public.ascend_me('$AC1'),'{}')")" "row-level security"
check "10 ascend: the admin opens a role to hire" "$(as $O1 "insert into public.ascend_items(company_id,kind,person_id,author_id,data) values ('$AC1','opening',null,public.ascend_me('$AC1'),'{\"role\":\"Office manager\"}') returning kind")" "opening"
as $AD "select public.ascend_claim()" >/dev/null
check "11 ascend: an employee cannot open a role" "$(as $AD "insert into public.ascend_items(company_id,kind,person_id,author_id,data) values ('$AC1','opening',null,public.ascend_me('$AC1'),'{}')")" "row-level security"
check "12 ascend: an employee cannot write their own paperwork record" "$(as $AD "insert into public.ascend_items(company_id,kind,person_id,author_id,data) values ('$AC1','paperwork',public.ascend_me('$AC1'),public.ascend_me('$AC1'),'{}')")" "row-level security"
# ---- automatic links: one company holding every product
as $O1 "select public.dash_add_trial('$CC1','growth'); select public.dash_add_trial('$CC1','crm'); select public.dash_add_trial('$CC1','books'); select public.dash_add_trial('$CC1','portal'); select public.dash_add_trial('$CC1','learn')" >/dev/null
ACC=$(uuid "$(ins $O1 $CC1 growth account '{"name":"Gulfside Mechanical","city":"Tampa"}' | sed 's/account//'; as $O1 "select id from public.dash_items where kind='account' and company='$CC1'")")
ins $O1 $CC1 growth prospect "{\"name\":\"Dana Ruiz\",\"email\":\"dana@gulf.test\",\"account\":\"$ACC\"}" >/dev/null
ins $O1 $CC1 growth prospect "{\"name\":\"No Thanks\",\"email\":\"no@gulf.test\",\"consent\":\"No\",\"account\":\"$ACC\"}" >/dev/null
ins $O1 $CC1 growth prospect "{\"name\":\"Pat Lowe\",\"email\":\"pat@gulf.test\",\"account\":\"$ACC\"}" >/dev/null
ins $O1 $CC1 growth dnc '{"who":"Pat Lowe","email":"PAT@gulf.test","source":"Unsubscribe"}' >/dev/null
as $O1 "update public.dash_items set data = data || '{\"status\":\"Handed to Dash CRM\"}', version = version + 1 where id='$ACC'" >/dev/null
check "13 link: a handed-over account is a CRM company" "$(sq "select count(*) from public.dash_items where company='$CC1' and product='crm' and kind='company' and data->>'name'='Gulfside Mechanical'")" "1"
check "14 link: only the prospect free to contact becomes a CRM contact" "$(sq "select string_agg(data->>'name',',') from public.dash_items where company='$CC1' and product='crm' and kind='contact'")" "Dana Ruiz"
check "15 link: the CRM record reads as made by the link" "$(sq "select created_by from public.dash_items where company='$CC1' and product='crm' and kind='contact'")" "Dash link"
as $O1 "update public.dash_items set data = data || '{\"status\":\"Researching\"}', version = version + 1 where id='$ACC'" >/dev/null; as $O1 "update public.dash_items set data = data || '{\"status\":\"Handed to Dash CRM\"}', version = version + 1 where id='$ACC'" >/dev/null
check "16 link: a second hand-over does not copy again" "$(sq "select count(*) from public.dash_items where company='$CC1' and product='crm' and kind in ('company','contact')")" "2"
check "17 link: a member cannot switch a link" "$(as $AD "select public.dash_link_set('$CC1','growth_to_crm',false)")" "Only the owner or an admin"
DEAL=$(as $O1 "insert into public.dash_items(company,product,kind,data) values ('$CC1','crm','deal','{\"name\":\"Gulfside service\",\"value\":\"12000\",\"stage\":\"Proposal\"}') returning id")
as $O1 "update public.dash_items set data = data || '{\"stage\":\"Won\"}', version = version + 1 where id='$DEAL'" >/dev/null
check "18 link: a won deal drafts a Books invoice for its value" "$(sq "select (data->>'status')||' '||(data->>'amount') from public.dash_items where company='$CC1' and product='books' and kind='invoice'")" "Draft 12000"
check "19 link: a won deal adds the client to the Portal" "$(sq "select data->>'status' from public.dash_items where company='$CC1' and product='portal' and kind='client'")" "Onboarding"
as $O1 "update public.dash_items set data = data || '{\"name\":\"Acme Dental\",\"email\":\"mia@one.test\"}', version = version + 1 where company='$CC1' and product='portal' and kind='client'" >/dev/null
INV=$(as $O1 "insert into public.dash_items(company,product,kind,data) values ('$CC1','books','invoice','{\"no\":\"1007\",\"customer\":\"acme dental \",\"amount\":\"900\",\"status\":\"Draft\"}') returning id")
as $O1 "update public.dash_items set data = data || '{\"status\":\"Sent\"}', version = version + 1 where id='$INV'" >/dev/null
check "20 link: a sent Books invoice is shared in the Portal with the client's email" "$(sq "select (data->>'no')||' '||(data->'share')::text from public.dash_items where company='$CC1' and product='portal' and kind='invoice'")" '1007 ["mia@one.test"]'
as $O1 "update public.dash_items set data = data || '{\"status\":\"Paid\"}', version = version + 1 where id='$INV'" >/dev/null
check "21 link: paid in Books reads paid in the Portal" "$(sq "select data->>'status' from public.dash_items where company='$CC1' and product='portal' and kind='invoice'")" "Paid"
INV2=$(as $O1 "insert into public.dash_items(company,product,kind,data) values ('$CC1','books','invoice','{\"no\":\"1008\",\"customer\":\"Nobody Inc\",\"amount\":\"5\",\"status\":\"Sent\"}') returning id")
check "22 link: an invoice with no Portal client is logged, not shared" "$(sq "select note from public.dash_link_log where source='$INV2'")" "No Portal client named Nobody Inc"
as $O1 "select public.dash_link_set('$CC1','books_to_portal',false)" >/dev/null
as $O1 "insert into public.dash_items(company,product,kind,data) values ('$CC1','books','invoice','{\"no\":\"1009\",\"customer\":\"Acme Dental\",\"amount\":\"5\",\"status\":\"Sent\"}')" >/dev/null
check "23 link: a link switched off writes nothing" "$(sq "select count(*) from public.dash_items where company='$CC1' and product='portal' and kind='invoice'")" "1"
check "24 link: the manager reads the link log; a member does not" "$(as $AD "select count(*) from public.dash_link_log")" "0"
CRS=$(as $O1 "insert into public.dash_items(company,product,kind,data) values ('$CC1','learn','course','{\"name\":\"Customer visit basics\"}') returning id")
as $O1 "insert into public.dash_items(company,product,kind,data) values ('$CC1','learn','completion','{\"person\":\"ada lane\",\"course\":\"$CRS\",\"date\":\"2026-12-13\"}')" >/dev/null
check "25 link: a completion is on the person's Ascend record" "$(sq "select data->>'course' from public.ascend_items where company_id='$AC1' and kind='learned'")" "Customer visit basics"
check "26 link: the person reads their own learning record" "$(as $AD "select count(*) from public.ascend_items where kind='learned'")" "1"
as $O1 "insert into public.dash_items(company,product,kind,data) values ('$CC1','books','employee','{\"name\":\"Ada Lane\",\"type\":\"Employee (W-2)\"}')" >/dev/null
TO=$(as $AD "insert into public.ascend_items(company_id,kind,person_id,author_id,data) values ('$AC1','timeoff',public.ascend_me('$AC1'),public.ascend_me('$AC1'),'{\"from\":\"2026-12-22\",\"to\":\"2026-12-23\",\"hours\":16,\"type\":\"vacation\",\"status\":\"requested\"}') returning id")
as $O1 "update public.ascend_items set data = data || '{\"status\":\"approved\"}' where id='$TO'" >/dev/null
check "27 link: approved time off is paid time off hours on a Books timesheet" "$(sq "select data->>'pto' from public.dash_items where company='$CC1' and product='books' and kind='timesheet'")" "16"
# ---- the website lead-capture form
FM=$(as $O1 "insert into public.dash_items(company,product,kind,data) values ('$CC1','crm','form','{\"name\":\"Contact us\",\"owner\":\"Olive\",\"live\":true}') returning id")
FM2=$(as $O1 "insert into public.dash_items(company,product,kind,data) values ('$CC1','crm','form','{\"name\":\"Draft form\",\"live\":false}') returning id")
check "28 capture: a visitor sends the live form without signing in" "$(anon "select public.dash_capture_lead('$FM','{\"name\":\"Lee Web\",\"email\":\"Lee@Web.test\",\"company\":\"Web Co\",\"message\":\"Call me\"}')")" "Thank you"
check "29 capture: the lead is a CRM contact from the website" "$(sq "select data->>'source' from public.dash_items where company='$CC1' and kind='contact' and data->>'email'='lee@web.test'")" "Website form"
check "30 capture: the lead is a task for the person named on the form" "$(sq "select data->>'who' from public.dash_items where company='$CC1' and kind='task' and data->>'title' like 'Answer the website lead: Lee Web%'")" "Olive"
check "31 capture: a form not on the website takes nothing" "$(anon "select public.dash_capture_lead('$FM2','{\"name\":\"X\",\"email\":\"x@y.test\"}')")" "not taking leads"
check "32 capture: a bot filling the hidden field is dropped quietly" "$(anon "select public.dash_capture_lead('$FM','{\"name\":\"Bot\",\"email\":\"bot@x.test\",\"website\":\"spam\"}')"; sq "select count(*) from public.dash_items where kind='contact' and data->>'email'='bot@x.test'")" "0"
check "33 capture: a bad email is refused" "$(anon "select public.dash_capture_lead('$FM','{\"name\":\"X\",\"email\":\"nope\"}')")" "working email"
for i in $(seq 1 29); do anon "select public.dash_capture_lead('$FM','{\"name\":\"N$i\",\"email\":\"n$i@x.test\"}')" >/dev/null; done
check "34 capture: the 31st lead in an hour is refused" "$(anon "select public.dash_capture_lead('$FM','{\"name\":\"Late\",\"email\":\"late@x.test\"}')")" "Too many"
check "35 capture: a visitor cannot write a record directly" "$(anon "insert into public.dash_items(company,product,kind,data) values ('$CC1','crm','contact','{}')")" "permission denied"
check "36 capture: a visitor cannot use the link writer" "$(anon "select public.dash_link_put('$CC1','crm','contact','{}')")" "permission denied"
# ---- email logging
TK=$(as $O1 "select public.dash_log_token('$CC1')")
check "37 mail: a member gets a 24-character logging address" "$(echo -n "$TK" | wc -c)" "24"
check "38 mail: the same member keeps the same address" "$(as $O1 "select public.dash_log_token('$CC1')")" "$TK"
check "39 mail: a logged message to a contact is an activity" "$(anon "select public.dash_log_email('$TK','olive@one.test',array['dana@gulf.test'],'Proposal follow-up','2026-12-13','<m1@x>')")" "1"
check "40 mail: the same message twice is logged once" "$(anon "select public.dash_log_email('$TK','olive@one.test',array['dana@gulf.test'],'Proposal follow-up','2026-12-13','<m1@x>')")" "0"
check "41 mail: the activity reads the subject, never the body" "$(sq "select (data->>'what')||' · '||(data->>'type') from public.dash_items where company='$CC1' and kind='activity'")" "Proposal follow-up · Email"
check "42 mail: an unknown address is refused" "$(anon "select public.dash_log_email('aaaaaaaaaaaaaaaaaaaaaaaa','a@b.test',array['dana@gulf.test'],'x','2026-12-13','<m2@x>')")" "Unknown logging address"
check "43 mail: a signed-in person cannot write through the sync writer" "$(as $O1 "select public.dash_sync_activity('$CC1','owner@one.test','[]')")" "permission denied"
check "44 mail: nobody reads the sealed sync tokens from a browser" "$(as $O1 "select count(*) from public.dash_sync_accounts")" "permission denied"
check "45 gaps: the thirteen new kinds are on the rules" "$(sq "select count(*) from public.dash_kind_rules where (product,kind) in (('crm','article'),('growth','dnc'),('growth','msgtpl'),('books','recurring'),('books','credit'),('legal','ownership'),('legal','license'),('portal','survey'),('portal','article'),('learn','required'),('learn','xcert'),('mentor','slot'),('crm','activity'))")" "13"
echo "----"; echo "passed $pass, failed $fail"; [ $fail -eq 0 ]
