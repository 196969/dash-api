#!/bin/bash
# Item 635 · tests for 030 (Dash Publishing LLC as its own company in Dash Books, pub_to_books, ascend_people_to_books, the people summary for Dash CRM) on a local Postgres 16
# Item 616 · tests for 026 (an open counts only once the email is sent), on top of 024 and 025. Item 615 · tests for 025 (the hand-off flows back to the HOT Leads row), on top of the 024 tests. Item 613 · tests for 024 (HOT Leads on Dash Core: shared stages, touches, opens counted without signing in, the hand-off to Growth and CRM)
# and Supabase's default wide grants made BEFORE the migrations run, so the policies, revokes and guards are what refuse.
# Each test states its expected answer.
set -u
DB=dash_ties30_test; P="psql -X -q -v ON_ERROR_STOP=0 -d $DB"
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
for f in 013_dash_core.sql 014_dash_items.sql 015_mentorship.sql 016_client_portal.sql 017_books.sql 018_legal.sql 019_learning.sql 020_ascend_v6.sql 021_growth_and_gaps.sql 022_links_capture_sync_ascend.sql 023_cepo_legal_erp.sql 024_hotleads.sql 025_hotleads_back.sql 026_hotleads_armed.sql 027_paid_mirror_timing.sql 028_clicks_variants_owners.sql; do psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/$f" >/dev/null || { echo "$f FAILED"; exit 1; }; done
OP=00000000-0000-0000-0000-00000000000a; O1=00000000-0000-0000-0000-0000000000b1
declare -A MAIL=([$OP]=TEdick@dashriteadvisory.com [$O1]=owner@one.test)
pick(){ if grep -q ERROR <<<"$1"; then grep ERROR <<<"$1" | head -1; else grep -v '^$' <<<"$1" | tail -1; fi; }
as(){ local who=$1; shift; pick "$($P -t -A -c "begin; set local role authenticated; set local request.jwt.claim.sub = '$who'; set local request.jwt.claim.email = '$(tr A-Z a-z <<<"${MAIL[$who]}")'; $*; commit;" 2>&1)"; }
uuid(){ grep -oE '[0-9a-f]{8}-[0-9a-f-]{27}' <<<"$1" | head -1; }
sq(){ psql -X -t -A -d $DB -c "$1" 2>&1 | tail -1; }
pass=0; fail=0
check(){ local name=$1 got=$2 want=$3; if [[ "$got" == *"$want"* ]]; then pass=$((pass+1)); echo "PASS  $name"; else fail=$((fail+1)); echo "FAIL  $name  (got: $got | want: $want)"; fi; }
# The firm: Dash Ascend joined to Dash Core, holding Books. The publishing house, owned by the same person.
AC=$(uuid "$(as $OP "select public.ascend_create_company('DashRite Advisory LLC','full','tedick@dashriteadvisory.com','Timothy A. Edick')")")
as $OP "select public.ascend_claim()" >/dev/null
CC=$(sq "select core_company from public.ascend_companies where id='$AC'")
psql -X -q -d $DB -c "insert into public.dash_entitlements(company,product,tier,status) values ('$CC','books','pro','active') on conflict (company,product) do update set status='active'" >/dev/null
H=$(uuid "$(as $OP "select public.pub_create_house('Dash Publishing LLC','Dash Publishing','tedick@dashriteadvisory.com','Timothy A. Edick')")")
as $OP "select public.pub_claim()" >/dev/null
for n in 1 2; do psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/030_ties_publishing_ascend.sql" >/dev/null || { echo "030 FAILED (run $n)"; exit 1; }; done
PC=$(sq "select core_company from public.pub_houses where id='$H'")
check "1 the house is joined to its own company" "$(sq "select name from public.dash_companies where id='$PC'")" "Dash Publishing LLC"
check "2 it is not DashRite's company" "$([ "$PC" != "$CC" ] && echo apart)" "apart"
check "3 the new company holds Dash Books" "$(sq "select status from public.dash_entitlements where company='$PC' and product='books'")" "active"
check "4 run twice, still one Dash Publishing LLC" "$(sq "select count(*) from public.dash_companies where name='Dash Publishing LLC'")" "1"
check "5 the Chair owns it" "$(sq "select role from public.dash_members where company='$PC' and email='tedick@dashriteadvisory.com'")" "owner"
ME=$(sq "select id from public.pub_people where house_id='$H' and email='tedick@dashriteadvisory.com'")
T=$(uuid "$(as $OP "insert into public.pub_items(house_id,kind,entered_by,data) values ('$H','title','$ME','{\"title\":\"Couch Book One\",\"split\":50}') returning id")")
as $OP "insert into public.pub_items(house_id,kind,title_id,entered_by,data) values ('$H','sale','$T','$ME','{\"period\":\"2026-11\",\"channel\":\"KDP (Amazon)\",\"units\":12,\"amount\":41.5}')" >/dev/null
check "6 a royalty line becomes a Sent invoice in its own books" "$(sq "select data->>'status'||' '||(data->>'amount')||' '||(data->>'customer') from public.dash_items where company='$PC' and product='books' and kind='invoice'")" "Sent 41.5 KDP (Amazon)"
check "7 and never in DashRite's books" "$(sq "select count(*) from public.dash_items where company='$CC' and product='books' and kind='invoice'")" "0"
check "8 the invoice date is the month end" "$(sq "select data->>'date' from public.dash_items where company='$PC' and kind='invoice'")" "2026-11-30"
AU=$(uuid "$(as $OP "insert into public.pub_people(house_id,email,name,role) values ('$H','ann@author.test','Ann Author','author') returning id")")
as $OP "insert into public.pub_items(house_id,kind,entered_by,data) values ('$H','cost','$ME','{\"type\":\"author_payment\",\"what\":\"Author royalties paid\",\"author\":\"$AU\",\"amount\":25,\"date\":\"2026-12-01\",\"method\":\"Bank transfer\",\"for_period\":\"Q4 2026\"}')" >/dev/null
check "9 an author payment makes the author a 1099 supplier" "$(sq "select (data->>'contractor')||' '||(data->>'name') from public.dash_items where company='$PC' and kind='supplier'")" "true Ann Author"
check "10 and a Paid royalty bill" "$(sq "select data->>'status'||' '||(data->>'amount') from public.dash_items where company='$PC' and kind='bill' and data->>'ref' like 'Royalties%'")" "Paid 25"
as $OP "insert into public.pub_items(house_id,kind,title_id,entered_by,data) values ('$H','cost','$T','$ME','{\"what\":\"Cover design\",\"amount\":300,\"date\":\"2026-11-05\",\"vendor\":\"Studio\"}')" >/dev/null
check "11 a cost becomes a Paid bill" "$(sq "select count(*) from public.dash_items where company='$PC' and kind='bill' and data->>'ref' like 'Cover design%'")" "1"
as $OP "insert into public.pub_items(house_id,kind,title_id,entered_by,data) values ('$H','cost','$T','$ME','{\"type\":\"contract\",\"what\":\"Contract\",\"author\":\"$AU\",\"amount\":500}')" >/dev/null
check "12 a contract posts nothing" "$(sq "select count(*) from public.dash_items where company='$PC' and product='books' and kind <> 'qbomirror'")" "4"
check "13 each link is logged" "$(sq "select count(*) from public.dash_link_log where company='$PC' and rule='pub_to_books'")" "3"
as $OP "update public.ascend_people set title='Founder' where company_id='$AC' and email='tedick@dashriteadvisory.com'" >/dev/null
check "14 the owner is never put on payroll" "$(sq "select count(*) from public.dash_items where company='$CC' and kind='employee'")" "0"
as $OP "insert into public.ascend_people(company_id,email,name,access,worker_type) values ('$AC','fran@x.test','Fran Fractional','employee','fractional')" >/dev/null
as $OP "insert into public.ascend_people(company_id,email,name,access,worker_type) values ('$AC','ed@x.test','Erin Employee','employee','employee')" >/dev/null
check "15 a fractional added in Ascend is a 1099 supplier in Books" "$(sq "select data->>'name' from public.dash_items where company='$CC' and kind='supplier'")" "Fran Fractional"
check "16 an employee is on payroll with no rate" "$(sq "select (data->>'name')||' '||coalesce(data->>'rate','no rate') from public.dash_items where company='$CC' and kind='employee'")" "Erin Employee no rate"
as $OP "update public.ascend_people set title='Recruiter' where email='ed@x.test'" >/dev/null
check "17 a second change does not copy again" "$(sq "select count(*) from public.dash_items where company='$CC' and kind='employee'")" "1"
as $OP "insert into public.ascend_items(company_id,kind,person_id,author_id,data) values ('$AC','oneonone',(select id from public.ascend_people where email='ed@x.test'),public.ascend_me('$AC'),'{\"date\":\"2026-12-10\",\"status\":\"closed\",\"actions\":[{\"text\":\"x\",\"due\":\"2026-12-12\",\"done\":false}],\"next_on\":null}')" >/dev/null
S=$(as $OP "select public.dash_people_summary('$CC')")
check "18 Dash CRM reads the people summary" "$S" "\"joined\": true"
check "19 it counts the late action" "$S" "\"late_actions\": 1"
check "20 and the missing next date" "$S" "\"no_next\": 1"
check "21 a stranger cannot read it" "$(as $O1 "select public.dash_people_summary('$CC')")" "managers and above"
as $OP "select public.dash_link_set('$CC','ascend_people_to_books',false)" >/dev/null
as $OP "insert into public.ascend_people(company_id,email,name,access,worker_type) values ('$AC','off@x.test','Oscar Off','employee','contractor')" >/dev/null
check "22 switched off, the link writes nothing" "$(sq "select count(*) from public.dash_items where company='$CC' and kind='supplier'")" "1"
check "23 the publishing company is marked No QuickBooks" "$(sq "select public.dash_qbo_allowed('$PC')")" "f"
check "24 its Books records were never queued for QuickBooks" "$(sq "select count(*) from public.dash_items where company='$PC' and kind='qbomirror'")" "0"
check "25 no QuickBooks connection can be saved for it" "$(as $OP "select public.books_qbo_conn_put('$PC','sealedblob','123')")" "No QuickBooks for this company"
check "26 DashRite's Books still queue for QuickBooks" "$(sq "select public.dash_qbo_allowed('$CC')")" "t"
as $OP "insert into public.dash_items(company,product,kind,data) values ('$CC','books','bill','{\"ref\":\"Test bill\",\"amount\":10,\"status\":\"To pay\"}')" >/dev/null
check "27 a DashRite bill is queued for the mirror" "$(sq "select count(*) from public.dash_items where company='$CC' and kind='qbomirror' and data->>'kind'='bill'")" "1"
echo "RESULT $pass passed, $fail failed"
