#!/bin/bash
# Item 667 · tests for 043 (one reading of every app for the owner; working folders), on top of every 024-042 test.
# Item 666 · tests for 042 (the Chair is Owner in every app), on top of every 024-041 test.
# Item 665 · tests for 041 (Dash Growth, Dash Legal, a leader's notes), on top of every 024-040 test.
# Item 664 · tests for 040 (Dash Learning and Development and Dash Mentorship stand alone), on top of every 024-039 test.
# Item 661 · tests for 039 (receipts and journal entries join the QuickBooks queue; what was entered by hand is marked).
# Item 658 · tests for 038 (three more survey questions), on top of every earlier test.
# Item 649 · tests for 037 (offers, follow-ups, runbooks, playbook paths). Item 648 · tests for 036 (files on Dash Ascend and Dash Publishing records follow the record). Item 646 · tests for 035 (files on records follow the record's rules). Item 645 · tests for 034 (a person changes their own name, nothing else). Item 643 · tests for 033 (Dash Books stands alone: setting and close kinds, closed months enforced in the database), on top of every 024-032 test.
# Item 642 · tests for 032 (Dash Raptor stands alone: four new kinds, DashRite holds crm, the standalone stage names move HOT Leads rows back), on top of every 024-031 test.
# Item 641 · tests for 031 (Dash CRM is now Dash Raptor), on top of every 024-028 test, with 030 run before it (029 names the live company and is not run here).
# Item 618 · tests for 028 (clicks, variants, row owners), on top of every 024-027 test. Item 617 · tests for 027 (Paid -> Client, the QuickBooks mirror queue, cost by market, minutes per touch), on top of every 024-026 test.
# Item 616 · tests for 026 (an open counts only once the email is sent), on top of 024 and 025. Item 615 · tests for 025 (the hand-off flows back to the HOT Leads row), on top of the 024 tests. Item 613 · tests for 024 (HOT Leads on Dash Core: shared stages, touches, opens counted without signing in, the hand-off to Growth and CRM)
# and Supabase's default wide grants made BEFORE the migrations run, so the policies, revokes and guards are what refuse.
# Each test states its expected answer.
set -u
DB=dash_fi43_test; P="psql -X -q -v ON_ERROR_STOP=0 -d $DB"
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
psql -X -q -d $DB <<'SQL' 2>/dev/null
create schema storage;
create table storage.buckets (id text primary key, name text, public boolean default false, file_size_limit bigint);
create table storage.objects (id uuid primary key default gen_random_uuid(), bucket_id text references storage.buckets(id), name text, owner uuid default auth.uid(), metadata jsonb, created_at timestamptz default now());
alter table storage.objects enable row level security;
grant usage on schema storage to anon, authenticated; grant all on storage.objects to anon, authenticated; grant select on storage.buckets to anon, authenticated;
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
for n in 1 2; do psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/024_hotleads.sql" >/dev/null || { echo "024 FAILED"; exit 1; }; done
for n in 1 2; do psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/026_hotleads_armed.sql" >/dev/null || { echo "026 FAILED"; exit 1; }; done
# ---- shared stages
R1=$(as $O1 "select public.hl_stage_put('$CC1','georgia.html','4','Cooks Pest Control','Reached')")
check "1 stage: a member sets a row's stage" "$R1" '"stage": "Reached"'
as $O1 "select public.hl_stage_put('$CC1','georgia.html','4','Cooks Pest Control','Replied')" >/dev/null
check "2 stage: the same row is updated, never duplicated" "$(sq "select count(*)||' '||max(data->>'stage') from public.dash_items where company='$CC1' and kind='hlrow'")" "1 Replied"
check "3 stage: a second person on another device reads it" "$(as $AD "select data->>'stage' from public.dash_items where company='$CC1' and kind='hlrow'")" "Replied"
check "4 stage: a stale write is refused" "$(as $O1 "select public.hl_stage_put('$CC1','georgia.html','4','Cooks Pest Control','Meeting',null,1)")" "Stale write refused"
check "5 stage: an unknown stage is refused" "$(as $O1 "select public.hl_stage_put('$CC1','georgia.html','4','Cooks Pest Control','Maybe')")" "Unknown stage"
check "6 stage: a bad page name is refused" "$(as $O1 "select public.hl_stage_put('$CC1','../x','4','X','New')")" "named by its page"
check "7 stage: a stranger reads nothing" "$(as $ST "select count(*) from public.dash_items where kind='hlrow'")" "0"
check "8 stage: a stranger cannot write into the firm" "$(as $ST "select public.hl_stage_put('$CC1','georgia.html','9','X','New')")" "ERROR"
check "9 stage: anonymous cannot call it" "$(anon "select public.hl_stage_put('$CC1','georgia.html','9','X','New')")" "permission denied"
# ---- touches and opens
T=$(as $O1 "select public.hl_touch_log('$CC1','georgia.html','4',2,'email','Brian@CooksPest.com','2026-12-15')")
check "10 touch: a touch returns its open token" "$T" "-"
check "11 touch: the address is kept only as a hash" "$(sq "select (data ? 'addr_hash')::text||' '||(data::text ilike '%cookspest%')::text from public.dash_items where kind='hltouch'")" "true false"
check "12 touch: a seventh touch is refused" "$(as $O1 "select public.hl_touch_log('$CC1','georgia.html','4',7,'email')")" "numbered 1 to 6"
check "13a open: a draft's image answers before the send" "$(anon "select public.hl_open('$T')")" "t"
check "13b open: the sender viewing the draft counts no open" "$(sq "select data->>'opens' from public.dash_items where kind='hltouch'")" "0"
check "13c arm: anonymous cannot mark a touch sent" "$(anon "select public.hl_arm('$CC1','georgia.html','4',2)")" "permission denied"
check "13d arm: a stranger cannot mark a firm's touch sent" "$(as $ST "select public.hl_arm('$CC1','georgia.html','4',2)")" "f"
check "13e arm: a member marks the touch sent" "$(as $O1 "select public.hl_arm('$CC1','georgia.html','4',2,now()-interval '1 minute')")" "t"
check "13f arm: an armed touch is never armed again" "$(as $O1 "select public.hl_arm('$CC1','georgia.html','4',2)")" "f"
check "13 open: after the send the image counts an open without signing in" "$(anon "select public.hl_open('$T')")" "t"
anon "select public.hl_open('$T')" >/dev/null
check "14 open: a repeat inside a minute is the same open" "$(sq "select data->>'opens' from public.dash_items where kind='hltouch'")" "1"
check "15 open: an unknown token counts nothing" "$(anon "select public.hl_open('00000000-0000-0000-0000-000000000000')")" "f"
check "16 open: a malformed token counts nothing" "$(anon "select public.hl_open('x'' or 1=1 --')")" "f"
check "17 open: anonymous still reads no records" "$(anon "select count(*) from public.dash_items")" "permission denied"
# ---- hand-off: HOT Leads → Growth → CRM
A=$(as $O1 "select public.hl_handoff('$CC1','georgia.html','4','{\"company\":\"Cooks Pest Control\",\"dm\":\"Brian Cook\",\"title\":\"President\",\"email\":\"brian@cookspest.com\",\"city\":\"Decatur\",\"state\":\"AL\"}')")
check "18 hand-off: a Growth account is marked Handed to Dash CRM" "$(sq "select data->>'status' from public.dash_items where company='$CC1' and kind='account'")" "Handed to Dash CRM"
check "19 hand-off: the CRM company exists" "$(sq "select data->>'name' from public.dash_items where company='$CC1' and product='crm' and kind='company'")" "Cooks Pest Control"
check "20 hand-off: the decision maker is a CRM contact" "$(sq "select data->>'email' from public.dash_items where company='$CC1' and product='crm' and kind='contact'")" "brian@cookspest.com"
check "21 hand-off: the HOT Leads row reads Handed to Dash CRM" "$(sq "select data->>'stage' from public.dash_items where company='$CC1' and kind='hlrow'")" "Handed to Dash CRM"
as $O1 "select public.hl_handoff('$CC1','georgia.html','4','{\"company\":\"Cooks Pest Control\",\"dm\":\"Brian Cook\"}')" >/dev/null
check "22 hand-off: a second hand-off adds no duplicate" "$(sq "select count(*) from public.dash_items where company='$CC1' and kind in ('account','prospect')")" "2"
check "23 hand-off: the CRM contact is not duplicated" "$(sq "select count(*) from public.dash_items where company='$CC1' and product='crm' and kind='contact'")" "1"
for n in 1 2; do psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/025_hotleads_back.sql" >/dev/null || { echo "025 FAILED"; exit 1; }; done
CO=$(sq "select id from public.dash_items where company='$CC1' and product='crm' and kind='company'")
stage(){ sq "select data->>'stage' from public.dash_items where company='$CC1' and kind='hlrow'"; }
DL=$(uuid "$(as $O1 "insert into public.dash_items(company,product,kind,data) values ('$CC1','crm','deal','{\"name\":\"Cooks first look\",\"company\":\"$CO\",\"stage\":\"Lead\"}') returning id")")
check "24 back: a new deal at Lead does not move the row" "$(stage)" "Handed to Dash CRM"
as $O1 "update public.dash_items set data=data||'{\"stage\":\"Qualified\"}' , version=version+1 where id='$DL'" >/dev/null
check "25 back: Qualified does not move a handed row backward" "$(stage)" "Handed to Dash CRM"
as $O1 "update public.dash_items set data=data||'{\"stage\":\"Proposal\"}' , version=version+1 where id='$DL'" >/dev/null
check "26 back: Proposal holds (same rank as handed)" "$(stage)" "Handed to Dash CRM"
PC=$(uuid "$(as $O1 "insert into public.dash_items(company,product,kind,data) values ('$CC1','legal','contract','{\"name\":\"Engagement\",\"party\":\"Cooks Pest Control\",\"type\":\"Customer\",\"status\":\"Draft\"}') returning id")")
as $O1 "insert into public.dash_items(company,product,kind,data) values ('$CC1','legal','signature','{\"contract\":\"$PC\",\"signer\":\"Brian Cook\",\"status\":\"Requested\"}')" >/dev/null
SG=$(sq "select id from public.dash_items where company='$CC1' and kind='signature'")
as $O1 "update public.dash_items set data=data||'{\"status\":\"Signed\"}' , version=version+1 where id='$SG'" >/dev/null
check "27 back: an e-signature on the contract moves the row to Won" "$(stage)" "Won"
as $O1 "update public.dash_items set data=data||'{\"stage\":\"Lost\"}' , version=version+1 where id='$DL'" >/dev/null
check "28 back: Lost never overwrites Won" "$(stage)" "Won"
check "29 back: every move is in the link log" "$(sq "select count(*) from public.dash_link_log where company='$CC1' and rule='hl_back'")" "1"
as $O1 "select public.hl_stage_put('$CC1','texas.html','7','Acme Drill','Reached')" >/dev/null
CL=$(uuid "$(as $O1 "insert into public.dash_items(company,product,kind,data) values ('$CC1','portal','client','{\"name\":\"Acme Drill\",\"status\":\"Onboarding\"}') returning id")")
MT=$(uuid "$(as $O1 "insert into public.dash_items(company,product,kind,data) values ('$CC1','portal','meeting','{\"client\":\"$CL\",\"topic\":\"First look\",\"status\":\"Requested\"}') returning id")")
as $O1 "update public.dash_items set data=data||'{\"status\":\"Booked\"}' , version=version+1 where id='$MT'" >/dev/null
check "30 back: a booked meeting moves the row to Meeting" "$(sq "select data->>'stage' from public.dash_items where company='$CC1' and kind='hlrow' and data->>'company'='Acme Drill'")" "Meeting"
CO2=$(uuid "$(as $O1 "insert into public.dash_items(company,product,kind,data) values ('$CC1','crm','company','{\"name\":\"Acme Drill\"}') returning id")")
as $O1 "insert into public.dash_items(company,product,kind,data) values ('$CC1','crm','deal','{\"name\":\"Acme\",\"company\":\"$CO2\",\"stage\":\"Negotiation\"}')" >/dev/null
check "31 back: a deal in Negotiation moves Meeting to Proposal" "$(sq "select data->>'stage' from public.dash_items where company='$CC1' and kind='hlrow' and data->>'company'='Acme Drill'")" "Proposal"
check "32 back: a stranger cannot call the mover" "$(as $ST "select public.hl_back_move('$CC1','Acme Drill','Won','x')")" "permission denied"
check "33 back: no other firm's rows are touched" "$(sq "select count(*) from public.dash_items where kind='hlrow' and company<>'$CC1'")" "0"
for n in 1 2; do psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/027_paid_mirror_timing.sql" >/dev/null || { echo "027 FAILED"; exit 1; }; done
# ---- 027 · Paid -> Client
check "34 027: the earlier rulings still hold (Won stays Won after 027)" "$(sq "select data->>'stage' from public.dash_items where company='$CC1' and kind='hlrow' and data->>'company'='Cooks Pest Control'")" "Won"
INV=$(uuid "$(as $O1 "insert into public.dash_items(company,product,kind,data) values ('$CC1','books','invoice','{\"no\":\"INV-1001\",\"customer\":\"Acme Drill\",\"amount\":\"4500\",\"status\":\"Sent\"}') returning id")")
check "35 paid: a sent invoice does not move the row" "$(sq "select data->>'stage' from public.dash_items where company='$CC1' and kind='hlrow' and data->>'company'='Acme Drill'")" "Proposal"
as $O1 "update public.dash_items set data=data||'{\"status\":\"Paid\"}', version=version+1 where id='$INV'" >/dev/null
check "36 paid: an invoice marked Paid moves the row to Client" "$(sq "select data->>'stage' from public.dash_items where company='$CC1' and kind='hlrow' and data->>'company'='Acme Drill'")" "Client"
as $O1 "insert into public.dash_items(company,product,kind,data) values ('$CC1','crm','deal','{\"name\":\"Acme 2\",\"company\":\"$CO2\",\"stage\":\"Lost\"}')" >/dev/null
check "37 paid: Lost never overwrites Client" "$(sq "select data->>'stage' from public.dash_items where company='$CC1' and kind='hlrow' and data->>'company'='Acme Drill'")" "Client"
check "38 paid: a member may set Client by hand" "$(as $O1 "select public.hl_stage_put('$CC1','ohio.html','3','Buckeye Co','Client')")" '"stage": "Client"'
check "39 paid: the move is in the link log" "$(sq "select count(*) from public.dash_link_log where company='$CC1' and rule='hl_back' and note like '%stage Client%'")" "1"
# ---- 027 · the QuickBooks mirror queue
check "40 mirror: every Books invoice is queued" "$(sq "select data->>'status'||' '||(data->'copy'->>'no') from public.dash_items where company='$CC1' and kind='qbomirror' and data->>'item'='$INV'")" "Waiting INV-1001"
check "41 mirror: one queue record per Books record, however often it changes" "$(sq "select count(*) from public.dash_items where company='$CC1' and kind='qbomirror' and data->>'item'='$INV'")" "1"
check "42 mirror: the queue holds the latest copy" "$(sq "select data->'copy'->>'status' from public.dash_items where company='$CC1' and kind='qbomirror' and data->>'item'='$INV'")" "Paid"
check "43 mirror: a member (staff) cannot read the queue" "$(as $AD "select count(*) from public.dash_items where kind='qbomirror'")" "0"
check "44 mirror: a stranger cannot report a mirror" "$(as $ST "select public.books_qbo_done('$CC1','$INV','77','0')")" "f"
check "45 mirror: the owner records the QuickBooks id" "$(as $O1 "select public.books_qbo_done('$CC1','$INV','77','0')")" "t"
check "46 mirror: the record reads Mirrored with its QuickBooks id" "$(sq "select data->>'status'||' '||(data->>'qbo_id') from public.dash_items where company='$CC1' and kind='qbomirror' and data->>'item'='$INV'")" "Mirrored 77"
as $O1 "update public.dash_items set data=data||'{\"due\":\"2027-01-15\"}', version=version+1 where id='$INV'" >/dev/null
check "47 mirror: a later change queues it again and keeps the QuickBooks id" "$(sq "select data->>'status'||' '||(data->>'qbo_id') from public.dash_items where company='$CC1' and kind='qbomirror' and data->>'item'='$INV'")" "Waiting 77"
check "48 mirror: a refusal is recorded with its reason" "$(as $O1 "select public.books_qbo_done('$CC1','$INV',null,null,'Customer not found')"; sq "select data->>'status'||' '||(data->>'error') from public.dash_items where company='$CC1' and kind='qbomirror' and data->>'item'='$INV'")" "Refused Customer not found"
as $O1 "insert into public.dash_items(company,product,kind,data) values ('$CC1','books','bill','{\"vendor\":\"Voila Norbert\",\"amount\":\"\$49.00\",\"date\":\"2026-12-10\",\"market\":\"Illinois\"}'), ('$CC1','books','bill','{\"vendor\":\"Reoon\",\"amount\":\"12.50\",\"date\":\"2026-12-11\",\"market\":\"South Carolina\"}'), ('$CC1','books','bill','{\"vendor\":\"Vercel\",\"amount\":\"20\",\"date\":\"2026-12-12\"}')" >/dev/null
check "49 mirror: bills are queued too" "$(sq "select count(*) from public.dash_items where company='$CC1' and kind='qbomirror' and data->>'kind'='bill'")" "3"
check "50 mirror: receipts and journals are not queued" "$(as $O1 "insert into public.dash_items(company,product,kind,data) values ('$CC1','books','journal','{\"memo\":\"x\"}') returning kind" >/dev/null; sq "select count(*) from public.dash_items where company='$CC1' and kind='qbomirror' and data->>'kind'='journal'")" "0"
# ---- 027 · cost by market
check "51 cost: bills total by market" "$(as $O1 "select string_agg(market||'='||amount, ', ' order by market) from public.books_cost_by_market('$CC1','2026-01-01')")" "Illinois=49.00, Not tagged=20.00, South Carolina=12.50"
check "52 cost: a stranger sees nothing" "$(as $ST "select count(*) from public.books_cost_by_market('$CC1','2026-01-01')")" "0"
check "53 cost: anonymous cannot call it" "$(anon "select * from public.books_cost_by_market('$CC1')")" "permission denied"
# ---- 027 · minutes per touch
check "54 time: a member records the seconds a touch took" "$(as $O1 "select public.hl_touch_time('$CC1','georgia.html','4',2,95)")" "t"
check "55 time: seconds add up across sittings" "$(as $O1 "select public.hl_touch_time('$CC1','georgia.html','4',2,25)"; sq "select data->>'secs' from public.dash_items where company='$CC1' and kind='hltouch' and data->>'key'='4' order by created_at desc limit 1")" "120"
check "56 time: an impossible time is refused" "$(as $O1 "select public.hl_touch_time('$CC1','georgia.html','4',2,99999)")" "between 1 second and 4 hours"
check "57 time: anonymous cannot call it" "$(anon "select public.hl_touch_time('$CC1','georgia.html','4',2,10)")" "permission denied"
check "58 time: a stranger cannot time a firm's touch" "$(as $ST "select public.hl_touch_time('$CC1','georgia.html','4',2,10)")" "f"
# ---- 027 · the mirror's connection
check "59 conn: the owner saves the sealed connection" "$(as $O1 "select public.books_qbo_conn_put('$CC1','sealedblobA','9341')")" "t"
check "60 conn: saving again replaces it, one record only" "$(as $O1 "select public.books_qbo_conn_put('$CC1','sealedblobB')"; sq "select count(*)||' '||max(data->>'blob')||' '||max(data->>'realm') from public.dash_items where company='$CC1' and kind='qboconn'")" "1 sealedblobB 9341"
check "61 conn: staff cannot read it" "$(as $AD "select count(*) from public.dash_items where kind='qboconn'")" "0"
check "62 conn: a stranger cannot write it" "$(as $ST "select public.books_qbo_conn_put('$CC1','x')")" "ERROR"
check "63 conn: the connection is not itself queued for QuickBooks" "$(sq "select count(*) from public.dash_items where kind='qbomirror' and data->>'kind'='qboconn'")" "0"
check "64 time: with no week named, the row's newest touch takes the time" "$(as $O1 "select public.hl_touch_time('$CC1','georgia.html','4',null,30)"; sq "select data->>'secs' from public.dash_items where company='$CC1' and kind='hltouch' and data->>'key'='4' order by created_at desc limit 1")" "150"
check "65 time: a row with no touch answers false, so the page keeps the time to try again" "$(as $O1 "select public.hl_touch_time('$CC1','georgia.html','99',null,30)")" "f"
for n in 1 2; do psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/028_clicks_variants_owners.sql" >/dev/null || { echo "028 FAILED"; exit 1; }; done
# ---- 028 · clicks
T2=$(as $O1 "select public.hl_touch_log('$CC1','ohio.html','8',1,'email','x@y.com')")
check "66 click: a draft's link answers but counts nothing" "$(anon "select public.hl_click('$T2')"; sq "select coalesce(data->>'clicks','0') from public.dash_items where data->>'token'='$T2'")" "0"
as $O1 "select public.hl_arm('$CC1','ohio.html','8',1,now())" >/dev/null
check "67 click: a click in the first two minutes is kept apart as a scan" "$(anon "select public.hl_click('$T2')"; sq "select coalesce(data->>'scans','0')||' '||coalesce(data->>'clicks','0') from public.dash_items where data->>'token'='$T2'")" "1 0"
sq "update public.dash_items set data=data||jsonb_build_object('armed_at',(now()-interval '1 hour')::text), version=version+1 where data->>'token'='$T2'" >/dev/null
check "68 click: a later click counts as a person" "$(anon "select public.hl_click('$T2')"; sq "select data->>'clicks' from public.dash_items where data->>'token'='$T2'")" "1"
check "69 click: an unknown token is false" "$(anon "select public.hl_click('00000000-0000-0000-0000-000000000000')")" "f"
check "70 click: a malformed token is false" "$(anon "select public.hl_click('x'' or 1=1')")" "f"
# ---- 028 · variants
check "71 variant: a member tags the touch's subject variant" "$(as $O1 "select public.hl_touch_tag('$CC1','ohio.html','8',1,'B')"; sq "select data->>'variant' from public.dash_items where data->>'token'='$T2'")" "B"
check "72 variant: anything but one capital letter is refused" "$(as $O1 "select public.hl_touch_tag('$CC1','ohio.html','8',1,'b2')")" "one capital letter"
check "73 variant: anonymous cannot tag" "$(anon "select public.hl_touch_tag('$CC1','ohio.html','8',1,'A')")" "permission denied"
# ---- 028 · owners
check "74 owner: a member gives a row an owner" "$(as $O1 "select public.hl_row_owner('$CC1','ohio.html','3','Buckeye Co','Ed@One.test')"; sq "select data->>'owner'||' '||(data->>'stage') from public.dash_items where company='$CC1' and kind='hlrow' and data->>'key'='3'")" "ed@one.test Client"
check "75 owner: a new row is made at New with its owner" "$(as $O1 "select public.hl_row_owner('$CC1','ohio.html','44','Ohio Forge','mia@one.test')"; sq "select data->>'stage'||' '||(data->>'owner') from public.dash_items where company='$CC1' and kind='hlrow' and data->>'key'='44'")" "New mia@one.test"
check "76 owner: clearing the owner removes it" "$(as $O1 "select public.hl_row_owner('$CC1','ohio.html','44','Ohio Forge',null)"; sq "select coalesce(data->>'owner','none') from public.dash_items where company='$CC1' and kind='hlrow' and data->>'key'='44'")" "none"
check "77 owner: a bad email is refused" "$(as $O1 "select public.hl_row_owner('$CC1','ohio.html','44','Ohio Forge','nobody')")" "firm member"
check "78 owner: a stranger cannot set an owner in the firm" "$(as $ST "select public.hl_row_owner('$CC1','ohio.html','45','X','a@b.co')")" "ERROR"
# ---- 031 · Dash CRM is now Dash Raptor (Item 641)
LOG0=$(sq "select count(*) from public.dash_link_log where company='$CC1' and rule='growth_to_crm'")
CRM0=$(sq "select count(*) from public.dash_items where company='$CC1' and product='crm'")
LF0=$(sq "select count(*) from public.dash_items where data->>'linked_from'='Dash CRM'")
for f in 030_ties_publishing_ascend.sql; do psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/$f" >/dev/null || { echo "$f FAILED"; exit 1; }; done
for n in 1 2; do psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/031_raptor_name.sql" >/dev/null || { echo "031 FAILED (run $n)"; exit 1; }; done
check "79 raptor: the handed Growth account now reads Handed to Dash Raptor" "$(sq "select data->>'status' from public.dash_items where company='$CC1' and kind='account' and data->>'name'='Cooks Pest Control'")" "Handed to Dash Raptor"
check "80 raptor: a row that moved on past the hand-off (Won) is left as it is" "$(sq "select data->>'stage' from public.dash_items where company='$CC1' and kind='hlrow' and data->>'page'='georgia.html' and data->>'key'='4'")" "Won"
check "81 raptor: no stored record keeps the old name" "$(sq "select count(*) from public.dash_items where data->>'status'='Handed to Dash CRM' or data->>'stage'='Handed to Dash CRM' or data->>'linked_from'='Dash CRM'")" "0"
check "82 raptor: the rename hands nothing over twice (link log)" "$(sq "select count(*) from public.dash_link_log where company='$CC1' and rule='growth_to_crm'")" "$LOG0"
check "83 raptor: the rename makes no new Raptor records" "$(sq "select count(*) from public.dash_items where company='$CC1' and product='crm'")" "$CRM0"
check "84 raptor: records once linked from Dash CRM are relabelled" "$(sq "select count(*) from public.dash_items where data->>'linked_from'='Dash Raptor'")" "$LF0"
check "85 raptor: the old stage name is still accepted, stored under the new one" "$(as $O1 "select public.hl_stage_put('$CC1','ohio.html','46','Old Name Co','Handed to Dash CRM')"; sq "select data->>'stage' from public.dash_items where company='$CC1' and kind='hlrow' and data->>'key'='46'")" "Handed to Dash Raptor"
as $O1 "select public.hl_handoff('$CC1','texas.html','9','{\"company\":\"Lone Star Forge\",\"dm\":\"Ann Smith\",\"email\":\"ann@lonestarforge.com\"}')" >/dev/null
check "86 raptor: a new hand-off marks the account Handed to Dash Raptor" "$(sq "select data->>'status' from public.dash_items where company='$CC1' and kind='account' and data->>'name'='Lone Star Forge'")" "Handed to Dash Raptor"
check "87 raptor: and its HOT Leads row reads Handed to Dash Raptor" "$(sq "select data->>'stage' from public.dash_items where company='$CC1' and kind='hlrow' and data->>'page'='texas.html' and data->>'key'='9'")" "Handed to Dash Raptor"
check "88 raptor: and it reaches Raptor as a company" "$(sq "select count(*) from public.dash_items where company='$CC1' and product='crm' and kind='company' and data->>'name'='Lone Star Forge'")" "1"
check "89 raptor: the link log names Dash Raptor" "$(sq "select note from public.dash_link_log where company='$CC1' and rule='growth_to_crm' order by at desc limit 1")" "handed to Dash Raptor"
check "90 raptor: a handed row ranks with Proposal" "$(sq "select public.hl_rank('Handed to Dash Raptor')")" "4"
# ---- 032 · Dash Raptor stands alone (Item 642)
psql -X -q -d $DB -c "insert into public.dash_companies(id,name) values ('6b32e3a3-7f0c-43ab-a2eb-1495bbd21815','DashRite Advisory LLC') on conflict do nothing" >/dev/null 2>&1
for n in 1 2; do psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/032_raptor_standalone.sql" >/dev/null || { echo "032 FAILED (run $n)"; exit 1; }; done
ADR=$(sq "select role from public.dash_members where company='$CC1' and email='ada@one.test'")
check "91 raptor kinds: the four new kinds are ruled" "$(sq "select count(*) from public.dash_kind_rules where product='crm' and kind in ('lead','sequence','enrollment','setting')")" "4"
check "92 lead: a member adds a lead" "$(ins $O1 $CC1 crm lead '{"name":"Hannah Cole","company_name":"Coastal Kitchen","status":"New"}')" "lead"
check "93 lead: a second person reads it" "$(as $AD "select count(*) from public.dash_items where company='$CC1' and product='crm' and kind='lead'")" "1"
check "94 lead: a stranger reads none" "$(as $ST "select count(*) from public.dash_items where product='crm' and kind='lead'")" "0"
check "95 lead: a stranger cannot add one" "$(ins $ST $CC1 crm lead '{"name":"X"}')" "ERROR"
check "96 setting: the owner saves the pipeline" "$(ins $O1 $CC1 crm setting '{"key":"pipeline","stages":[["Lead in",10],["Qualified",25]]}')" "setting"
if [ "$ADR" = "member" ] || [ "$ADR" = "guest" ]; then
  check "97 setting: a $ADR cannot change the pipeline" "$(ins $AD $CC1 crm setting '{"key":"pipeline2"}')" "ERROR"
  check "98 sequence: a $ADR cannot build a sequence" "$(ins $AD $CC1 crm sequence '{"name":"S"}')" "ERROR"
else
  check "97 setting: ada's role ($ADR) is ruled" "$(sq "select count(*) from public.dash_kind_rules where product='crm' and kind='setting' and '$ADR' = any(write_roles)")" "1"
  check "98 sequence: ada's role ($ADR) is ruled" "$(sq "select count(*) from public.dash_kind_rules where product='crm' and kind='sequence'")" "1"
fi
check "99 sequence: the owner builds one" "$(ins $O1 $CC1 crm sequence '{"name":"Owner intro","steps":[{"channel":"Email","subject":"Hi"}]}')" "sequence"
check "100 enrollment: the owner enrolls a contact" "$(ins $O1 $CC1 crm enrollment '{"contact":"x","sequence":"y","step":0,"status":"Active"}')" "enrollment"
check "101 versions: a stale Raptor write changes nothing" "$(as $O1 "update public.dash_items set data=data||'{\"status\":\"Working\"}', version=version+5 where company='$CC1' and product='crm' and kind='lead'")" "ERROR"
check "102 grant: DashRite holds crm pro active" "$(sq "select tier||' '||status from public.dash_entitlements where company='6b32e3a3-7f0c-43ab-a2eb-1495bbd21815' and product='crm'")" "pro active"
check "103 grant: one audit row, however often 032 runs" "$(sq "select count(*) from public.dash_audit where company='6b32e3a3-7f0c-43ab-a2eb-1495bbd21815' and what like 'DashRite set crm (Dash Raptor)%'")" "1"
CO=$(uuid "$(as $O1 "insert into public.dash_items(company,product,kind,data) values ('$CC1','crm','company','{\"name\":\"Peach State Plumbing\"}') returning id")")
as $O1 "select public.hl_stage_put('$CC1','georgia.html','21','Peach State Plumbing','Reached')" >/dev/null
DL=$(uuid "$(as $O1 "insert into public.dash_items(company,product,kind,data) values ('$CC1','crm','deal','{\"name\":\"Peach deal\",\"company\":\"$CO\",\"stage\":\"Lead in\"}') returning id")")
as $O1 "update public.dash_items set data=data||'{\"stage\":\"Meeting held\"}', version=version+1 where company='$CC1' and id='$DL'" >/dev/null
check "104 back-flow: a deal at Meeting held moves its HOT Leads row to Meeting" "$(sq "select data->>'stage' from public.dash_items where company='$CC1' and kind='hlrow' and data->>'key'='21'")" "Meeting"
as $O1 "update public.dash_items set data=data||'{\"stage\":\"Proposal sent\"}', version=version+1 where company='$CC1' and id='$DL'" >/dev/null
check "105 back-flow: a deal at Proposal sent moves it to Proposal" "$(sq "select data->>'stage' from public.dash_items where company='$CC1' and kind='hlrow' and data->>'key'='21'")" "Proposal"
check "106 back-flow: the older stage names are still mapped" "$(sq "select position('Negotiation' in prosrc) > 0 from pg_proc where proname='hl_back_links'")" "t"
# ---- 033 · Dash Books stands alone (Item 643)
for n in 1 2; do psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/033_books_standalone.sql" >/dev/null || { echo "033 FAILED (run $n)"; exit 1; }; done
check "107 books kinds: setting and close are ruled" "$(sq "select count(*) from public.dash_kind_rules where product='books' and kind in ('setting','close')")" "2"
check "108 open books: a member of the firm adds a statement line in November" "$(ins $O1 $CC1 books statement '{"date":"2026-11-10","description":"Nov line","amount":"-50"}')" "statement"
check "109 settings: the owner closes the books through 30 Nov" "$(ins $O1 $CC1 books setting '{"key":"books","lock_date":"2026-11-30"}')" "setting"
check "110 closed: a new line dated in November is refused" "$(ins $O1 $CC1 books statement '{"date":"2026-11-20","description":"late","amount":"-5"}')" "month is closed"
check "111 closed: a new line dated in December is accepted" "$(ins $O1 $CC1 books statement '{"date":"2026-12-02","description":"Dec line","amount":"-7"}')" "statement"
check "112 closed: changing the November line is refused" "$(as $O1 "update public.dash_items set data=data||'{\"amount\":\"-60\"}', version=version+1 where company='$CC1' and product='books' and kind='statement' and data->>'description'='Nov line'")" "month is closed"
check "113 closed: moving the December line into November is refused" "$(as $O1 "update public.dash_items set data=data||'{\"date\":\"2026-11-29\"}', version=version+1 where company='$CC1' and product='books' and kind='statement' and data->>'description'='Dec line'")" "month is closed"
check "114 closed: removing the November line is refused" "$(as $O1 "delete from public.dash_items where company='$CC1' and product='books' and kind='statement' and data->>'description'='Nov line'")" "month is closed"
check "115 closed: payroll dated by its period is held too" "$(ins $O1 $CC1 books payrun '{"period":"2026-11-15","paydate":"2026-12-01","gross":"100"}')" "month is closed"
check "116 closed: an undated record (a supplier) is not held" "$(ins $O1 $CC1 books supplier '{"name":"Acme Supply"}')" "supplier"
check "117 close log: the owner records the close" "$(ins $O1 $CC1 books close '{"month":"2026-11","status":"Closed"}')" "close"
check "118 close log: nobody removes a close line" "$(as $O1 "delete from public.dash_items where company='$CC1' and product='books' and kind='close' returning id")" ""
check "119 close log: it is still there" "$(sq "select count(*) from public.dash_items where company='$CC1' and product='books' and kind='close'")" "1"
check "120 reopen: the owner moves the date back to 31 Oct" "$(as $O1 "update public.dash_items set data=data||'{\"lock_date\":\"2026-10-31\"}', version=version+1 where company='$CC1' and product='books' and kind='setting' returning kind")" "setting"
check "121 reopened: the November line can be changed again" "$(as $O1 "update public.dash_items set data=data||'{\"amount\":\"-60\"}', version=version+1 where company='$CC1' and product='books' and kind='statement' and data->>'description'='Nov line' returning data->>'amount'")" "-60"
check "122 hand-off: a link from another Dash app is never refused" "$(sq "select set_config('dash.link','on',false); insert into public.dash_items(company,product,kind,data) values ('$CC1','books','bill','{\"ref\":\"handed\",\"date\":\"2026-10-01\",\"due\":\"2026-10-30\",\"amount\":\"10\"}') returning kind")" "INSERT 0 1"
check "123 other products are untouched by the lock" "$(ins $O1 $CC1 crm lead '{"name":"Lead in a closed month","date":"2026-01-01"}')" "lead"
# ---- 034 · My account (Item 645)
for n in 1 2; do psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/034_account_and_family.sql" >/dev/null || { echo "034 FAILED (run $n)"; exit 1; }; done
check "124 my name: a member changes their own name" "$(as $AD "select public.dash_set_my_name('Ada Rivera')")" "1"
check "125 my name: it reads back" "$(sq "select name from public.dash_members where email='ada@one.test' and company='$CC1'")" "Ada Rivera"
check "126 my name: the change is in the audit trail" "$(sq "select count(*) from public.dash_audit where company='$CC1' and what like 'ada@one.test changed their own name%'")" "1"
check "127 my name: the same name again changes nothing" "$(as $AD "select public.dash_set_my_name('Ada Rivera')")" "0"
check "128 my name: a blank name is refused" "$(as $AD "select public.dash_set_my_name('  ')")" "Enter your name"
check "129 my name: the role is untouched" "$(sq "select role from public.dash_members where email='ada@one.test' and company='$CC1'")" "member"
check "130 my name: someone signed out cannot call it" "$(anon "select public.dash_set_my_name('X')")" "permission denied"
check "131 my name: a stranger with no membership changes nothing" "$(as $ST "select public.dash_set_my_name('Somebody')")" "0"
# ---- 035 · files on records (Item 646)
for n in 1 2; do psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/035_files_and_text_alerts.sql" >/dev/null || { echo "035 FAILED (run $n)"; exit 1; }; done
check "132 bucket: private with a 10 MB limit" "$(sq "select public::text||' '||file_size_limit from storage.buckets where id='dash-files'")" "false 10485760"
check "133 files: the owner adds a file to a deal" "$(as $O1 "insert into storage.objects(bucket_id,name) values ('dash-files','$CC1/crm/deal/$DL/proposal.pdf') returning bucket_id")" "dash-files"
check "134 files: a member of the company reads it" "$(as $AD "select count(*) from storage.objects where name like '$CC1/crm/deal/%'")" "1"
check "135 files: a stranger cannot read it" "$(as $ST "select count(*) from storage.objects where name like '$CC1/crm/deal/%'")" "0"
check "136 files: a stranger cannot add to the company" "$(as $ST "insert into storage.objects(bucket_id,name) values ('dash-files','$CC1/crm/deal/$DL/x.pdf')")" "row-level security"
check "137 files: a member cannot remove a deal file (deal removal is owner, admin, manager)" "$(as $AD "delete from storage.objects where name like '$CC1/crm/deal/%' returning name")" ""
check "138 files: still there" "$(sq "select count(*) from storage.objects where name like '$CC1/crm/deal/%'")" "1"
check "139 files: pay records follow their rules: a member cannot add to an employee" "$(as $AD "insert into storage.objects(bucket_id,name) values ('dash-files','$CC1/books/employee/$DL/w4.pdf')")" "row-level security"
check "140 files: a path that is not a record is refused" "$(as $O1 "insert into storage.objects(bucket_id,name) values ('dash-files','not-a-company/crm/deal/x/y.pdf')")" "row-level security"
check "141 files: the owner removes the deal file" "$(as $O1 "delete from storage.objects where name like '$CC1/crm/deal/%' returning bucket_id")" "dash-files"
check "142 files: signed out, nothing is read" "$(anon "select count(*) from storage.objects")" "0"
# ---- 036 · files on Dash Ascend and Dash Publishing records (Item 648)
for n in 1 2; do psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/036_files_ascend_publishing.sql" >/dev/null || { echo "036 FAILED (run $n)"; exit 1; }; done
check "143 rules: still three on the bucket" "$(sq "select count(*) from pg_policies where schemaname='storage' and tablename='objects' and policyname like 'dash_files_%'")" "3"
AGI=$(uuid "$(as $O1 "insert into public.ascend_items(company_id,kind,person_id,author_id,data) values ('$AC1','plan',public.ascend_me('$AC1'),public.ascend_me('$AC1'),'{\"title\":\"Plan for files\"}') returning id")")
check "144 ascend: an admin adds a file to their development plan" "$(as $O1 "insert into storage.objects(bucket_id,name) values ('dash-files','$AC1/ascend/plan/$AGI/plan.docx') returning bucket_id")" "dash-files"
check "145 ascend: a stranger cannot read it" "$(as $ST "select count(*) from storage.objects where name like '$AC1/ascend/%'")" "0"
check "146 ascend: a stranger cannot add" "$(as $ST "insert into storage.objects(bucket_id,name) values ('dash-files','$AC1/ascend/plan/$AGI/x.docx')")" "row-level security"
ADP=$(sq "select id from public.ascend_people where company_id='$AC1' and email='ada@one.test'")
check "147 ascend: an employee adds a file to her own person record" "$(as $AD "insert into storage.objects(bucket_id,name) values ('dash-files','$AC1/ascend/person/$ADP/cert.pdf') returning bucket_id")" "dash-files"
O1P=$(sq "select id from public.ascend_people where company_id='$AC1' and email='owner@one.test'")
check "148 ascend: an employee cannot add to someone else's person record" "$(as $AD "insert into storage.objects(bucket_id,name) values ('dash-files','$AC1/ascend/person/$O1P/x.pdf')")" "row-level security"
check "149 ascend: the admin reads the employee's file" "$(as $O1 "select count(*) from storage.objects where name like '$AC1/ascend/person/$ADP/%'")" "1"
check "150 ascend: the employee removes the file she added" "$(as $AD "delete from storage.objects where name like '$AC1/ascend/person/$ADP/%' returning bucket_id")" "dash-files"
check "151 ascend: a record that is not there is refused" "$(as $O1 "insert into storage.objects(bucket_id,name) values ('dash-files','$AC1/ascend/goal/00000000-0000-0000-0000-000000000123/x.pdf')")" "row-level security"
PH=$(uuid "$(as $OP "select public.pub_create_house('Files House','Files Imprint','owner@two.test','Owen Two')")")
as $O2 "select public.pub_claim()" >/dev/null
PT=$(uuid "$(as $O2 "insert into public.pub_items(house_id,kind,entered_by,data) values ('$PH','title',public.pub_me('$PH'),'{\"name\":\"Files Title\"}') returning id")")
check "152 publishing: the owner adds a file to a title" "$(as $O2 "insert into storage.objects(bucket_id,name) values ('dash-files','$PH/publishing/title/$PT/cover.jpg') returning bucket_id")" "dash-files"
check "153 publishing: another company's owner cannot read it" "$(as $O1 "select count(*) from storage.objects where name like '$PH/publishing/%'")" "0"
check "154 publishing: a stranger cannot add" "$(as $ST "insert into storage.objects(bucket_id,name) values ('dash-files','$PH/publishing/title/$PT/x.jpg')")" "row-level security"
check "155 publishing: the owner removes it" "$(as $O2 "delete from storage.objects where name like '$PH/publishing/%' returning bucket_id")" "dash-files"
check "156 raptor files keep 035's rules: a stranger still cannot add" "$(as $ST "insert into storage.objects(bucket_id,name) values ('dash-files','$CC1/crm/deal/$DL/x.pdf')")" "row-level security"
check "157 signed out, nothing is read" "$(anon "select count(*) from storage.objects")" "0"
check "158 texts: the Ascend admin saves a number" "$(as $O1 "select public.dash_sms_set('ascend','$AC1','(786) 972-1252',true)")" "+17869721252"
check "159 texts: an Ascend employee cannot" "$(as $AD "select public.dash_sms_set('ascend','$AC1','7869721252',true)")" "Only the admin or the owner"
check "160 texts: the admin reads it back" "$(as $O1 "select sms_to||' '||sms_on from public.dash_sms_get('ascend','$AC1')")" "+17869721252 true"
check "161 texts: a short number is refused" "$(as $O1 "select public.dash_sms_set('ascend','$AC1','972-1252',true)")" "ten digits"
check "162 texts: the house owner saves a number" "$(as $O2 "select public.dash_sms_set('publishing','$PH','+1 786 972 1252',false)")" "+17869721252"
check "163 texts: a stranger cannot set the house's" "$(as $ST "select public.dash_sms_set('publishing','$PH','7869721252',true)")" "Only the admin or the owner"
check "164 texts: nobody reads the table directly" "$(as $O1 "select count(*) from public.dash_sms")" "permission denied"
check "165 texts: signed out, nothing" "$(anon "select public.dash_sms_get('ascend','$AC1')")" "permission denied"
# ---- 037 · offers, follow-ups, runbooks and playbook paths (Item 649)
for n in 1 2; do psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/037_offers_runbooks_playbooks.sql" >/dev/null || { echo "037 FAILED (run $n)"; exit 1; }; done
check "166 rules: five kinds are ruled" "$(sq "select count(*) from public.dash_kind_rules where (product,kind) in (('growth','offer'),('growth','revfu'),('learn','runbook'),('learn','pbpath'),('mentor','pbpath'))")" "5"
check "167 growth: the owner adds an offer" "$(ins $O1 $CC1 growth offer '{"name":"Couch Kit","layer":"Low price ($10 to $100)","price":"37"}')" "offer"
check "168 growth: a member cannot add an offer" "$(ins $AD $CC1 growth offer '{"name":"X","layer":"Free"}')" "row-level security"
check "169 growth: a member reads the offer" "$(as $AD "select count(*) from public.dash_items where company='$CC1' and product='growth' and kind='offer'")" "1"
check "170 growth: a member logs a follow-up" "$(ins $AD $CC1 growth revfu '{"who":"Rae Fox","cad":"Referral ask","drafted":"2026-12-20"}')" "revfu"
check "171 growth: a member cannot remove a follow-up" "$(as $AD "delete from public.dash_items where company='$CC1' and product='growth' and kind='revfu' returning kind")" ""
check "172 learn: the owner adds a runbook" "$(ins $O1 $CC1 learn runbook '{"job":"Weekly send run","locate":"The tracker"}')" "runbook"
check "173 learn: a member cannot add a runbook" "$(ins $AD $CC1 learn runbook '{"job":"X"}')" "row-level security"
check "174 learn: the owner adds a playbook path" "$(ins $O1 $CC1 learn pbpath '{"name":"Proposal method","path":"Run it ourselves"}')" "pbpath"
check "175 mentor: the owner adds a playbook path" "$(ins $O1 $CC1 mentor pbpath '{"name":"Mentor method","path":"Hand it to a subcontractor"}')" "pbpath"
check "176 mentor: a stranger reads nothing" "$(as $ST "select count(*) from public.dash_items where company='$CC1' and kind in ('offer','revfu','runbook','pbpath')")" "0"
check "177 signed out, nothing is read" "$(anon "select count(*) from public.dash_items where kind='offer'")" "permission denied"
# ---- 038 · three more survey questions (Item 658)
check "178 before 038 the newest questions are refused" "$(as $O1 "update public.ascend_companies set settings = settings || '{\"survey_extra\":[\"speakup\"]}' where id='$AC1' returning 'saved'")" "not in the bank"
for n in 1 2; do psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/038_survey_questions.sql" >/dev/null || { echo "038 FAILED (run $n)"; exit 1; }; done
check "179 the admin picks the three new questions" "$(as $O1 "update public.ascend_companies set settings = settings || '{\"survey_extra\":[\"speakup\",\"debate\",\"followup\"]}' where id='$AC1' returning 'saved'")" "saved"
check "180 an old question still works" "$(as $O1 "update public.ascend_companies set settings = settings || '{\"survey_extra\":[\"trust\",\"speakup\"]}' where id='$AC1' returning 'saved'")" "saved"
check "181 a made-up question is refused" "$(as $O1 "update public.ascend_companies set settings = settings || '{\"survey_extra\":[\"nonsense\"]}' where id='$AC1' returning 'saved'")" "not in the bank"
check "182 a fourth question is refused" "$(as $O1 "update public.ascend_companies set settings = settings || '{\"survey_extra\":[\"trust\",\"speakup\",\"debate\",\"followup\"]}' where id='$AC1' returning 'saved'")" "At most three"
check "183 a chosen new question is answered" "$(as $AD "select public.ascend_answer_survey2('$AC1','2026-12',9,4,4,4,'{\"speakup\":4}')")" "t"
# ---- 039 · the Dash Raptor, Dash Books and QuickBooks link (Item 661)
psql -X -q -d $DB <<SQL 2>&1
update public.dash_companies set name='DashRite Advisory LLC' where id='$CC1';
insert into public.dash_items(company,product,kind,data,created_at) values
 ('$CC1','books','receipt','{"date":"2026-11-05","vendor":"Old","amount":"5"}','2026-12-28 12:20:00+00'),
 ('$CC1','books','journal','{"date":"2026-11-05","entry":"JE-OLD","debit":"5"}','2026-12-28 12:20:00+00');
alter table public.dash_items disable trigger user;
update public.dash_items set created_at='2026-12-28 12:20:00+00' where company='$CC1' and product='books' and (data->>'vendor'='Old' or data->>'entry'='JE-OLD');
alter table public.dash_items enable trigger user;
SQL
MQ="from public.dash_items where company='$CC1' and product='books' and kind='qbomirror'"
check "184 before 039 a receipt is not queued" "$(sq "select count(*) $MQ and data->>'kind' in ('receipt','journal')")" "0"
for n in 1 2; do psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/039_books_link.sql" >/dev/null || { echo "039 FAILED (run $n)"; exit 1; }; done
check "185 what was held is marked as already there, once each, though run twice" "$(sq "select count(*)||' '||count(*) filter (where data->>'status'='Mirrored') $MQ and data->>'baseline'='true'")" "2 2"
check "186 a new receipt with Paid from is queued" "$(ins $O1 $CC1 books receipt '{"date":"2027-01-05","vendor":"New","amount":"7","paidfrom":"x"}')" "receipt"
check "187 it waits for QuickBooks" "$(sq "select data->>'status' $MQ and data->'copy'->>'vendor'='New'")" "Waiting"
check "188 a member's receipt with no Paid from is kept, not copied" "$(ins $AD $CC1 books receipt '{"date":"2027-01-05","vendor":"Bare","amount":"7"}')$(sq "select data->>'status' $MQ and data->'copy'->>'vendor'='Bare'")" "Not copied"
check "189 choosing Paid from sends it" "$(as $O1 "update public.dash_items set data=data||'{\"paidfrom\":\"x\"}', version=version+1 where company='$CC1' and kind='receipt' and data->>'vendor'='Bare' returning 'ok'")$(sq "select data->>'status' $MQ and data->'copy'->>'vendor'='Bare'")" "Waiting"
check "190 a new journal line is queued" "$(ins $O1 $CC1 books journal '{"date":"2027-01-05","entry":"JE-N","debit":"7"}')$(sq "select data->>'status' $MQ and data->'copy'->>'entry'='JE-N'")" "Waiting"
check "191 an old record that changes keeps its mark, so it is refused, not copied" "$(as $O1 "update public.dash_items set data=data||'{\"amount\":\"6\"}', version=version+1 where company='$CC1' and kind='receipt' and data->>'vendor'='Old' returning 'ok'")$(sq "select data->>'baseline' $MQ and data->'copy'->>'vendor'='Old'")" "true"
check "192 a stranger still reads no queue" "$(as $ST "select count(*) $MQ")" "0"

# ---- 040 · Dash Learning and Development and Dash Mentorship stand alone (Item 664)
for n in 1 2; do psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/040_learning_mentorship_standalones.sql" >/dev/null || { echo "040 FAILED (run $n)"; exit 1; }; done
LC=$(uuid "$(as $OP "select public.dash_operator_company('Learn Co','learn')")")
for x in "mia@one.test member Mia" "ada@one.test manager Ada" "owner@two.test member Owen"; do set -- $x; as $OP "select public.dash_set_member('$LC','$1','$2',true,'$3')" >/dev/null; done
put(){ uuid "$(as $1 "insert into public.dash_items(company,product,kind,data) values ('$2','$3','$4','$5') returning id")"; }
CR=$(put $AD $LC learn course '{"name":"Safety basics","pass":"80"}'); L1=$(put $AD $LC learn lesson "{\"course\":\"$CR\",\"order\":1,\"name\":\"One\"}"); L2=$(put $AD $LC learn lesson "{\"course\":\"$CR\",\"order\":2,\"name\":\"Two\"}")
Q1=$(put $AD $LC learn quiz "{\"course\":\"$CR\",\"q\":\"Ready?\",\"a\":\"No\",\"b\":\"Yes\",\"right\":\"B\",\"why\":\"Because\"}")
lc(){ as $1 "select count(*) from public.dash_items where company='$LC' and kind='$2'"; }
check "193 learn: a manager writes a course" "$CR" "-"
check "194 learn: a learner reads the course" "$(lc $MB course)" "1"
check "195 learn: a learner never reads the quiz record, answers included" "$(lc $MB quiz)" "0"
check "196 learn: the questions come without the answers" "$(as $MB "select public.learn_quiz('$LC','$CR')")" '"q": "Ready?"'
check "197 learn: no answer and no reason is in them" "$(as $MB "select public.learn_quiz('$LC','$CR')::text ~ '(right|why)'")" "f"
check "198 learn: a stranger gets no questions" "$(as $ST "select public.learn_quiz('$LC','$CR')")" "do not have a seat"
check "199 learn: a quiz waits for the lessons" "$(as $MB "select public.learn_grade('$LC','$CR','{\"$Q1\":\"B\"}')")" "0 of 2 done"
P1=$(put $MB $LC learn progress "{\"email\":\"mia@one.test\",\"course\":\"$CR\",\"lesson\":\"$L1\"}"); P2=$(put $MB $LC learn progress "{\"email\":\"mia@one.test\",\"course\":\"$CR\",\"lesson\":\"$L2\"}")
check "200 learn: nobody marks a lesson done for someone else" "$(ins $AD $LC learn progress "{\"email\":\"mia@one.test\",\"lesson\":\"$L1\"}")" "row-level security"
RQ=$(put $AD $LC learn required "{\"who\":\"Mia\",\"email\":\"mia@one.test\",\"course\":\"$CR\",\"due\":\"2027-01-10\",\"repeat\":\"Every year\"}")
check "201 learn: a wrong answer fails and gives no reason away" "$(as $MB "select public.learn_grade('$LC','$CR','{\"$Q1\":\"A\"}')")" '"passed": false'
check "202 learn: a failed quiz completes nothing" "$(lc $MB completion)" "0"
check "203 learn: a right answer passes" "$(as $MB "select public.learn_grade('$LC','$CR','{\"$Q1\":\"B\"}')")" '"passed": true'
check "204 learn: the completion is on file, once" "$(as $MB "select public.learn_grade('$LC','$CR','{\"$Q1\":\"B\"}')" >/dev/null; lc $MB completion)" "1"
check "205 learn: required training closes and books the next year" "$(sq "select count(*) filter (where data->>'done' is not null)||' '||count(*) filter (where data->>'done' is null) from public.dash_items where company='$LC' and kind='required'")" "1 1"
check "206 learn: a learner cannot write a completion" "$(ins $MB $LC learn completion "{\"email\":\"mia@one.test\",\"course\":\"$CR\"}")" "row-level security"
check "207 learn: a learner cannot write an attempt" "$(ins $MB $LC learn attempt '{"email":"mia@one.test","score":100}')" "row-level security"
check "208 learn: another learner reads none of it" "$(as $O2 "select count(*) from public.dash_items where company='$LC' and kind in ('completion','attempt','progress','required')")" "0"
check "209 learn: the manager reads the completion" "$(lc $AD completion)" "1"
check "210 learn: no certificate for a person with no completion" "$(ins $OP $LC learn certificate "{\"person\":\"Owen\",\"email\":\"owner@two.test\",\"course\":\"$CR\"}")" "No certificate without the work"
check "211 learn: a certificate with the work behind it is numbered by the database" "$(as $OP "insert into public.dash_items(company,product,kind,data) values ('$LC','learn','certificate','{\"person\":\"Mia\",\"email\":\"mia@one.test\",\"course\":\"$CR\",\"no\":\"FAKE\"}') returning data->>'no'")" "LD-"
PT1=$(put $AD $LC learn path "{\"name\":\"New starter\",\"role\":\"All\",\"ids\":[\"$CR\",\"00000000-0000-0000-0000-000000000999\"]}")
check "212 learn: a path certificate needs every course" "$(ins $OP $LC learn certificate "{\"email\":\"mia@one.test\",\"path\":\"$PT1\"}")" "1 course(s)"
check "213 learn: a certificate for nothing is refused" "$(ins $OP $LC learn certificate '{"email":"mia@one.test","what":"Trying"}')" "Name the course"
for u in $MB $O2; do put $u $LC learn rating "{\"email\":\"${MAIL[$u]}\",\"course\":\"$CR\",\"useful\":\"4\",\"use\":\"Yes\"}" >/dev/null; done
check "214 learn: a rating is read by nobody else, the owner included" "$(lc $OP rating)" "0"
check "215 learn: two ratings are held" "$(as $OP "select answers||' '||coalesce(useful::text,'Held') from public.learn_ratings('$LC')")" "2 Held"
put $AD $LC learn rating "{\"email\":\"ada@one.test\",\"course\":\"$CR\",\"useful\":\"5\",\"use\":\"No\"}" >/dev/null
check "216 learn: three show the average" "$(as $OP "select answers||' '||useful||' '||would_use from public.learn_ratings('$LC')")" "3 4.3 2"
check "217 learn: a learner does not read the averages" "$(as $MB "select count(*) from public.learn_ratings('$LC')")" "managers only"
CPL=$(sq "select id from public.dash_items where company='$LC' and kind='completion'")
check "218 files: a learner cannot open a file on another person's record" "$(sq "insert into storage.objects(bucket_id,name) values ('dash-files','$LC/learn/completion/$CPL/a.pdf') returning bucket_id" >/dev/null; as $O2 "select count(*) from storage.objects where name like '$LC/%'")" "0"
check "219 files: the person it belongs to can" "$(as $MB "select count(*) from storage.objects where name like '$LC/%'")" "1"
check "218a learn: a learner cannot approve their own request" "$(as $MB "insert into public.dash_items(company,product,kind,data) values ('$LC','learn','trequest','{\"email\":\"mia@one.test\",\"what\":\"X\",\"status\":\"Approved\"}') returning data->>'status'")" "Asked"
EX=$(put $OP $LC learn exec '{"person":"Mia","email":"mia@one.test","gates":"2027-01-05","q1":"a","q2":"b","q3":"c"}')
check "219a learn: a manager does not read the Executive Leader record" "$(lc $AD exec)" "0"
check "219b learn: the person on it does" "$(lc $MB exec)" "1"
check "219c learn: no Executive Leader certificate with a quarter missing" "$(ins $OP $LC learn certificate "{\"email\":\"mia@one.test\",\"exec\":\"$EX\"}")" "all four quarters"
as $OP "update public.dash_items set data=data||'{\"q4\":\"d\"}', version=version+1 where id='$EX'" >/dev/null; put $OP $LC learn credit '{"email":"mia@one.test","credits":"11.5"}' >/dev/null
check "219d learn: nor with 11.5 credits" "$(ins $OP $LC learn certificate "{\"email\":\"mia@one.test\",\"exec\":\"$EX\"}")" "11 of 12"
put $OP $LC learn credit '{"email":"mia@one.test","credits":"1"}' >/dev/null
check "219e learn: twelve credits and four quarters pass" "$(ins $OP $LC learn certificate "{\"email\":\"mia@one.test\",\"exec\":\"$EX\"}")" "certificate"
# Dash Mentorship
MC=$(uuid "$(as $OP "select public.dash_operator_company('Mentor House','mentor')")")
for x in "owner@one.test admin Olive" "ada@one.test manager Ada" "owner@two.test manager Owen" "mia@one.test member Mia" "stranger@else.test member Sam"; do set -- $x; as $OP "select public.dash_set_member('$MC','$1','$2',true,'$3')" >/dev/null; done
M1=$(put $OP $MC mentor mentor '{"name":"Ada","email":"ada@one.test"}'); M2=$(put $OP $MC mentor mentor '{"name":"Owen","email":"owner@two.test"}')
B1=$(put $OP $MC mentor mmember '{"name":"Mia","email":"mia@one.test"}'); B2=$(put $OP $MC mentor mmember '{"name":"Sam","email":"stranger@else.test","adult":true}')
pr(){ as $1 "update public.dash_items set data=data||'$3', version=version+1 where id='$2' returning data->>'status'"; }
mc(){ as $1 "select count(*) from public.dash_items where company='$MC' and kind='$2'"; }
A1=$(put $O1 $MC mentor pairing "{\"mentor\":\"$M1\",\"member\":\"$B1\",\"status\":\"Proposed\"}"); A2=$(put $O1 $MC mentor pairing "{\"mentor\":\"$M2\",\"member\":\"$B2\",\"status\":\"Proposed\"}")
check "220 mentor: a mentor sees only the match they hold" "$(mc $AD pairing)" "1"
check "221 mentor: a member sees only their own" "$(mc $MB pairing)" "1"
check "222 mentor: a mentor sees only their own member" "$(mc $AD mmember)" "1"
check "223 mentor: an Executive Mentor cannot approve a match" "$(pr $O1 $A1 '{"status":"Approved by the Chair"}')" "Only the Chair approves"
check "224 mentor: nor take one live unapproved" "$(pr $O1 $A1 '{"status":"Active"}')" "approves a match before"
check "225 mentor: the Chair approves" "$(pr $OP $A1 '{"status":"Approved by the Chair"}')" "Approved"
check "226 mentor: not live until the member is recorded as an adult" "$(pr $OP $A1 '{"status":"Active"}')" "18 or over"
as $OP "update public.dash_items set data=data||'{\"adult\":true}', version=version+1 where id='$B1'" >/dev/null
check "227 mentor: not live without the agreement and recording consent" "$(pr $OP $A1 '{"status":"Active"}')" "agreement and recording consent"
check "228 mentor: even the Chair cannot tick a consent for someone" "$(ins $OP $MC mentor consent '{"type":"Member agreement","email":"mia@one.test"}')" "never ticked for someone else"
check "229 mentor: a mentor cannot either" "$(ins $AD $MC mentor consent '{"type":"Member agreement","email":"mia@one.test","evidence":"x","date":"2027-01-01"}')" "never ticked for someone else"
check "230 mentor: the member gives it, signed in as herself" "$(ins $MB $MC mentor consent '{"type":"Member agreement","email":"mia@one.test"}')" "consent"
check "231 mentor: a signed document is recorded as a reference, with its date" "$(ins $OP $MC mentor consent '{"type":"Session recording","email":"mia@one.test","evidence":"DocuSign 12","date":"2027-01-01"}')" "consent"
check "232 mentor: a consent is never edited" "$(as $OP "update public.dash_items set data=data||'{\"evidence\":\"other\"}', version=version+1 where company='$MC' and kind='consent' and data->>'evidence'='DocuSign 12' returning kind")" "never edited"
check "233 mentor: now it goes live" "$(pr $O1 $A1 '{"status":"Active"}')" "Active"
G1=$(put $AD $MC mentor mgoal "{\"pairing\":\"$A1\",\"number\":\"Order value\",\"base\":\"100\",\"source\":\"Register\",\"basedate\":\"2027-01-02\"}")
for i in 1 2 3 4; do put $AD $MC mentor session "{\"pairing\":\"$A1\",\"date\":\"2027-01-0$((i+2))\",\"topic\":\"S$i\",\"artifact\":\"Notes $i\",\"kept\":\"$([ $i = 4 ] && echo No || echo Yes)\"}" >/dev/null; done
check "234 mentor: the mentor reads the sessions" "$(mc $AD session)" "4"
check "235 mentor: the member reads them" "$(mc $MB session)" "4"
check "236 mentor: the Chair reads them" "$(mc $OP session)" "4"
check "237 mentor: an Executive Mentor does not" "$(mc $O1 session)" "0"
check "238 mentor: another mentor does not" "$(mc $O2 session)" "0"
check "239 mentor: another member does not" "$(mc $ST session)" "0"
check "240 mentor: a mentor cannot log a session in someone else's match" "$(ins $O2 $MC mentor session "{\"pairing\":\"$A1\",\"topic\":\"X\"}")" "row-level security"
check "241 mentor: the Executive Mentor still sees the steps, with no notes" "$(as $O1 "select steps->>'sessions'||' '||(steps->>'sessions_ok') from public.mentor_progress('$MC') where pairing='$A1'")" "4 true"
check "242 mentor: another member gets no steps for it" "$(as $ST "select count(*) from public.mentor_progress('$MC') where pairing='$A1'")" "0"
check "243 mentor: a goal does not close on a tick" "$(as $AD "update public.dash_items set data=data||'{\"closed\":true}', version=version+1 where id='$G1' returning kind")" "read again"
check "244 mentor: a certificate names what is missing" "$(ins $OP $MC mentor certificate "{\"pairing\":\"$A1\",\"what\":\"Seat\"}")" "two office hours, the number read again, the mentor's sign-off, your sign-off"
as $AD "update public.dash_items set data=data||'{\"closed\":true,\"closeread\":\"96\",\"closesource\":\"Register\",\"closedate\":\"2027-03-30\"}', version=version+1 where id='$G1'" >/dev/null
OF1=$(put $AD $MC mentor office '{"topic":"One","date":"2027-02-01"}'); OF2=$(put $AD $MC mentor office '{"topic":"Two","date":"2027-02-15"}')
put $AD $MC mentor attend "{\"office\":\"$OF1\",\"email\":\"mia@one.test\",\"how\":\"Live\"}" >/dev/null; put $AD $MC mentor attend "{\"office\":\"$OF1\",\"email\":\"mia@one.test\",\"how\":\"Recording\"}" >/dev/null
check "245 mentor: the same office hour twice counts once" "$(as $OP "select public.mentor_steps('$MC','$A1')->>'office'")" "1"
put $AD $MC mentor attend "{\"office\":\"$OF2\",\"email\":\"mia@one.test\",\"how\":\"Live\"}" >/dev/null
check "246 mentor: only this match's mentor signs it off" "$(ins $O2 $MC mentor msign "{\"pairing\":\"$A1\"}")" "Only the mentor in this match"
check "247 mentor: the Chair cannot sign as the mentor" "$(ins $OP $MC mentor msign "{\"pairing\":\"$A1\"}")" "Only the mentor in this match"
put $AD $MC mentor msign "{\"pairing\":\"$A1\"}" >/dev/null
check "248 mentor: an Executive Mentor cannot sign for the Chair" "$(pr $O1 $A1 '{"chairsign":"2027-04-01"}')" "Only the Chair signs"
pr $OP $A1 '{"chairsign":"2027-04-01","status":"Completed"}' >/dev/null
check "249 mentor: an Executive Mentor cannot issue a certificate" "$(ins $O1 $MC mentor certificate "{\"pairing\":\"$A1\"}")" "Only the Chair issues"
check "250 mentor: a number below its target still completes, and the certificate is numbered" "$(as $OP "insert into public.dash_items(company,product,kind,data) values ('$MC','mentor','certificate','{\"pairing\":\"$A1\",\"what\":\"Seat\"}') returning (data->>'no')||' '||(data->>'person')")" "-0001 Mia"
check "251 mentor: one certificate a match" "$(ins $OP $MC mentor certificate "{\"pairing\":\"$A1\"}")" "already has its certificate"
check "252 mentor: the member reads her certificate" "$(mc $MB certificate)" "1"
check "253 mentor: another member does not" "$(mc $ST certificate)" "0"
for i in 1 2 3; do X=$(put $OP $MC mentor pairing "{\"mentor\":\"$M2\",\"member\":\"$B2\",\"status\":\"Approved by the Chair\"}"); done
check "254 mentor: a fourth member for one mentor is refused" "$(pr $OP $A2 '{"status":"Approved by the Chair"}')" "already holds three"
check "255 mentor: a member books interest in a gathering, not a place" "$(ins $MB $MC mentor registration '{"email":"mia@one.test","status":"Confirmed"}')" "confirms a place"
CN=$(put $MB $MC mentor concern '{"email":"mia@one.test","about_email":"owner@one.test","what":"Late"}')
check "256 mentor: the person a concern is about does not read it" "$(mc $O1 concern)" "0"
check "257 mentor: the Chair does" "$(mc $OP concern)" "1"
check "258 mentor: a member does not read the list of emails" "$(as $MB "select count(*) from public.dash_members where company='$MC'")" "1"
check "259 mentor: the record is kept its 24 months" "$(as $OP "select public.mentor_erase('$MC','$A1','24 months after the last session','Checked')")" "kept until 2029-01-06"
check "260 mentor: only the Chair deletes" "$(as $O1 "select public.mentor_erase('$MC','$A1','The member asked','Checked')")" "Only the Chair"
check "261 mentor: a deletion the member asked for clears the match" "$(as $OP "select public.mentor_erase('$MC','$A1','The member asked','Read back: nothing left')")" '"records"'
check "262 mentor: nothing of it is left" "$(sq "select count(*) from public.dash_items where company='$MC' and (id='$A1' or (data->>'pairing'='$A1' and kind<>'certificate'))")" "0"
check "263 mentor: the deletion record holds no name" "$(as $OP "select data::text ~* '(mia|ada)' from public.dash_items where company='$MC' and kind='erasure'")" "f"
CI=$(put $OP $MC mentor circle '{"name":"Circle","people":"mia@one.test, someone@x.test"}')
check "264 mentor: a circle is seen by the people in it" "$(mc $MB circle)$(mc $ST circle)" "10"
check "265 raptor: other apps keep their own rules" "$(as $AD "select count(*)>0 from public.dash_items where company='$CC1' and product='crm'")" "t"
check "266 signed out, nothing" "$(anon "select public.mentor_progress('$MC')")" "permission denied"
# ---------------------------------------------------------------- 041 · Dash Growth and Dash Legal stand alone; a leader's private notes
for n in 1 2; do psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/041_growth_legal_standalones.sql" >/dev/null || { echo "041 FAILED (run $n)"; exit 1; }; done
GC=$(sq "insert into public.dash_companies(name) values ('GL Co') returning id" ); GC=$(sq "select id from public.dash_companies where name='GL Co'")
psql -X -q -d $DB -c "insert into public.dash_members(company,email,name,role) values ('$GC','tedick@dashriteadvisory.com','Chair','owner'),('$GC','owner@one.test','Admin','admin'),('$GC','ada@one.test','Ada','manager'),('$GC','mia@one.test','Mia','member'),('$GC','owner@two.test','Buyer','guest');
insert into public.dash_entitlements(company,product,tier,status) values ('$GC','growth','pro','active'),('$GC','legal','pro','active'),('$GC','learn','pro','active')" 
gc(){ as $1 "select count(*) from public.dash_items where company='$GC' and product='$2' and kind='$3'"; }
up(){ as $1 "update public.dash_items set data=data||'$3', version=version+1 where id='$2' returning coalesce(data->>'status',data->>'decision',data->>'shared',data->>'outcome',data->>'q','ok')"; }
N1=$(put $AD $GC legal lnote '{"email":"mia@one.test","person":"Mia","text":"Late twice this week","date":"2027-01-01"}')
check "267 note: a leader writes one" "$N1" "-"
check "268 note: the leader reads it" "$(gc $AD legal lnote)" "1"
check "269 note: the Chair reads it" "$(gc $OP legal lnote)" "1"
check "270 note: an admin does not" "$(gc $O1 legal lnote)" "0"
check "271 note: the person does not, while it is private" "$(gc $MB legal lnote)" "0"
check "272 note: a guest does not" "$(gc $O2 legal lnote)" "0"
check "273 note: a stranger does not" "$(gc $ST legal lnote)" "0"
check "274 note: the leader shares it" "$(up $AD $N1 '{"shared":true}')" "true"
check "275 note: now the person reads it" "$(gc $MB legal lnote)" "1"
check "276 note: the person cannot change it" "$(up $MB $N1 '{"text":"No"}')" ""
check "277 note: still not the admin" "$(gc $O1 legal lnote)" "0"
check "278 note: a member cannot write one" "$(ins $MB $GC legal lnote '{"email":"ada@one.test","text":"x"}')" "row-level security"
check "279 note: not about yourself" "$(ins $AD $GC legal lnote '{"email":"ada@one.test","text":"x"}')" "about someone else"
check "280 note: it names a person" "$(ins $AD $GC legal lnote '{"text":"x"}')" "names the person"
psql -X -q -d $DB -c "set session_replication_role=replica; update public.dash_items set created_at=now()-interval '3 days' where id='$N1'"
check "281 note: after a day its words stand" "$(up $AD $N1 '{"text":"Never late"}')" "kept as written"
check "282 note: sharing can still be taken back" "$(up $AD $N1 '{"shared":false}')" "false"
check "283 note: and the person no longer reads it" "$(gc $MB legal lnote)" "0"
as $AD "delete from public.dash_items where id='$N1'" >/dev/null; check "284 note: its author cannot remove it" "$(gc $OP legal lnote)" "1"
check "285 note: its words are not in the trail" "$(sq "select count(*) from public.dash_audit where what like '%Late twice%'")" "0"
N2=$(put $O1 $GC learn lnote '{"email":"ada@one.test","text":"Ready for more","date":"2027-01-01"}')
check "286 note: in Learning too, another leader does not read it" "$(gc $AD learn lnote)$(gc $OP learn lnote)" "01"
as $OP "delete from public.dash_items where id='$N2'" >/dev/null; check "287 note: the Chair removes one" "$(gc $OP learn lnote)" "0"
MN=$(put $AD $MC mentor lnote '{"email":"mia@one.test","text":"Coach on pace","date":"2027-01-01"}')
check "288 note: in Mentorship the Executive Mentor does not read it, the Chair does" "$(mc $O1 lnote)$(mc $OP lnote)" "01"
# Dash Ascend
PA=$(sq "select id from public.ascend_people where company_id='$AC1' and email='owner@one.test'")
rq(){ psql -X -q -d $DB -c "set session_replication_role=replica; $1" 2>&1; }
rq "insert into public.ascend_people(company_id,email,name,access,user_id,active,manager_id) values ('$AC1','ada@one.test','Ada','employee','$AD',true,'$PA') on conflict do nothing" >/dev/null
rq "update public.ascend_people set user_id='$AD', active=true, manager_id='$PA' where company_id='$AC1' and email='ada@one.test'" >/dev/null
PD=$(sq "select id from public.ascend_people where company_id='$AC1' and email='ada@one.test'")
rq "insert into public.ascend_people(company_id,email,name,access,user_id,active,manager_id) values ('$AC1','mia@one.test','Mia','employee','$MB',true,'$PD') on conflict do nothing" >/dev/null
rq "update public.ascend_people set user_id='$MB', active=true, manager_id='$PD' where company_id='$AC1' and email='mia@one.test'" >/dev/null
PM=$(sq "select id from public.ascend_people where company_id='$AC1' and email='mia@one.test'")
ac(){ as $1 "select count(*) from public.ascend_items where company_id='$AC1' and kind='lnote'"; }
AN=$(uuid "$(as $AD "insert into public.ascend_items(company_id,kind,person_id,author_id,data) values ('$AC1','lnote','$PM','$PD','{\"text\":\"Steady week\",\"date\":\"2027-01-01\"}') returning id")")
check "289 ascend note: a manager writes one about a report" "$AN" "-"
check "290 ascend note: the manager and the owner read it, the person does not" "$(ac $AD)$(ac $O1)$(ac $MB)" "110"
as $AD "update public.ascend_items set data=data||'{\"shared\":true}' where id='$AN'" >/dev/null
check "291 ascend note: shared, the person reads it" "$(ac $MB)" "1"
check "292 ascend note: nobody writes one about themselves or upward" "$(as $MB "insert into public.ascend_items(company_id,kind,person_id,author_id,data) values ('$AC1','lnote','$PD','$PM','{\"text\":\"x\"}')")" "row-level security"
check "293 ascend: the earlier rules still hold, a person adds their own check-in" "$(as $MB "insert into public.ascend_items(company_id,kind,person_id,author_id,data) values ('$AC1','checkin','$PM','$PM','{}') returning kind")" "checkin"
# Dash Growth
P1=$(put $MB $GC growth prospect '{"name":"Dana","email":"dana@x.test","consent":"Not asked"}')
check "294 growth: a touch is logged" "$(ins $MB $GC growth touch "{\"prospect\":\"$P1\",\"channel\":\"Email\",\"outcome\":\"Sent\"}")" "touch"
check "295 growth: asked to stop is logged once" "$(ins $MB $GC growth touch "{\"prospect\":\"$P1\",\"channel\":\"Email\",\"outcome\":\"Asked to stop\"}")" "touch"
check "296 growth: and nothing after it" "$(ins $OP $GC growth touch "{\"prospect\":\"$P1\",\"channel\":\"Phone\",\"outcome\":\"Sent\"}")" "asked not to be contacted"
P2=$(put $MB $GC growth prospect '{"name":"Lee","email":"lee@x.test"}'); DN=$(put $MB $GC growth dnc '{"who":"Lee","email":"LEE@x.test","source":"Reply"}')
check "297 growth: the list stops a touch, whatever the letter case" "$(ins $MB $GC growth touch "{\"prospect\":\"$P2\",\"outcome\":\"Sent\"}")" "asked not to be contacted"
as $O1 "delete from public.dash_items where id='$DN'" >/dev/null; check "298 growth: an admin cannot take a name off the list" "$(gc $OP growth dnc)" "1"
up $MB $P1 '{"consent":"No"}' >/dev/null; check "299 growth: only the owner changes a No" "$(up $O1 $P1 '{"consent":"Yes"}')" "Only the owner changes a No"
put $OP $GC growth dataroom '{"transaction":"t1","name":"Books","share":["owner@two.test"]}' >/dev/null; put $OP $GC growth dataroom '{"transaction":"t1","name":"Private"}' >/dev/null
check "300 growth: a buyer reads only what is shared" "$(gc $O2 growth dataroom)" "1"
BQ=$(put $O2 $GC growth question '{"transaction":"t1","q":"Top customer?","answer":"mine","status":"Answered","share":["owner@two.test"]}')
check "301 growth: a buyer asks, and cannot answer for you" "$(as $OP "select coalesce(data->>'answer','none')||' '||(data->>'status') from public.dash_items where id='$BQ'")" "none Open"
check "302 growth: nor about a transaction not shared with them" "$(ins $O2 $GC growth question '{"transaction":"t2","q":"?","share":["owner@two.test"]}')" "shared with you"
up $OP $BQ '{"answer":"Twelve percent","status":"Answered"}' >/dev/null; check "303 growth: an answered question is not reworded" "$(up $O2 $BQ '{"q":"Other"}')" "not changed"
check "304 growth: a buyer sees no prospects" "$(gc $O2 growth prospect)" "0"
# Dash Legal
SG=$(put $AD $GC legal signature '{"signer":"Buyer","email":"owner@two.test","status":"Requested","share":["owner@two.test"]}')
check "305 legal: nobody signs for someone else, the Chair included" "$(up $OP $SG '{"status":"Signed","typed":"A Buyer","consent":true}')" "Only the person named"
check "306 legal: a signer types a full name and agrees" "$(up $O2 $SG '{"status":"Signed","typed":"A Buyer"}')" "agree to sign"
check "307 legal: the signer signs" "$(up $O2 $SG '{"status":"Signed","typed":"A Buyer","consent":true,"signedAt":"1999","contract":"other"}')" "Signed"
check "308 legal: the database sets the time and the signer, and the contract stands" "$(as $OP "select (data->>'signedAt' like '20%')||' '||(data->>'signedBy')||' '||coalesce(data->>'contract','same') from public.dash_items where id='$SG'")" "true owner@two.test same"
check "309 legal: a signed line is final" "$(up $OP $SG '{"status":"Requested"}')" "not changed"
S2=$(put $AD $GC legal signature '{"signer":"X","email":"x@x.test","status":"Requested"}'); check "310 legal: a paper signature says where it is" "$(up $AD $S2 '{"status":"Signed elsewhere"}')" "where the signed copy is"
AP=$(put $AD $GC legal approval '{"approver":"Chair","decision":"Waiting"}'); up $OP $AP '{"decision":"Approved"}' >/dev/null
check "311 legal: a decision carries who made it" "$(as $OP "select data->>'decidedBy' from public.dash_items where id='$AP'")" "tedick@"
check "312 legal: and is not edited" "$(up $AD $AP '{"decision":"Declined"}')" "not edited"
check "313 legal: Met needs its source" "$(ins $OP $GC legal stateline '{"state":"Florida","area":"Tax","status":"Met"}')" "official source"
check "314 legal: with it, it stands" "$(ins $OP $GC legal stateline '{"state":"Florida","area":"Tax","status":"Met","src":"https://floridarevenue.com","verified":"2027-01-01"}')" "stateline"
GT=$(put $AD $GC legal gate '{"action":"Opening a state","what":"Georgia","outcome":"Needs counsel"}')
check "315 legal: held for counsel does not close on a date alone" "$(up $AD $GT '{"closed":"2027-01-02"}')" "what counsel said"
check "316 legal: nor by relabelling it" "$(up $AD $GT '{"outcome":"Cleared"}')" "Only the owner"
check "317 legal: a question for counsel needs its answer" "$(ins $OP $GC legal memo '{"q":"?","who":"Needs counsel","closed":"2027-01-01"}')" "Record the answer"
check "318 legal: outside counsel reads only what is shared" "$(gc $O2 legal signature)$(gc $O2 legal approval)" "10"
check "319 legal: a member does not read counsel memos" "$(put $OP $GC legal memo '{"q":"Q","who":"Can be cleared"}' >/dev/null; gc $MB legal memo)" "0"
sq "insert into public.dash_members(company,email,name,role) values ('$GC','x@guest.test','Other','guest')" >/dev/null
check "321 a guest does not see another guest" "$(as $O2 "select count(*) from public.dash_members where company='$GC' and email='x@guest.test'")$(as $O2 "select count(*) from public.dash_members where company='$GC' and email='owner@two.test'")$(as $OP "select count(*) from public.dash_members where company='$GC' and email='x@guest.test'")" "011"
A3=$(put $MB $GC legal approval '{"approver":"Ada","decision":"Waiting"}')
check "322 legal: a contributor asks and does not decide" "$(up $MB $A3 '{"decision":"Approved"}')" "approver decides"
check "320 signed out, nothing" "$(anon "select public.growth_stopped('$GC','$P1')")" "permission denied"
# ---- 042: one title everywhere
DR=6b32e3a3-7f0c-43ab-a2eb-1495bbd21815
sq "insert into public.dash_companies(id,name) values ('$DR','DashRite Advisory LLC') on conflict do nothing" >/dev/null
sq "insert into public.ascend_companies(name,package,core_company) values ('DashRite Advisory LLC','full','$DR')" >/dev/null
AD1=$(sq "select id from public.ascend_companies where core_company='$DR'")
sq "insert into public.dash_members(company,email,name,role) values ('$DR','tedick@dashriteadvisory.com','Tim','owner') on conflict do nothing" >/dev/null
sq "insert into public.ascend_people(company_id,email,name,access) values ('$AD1','tedick@dashriteadvisory.com','Tim','admin')" >/dev/null
for n in 1 2; do psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/042_chair_owner_everywhere.sql" >/dev/null || { echo "042 FAILED"; exit 1; }; done
as $OP "select public.ascend_claim()" >/dev/null
check "323 the Chair's Ascend seat reads Owner" "$(sq "select access from public.ascend_people where company_id='$AD1' and email='tedick@dashriteadvisory.com'")" "owner"
check "324 every seat he holds in DashRite reads Owner" "$(sq "select count(*) from public.dash_chair_seats() where company='DashRite Advisory LLC' and your_seat<>'Owner'")" "0"
check "325 an owner does everything an admin does" "$(as $OP "select public.ascend_is_admin('$AD1')||' '||public.ascend_top('$AD1')")" "true true"
check "326 the owner adds an admin" "$(as $OP "insert into public.ascend_people(company_id,email,name,access) values ('$AD1','ada@one.test','Ada','admin') returning access")" "admin"
as $AD "select public.ascend_claim()" >/dev/null
check "327 an admin cannot lower the Chair" "$(as $AD "update public.ascend_people set access='employee' where company_id='$AD1' and email='tedick@dashriteadvisory.com'")" "ERROR"
check "328 an admin cannot remove the Chair" "$(as $AD "delete from public.ascend_people where company_id='$AD1' and email='tedick@dashriteadvisory.com'; select access from public.ascend_people where company_id='$AD1' and email='tedick@dashriteadvisory.com'")" "ow"
check "329 an admin cannot make an owner" "$(as $AD "update public.ascend_people set access='owner' where company_id='$AD1' and email='ada@one.test'")" "Only an owner makes another owner"
check "330 not even a script lowers the Chair in Dash Core" "$(sq "update public.dash_members set role='admin' where company='$DR' and email='tedick@dashriteadvisory.com'")$(sq "select role from public.dash_members where company='$DR' and email='tedick@dashriteadvisory.com'")" "RAISEowner"
check "331 nor switches the seat off" "$(sq "update public.dash_members set active=false where company='$DR' and email='tedick@dashriteadvisory.com'")$(sq "select active from public.dash_members where company='$DR' and email='tedick@dashriteadvisory.com'")" "RAISEt"
check "332 his sign-in and name still save" "$(sq "update public.dash_members set name='Timothy A. Edick' where company='$DR' and email='tedick@dashriteadvisory.com' returning role")" "UPDATE"
NC=$(uuid "$(as $OP "select public.ascend_create_company('New Co','full','owner@two.test','Two')")")
check "333 a new company's first person is its Owner" "$(sq "select access from public.ascend_people where company_id='$NC'")" "owner"
check "334 and its owner in Dash Core" "$(sq "select m.role from public.dash_members m join public.ascend_companies c on c.core_company=m.company where c.id='$NC'")" "owner"
as $O2 "select public.ascend_claim()" >/dev/null
check "335 a company keeps one owner" "$(as $O2 "update public.ascend_people set access='admin' where company_id='$NC'")" "keeps at least one owner"
check "336 an earlier company's admin keeps every right" "$(as $O1 "select public.ascend_is_admin('$AC1')::text")" "true"
check "337 signed out, no seat list" "$(anon "select * from public.dash_chair_seats()")" "permission denied"
# ---- 043: one reading, and folders
for n in 1 2; do psql -X -q -v ON_ERROR_STOP=1 -d $DB -f "$D/043_family_connected.sql" >/dev/null || { echo "043 FAILED"; exit 1; }; done
pulse(){ as $1 "select public.dash_family_pulse()"; }
check "338 the owner reads every app of their company" "$(as $OP "select string_agg(distinct a->>'app', ',' order by a->>'app') from jsonb_array_elements(public.dash_family_pulse()->'apps') a where a->>'company'='DashRite Advisory LLC'")" "ascend"
check "339 a stranger reads none" "$(as $ST "select jsonb_array_length(public.dash_family_pulse()->'apps')")" "0"
check "340 an admin reads none: it is the owner's" "$(as $O1 "select count(*) from jsonb_array_elements(public.dash_family_pulse()->'apps') a where a->>'company'=(select name from public.dash_companies where id='$GC')")" "0"
check "341 nobody calls the inner reading" "$(as $OP "select public.dash_pulse_app('legal','$GC')")" "permission denied"
check "342 signed out, nothing" "$(anon "select public.dash_family_pulse()")" "permission denied"
pa(){ sq "select public.dash_pulse_app('$1','$2')->'$3'"; }
T0=$(sq "select (now() at time zone 'America/New_York')::date"); TY=$(sq "select (now() at time zone 'America/New_York')::date-1"); T5=$(sq "select (now() at time zone 'America/New_York')::date+5")
L0=$(sq "select coalesce((select x#>>'{}' from jsonb_array_elements(public.dash_pulse_app('legal','$GC')->'late') x where x#>>'{}' like '%filing%'),'none')")
put $OP $GC legal compliance "{\"what\":\"Late\",\"due\":\"$TY\"}" >/dev/null; put $OP $GC legal compliance "{\"what\":\"Soon\",\"due\":\"$T5\"}" >/dev/null
check "343 legal: none late, then one" "$L0 $(pa legal $GC late)" "none [\"1 obligation or filing overdue\"]"
check "344 legal: one soon" "$(pa legal $GC soon)" "1 filing due within two weeks"
put $OP $GC legal contract "{\"name\":\"Lease\",\"status\":\"Signed\",\"end\":\"$(sq "select (now() at time zone 'America/New_York')::date+70")\",\"notice\":\"60\"}" >/dev/null
check "345 legal: the notice date is counted back from the end" "$(pa legal $GC soon)" "1 contract with a notice date within 30 days"
PZ=$(put $MB $GC growth prospect "{\"name\":\"Zed\",\"email\":\"zed@x.test\",\"seqstate\":\"Running\",\"nexttouch\":\"$TY\"}"); G1=$(pa growth $GC late); put $MB $GC growth dnc '{"who":"Zed","email":"zed@x.test","source":"Reply"}' >/dev/null
check "346 growth: a touch overdue, and gone once they say stop" "$G1 $(pa growth $GC late)" "1 touch overdue\"] []"
check "347 no name leaves the reading" "$(sq "select (public.dash_pulse_app('growth','$GC')::text || public.dash_pulse_app('legal','$GC')::text) ~ 'Zed|Lease|Late'")" "f"
# folders
F1=$(uuid "$(as $OP "insert into public.dash_folders(company,product,name) values ('$GC','growth','Brand files') returning id")"); check "348 folder: the owner adds one" "$F1" "-"
F2=$(uuid "$(as $OP "insert into public.dash_folders(company,product,name,who) values ('$GC','growth','Board','Owner only') returning id")")
fc(){ as $1 "select count(*) from public.dash_folders where company='$GC'"; }
check "349 folder: the owner sees two, an admin and a member one, a guest and a stranger none" "$(fc $OP)$(fc $O1)$(fc $MB)$(fc $O2)$(fc $ST)" "21100"
check "350 folder: a member does not add a folder" "$(as $MB "insert into public.dash_folders(company,product,name) values ('$GC','growth','Mine')")" "row-level security"
check "351 folder: the same name twice is refused" "$(as $OP "insert into public.dash_folders(company,product,name) values ('$GC','growth','brand FILES')")" "duplicate key"
fput(){ as $1 "insert into storage.objects(bucket_id,name) values ('dash-files','$2') returning 'in'"; }
check "352 file: a member adds to an open folder" "$(fput $MB "$GC/growth/fld/$F1/1-logo.png")" "in"
check "353 file: and not to the owner's" "$(fput $MB "$GC/growth/fld/$F2/1-x.png")" "row-level security"
check "354 file: nor under another app with the same folder" "$(fput $MB "$GC/legal/fld/$F1/1-x.png")" "row-level security"
fput $OP "$GC/growth/fld/$F2/1-board.pdf" >/dev/null
fl(){ as $1 "select count(*) from public.dash_files_list('$GC','growth') where path like '%/fld/%'"; }
check "355 list: each person's own view" "$(fl $OP)$(fl $MB)$(fl $O2)$(fl $ST)" "2100"
as $MB "delete from storage.objects where name='$GC/growth/fld/$F1/1-logo.png'" >/dev/null; check "356 file: a member does not remove" "$(fl $OP)" "2"
as $OP "delete from public.dash_folders where id='$F1'" >/dev/null; check "357 folder: one with a file in it is kept" "$(fc $OP)" "2"
as $OP "delete from storage.objects where name='$GC/growth/fld/$F1/1-logo.png'; delete from public.dash_folders where id='$F1'" >/dev/null; check "358 folder: an empty one goes" "$(fc $OP)" "1"
check "359 folder: it stays in its app" "$(as $OP "update public.dash_folders set product='legal' where id='$F2'")" "stays in its own app"
FA=$(uuid "$(as $OP "insert into public.dash_folders(company,product,name) values ('$AD1','ascend','Handbook') returning id")"); check "360 Ascend: folders too" "$FA" "-"
check "361 Ascend: an employee of another company sees none" "$(as $MB "select count(*) from public.dash_folders where company='$AD1'")" "0"
check "362 the earlier file rules stand" "$(fput $ST "$GC/growth/prospect/$P1/1-x.png")" "row-level security"
echo "----"; echo "passed $pass, failed $fail"; [ $fail -eq 0 ]
