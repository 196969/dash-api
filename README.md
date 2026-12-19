# DashRite — Dash Backend (dash-api)

This is the small backend that gives Dash its live capabilities. **The neural-TTS
endpoint (`/api/tts`) is complete and ready to deploy** — it gives Bella a genuine,
warm, human voice (not the browser voice). The QuickBooks and bank-feed files are
labeled scaffolds you can finish later; the same deploy hosts them all.

Dash is ALREADY wired to use these — it calls your deploy URL and falls back to the
browser voice / seed data whenever the backend isn't set. Nothing in Dash needs to
change; you only stand up this backend and paste the URL into Dash.

------------------------------------------------------------------
## What you need (one-time, ~10 minutes)
1. A free **Vercel** account  (vercel.com)
2. A free/low-cost **ElevenLabs** account  (elevenlabs.io) — for Bella's voice
3. This `dash-api` folder

------------------------------------------------------------------
## Step 1 — Pick Bella's voice (ElevenLabs)
1. Sign in at elevenlabs.io → **Voices** → **Voice Library**.
2. Warm / young female picks that fit the brief:
   - **Charlotte** — warm, soft, late-20s
   - **Matilda** — warm, friendly, young
   - **Jessica** — expressive, young, conversational
   - **Sarah** — soft, calm, professional
3. Click a voice → **Add to My Voices**, then open it and copy its **Voice ID**
   (a long string like `XB0fDUnXU5powFXDhCwa`). Keep it for Step 3.
4. Profile → **API Keys** → create a key. Copy it for Step 3.

------------------------------------------------------------------
## Step 2 — Deploy this folder to Vercel
Easiest (no terminal):
1. Put this `dash-api` folder in its own GitHub repo (e.g. `dash-api`).
2. vercel.com → **Add New… → Project** → import that repo.
3. Framework preset: **Other**. Root directory: leave as the repo root
   (the `api/` folder is auto-detected). Click **Deploy**.
4. When it finishes you get a URL like `https://dash-api-xxxx.vercel.app`.

------------------------------------------------------------------
## Step 3 — Add your keys (server-side only — never in Dash)
In Vercel → your project → **Settings → Environment Variables**, add:

| Name                  | Value                                   |
|-----------------------|-----------------------------------------|
| ELEVENLABS_API_KEY    | (your ElevenLabs key)                   |
| ELEVENLABS_VOICE_ID   | (the Voice ID you copied)               |
| ALLOW_ORIGIN          | https://196969.github.io                |

Then **Deployments → … → Redeploy** so the keys take effect.

------------------------------------------------------------------
## Step 4 — Point Dash at it
1. Open Dash → top-right **Apps → Connectors**.
2. In the TTS / deploy-URL field, paste your Vercel base URL
   (e.g. `https://dash-api-xxxx.vercel.app`) and save.
3. Talk to Dash / Bella now streams the ElevenLabs voice. If the backend is ever
   unreachable, Dash automatically falls back to the browser voice — nothing breaks.

Quick test: visit `https://YOUR-VERCEL-URL/api/tts` in a browser — you should see
`Use POST` (that means it's live). Dash sends the POST for you.

------------------------------------------------------------------
## Cost note
ElevenLabs has a free tier (~10k characters/month) — plenty for testing. Paid tiers
start around $5/mo. Vercel hobby tier is free for this usage.

------------------------------------------------------------------
## Files
- `api/tts.js` .......... COMPLETE — neural voice for Bella (ElevenLabs)
- `api/status.js` ....... scaffold — QBO connection status (returns false until wired)
- `vercel.json` ......... function config
- `package.json` ........ Node 18+
- `.env.example` ........ the env vars to set in Vercel

## Later (optional): QuickBooks + bank feed
The same deploy can host `/api/connect`, `/api/callback`, `/api/qbo` (QuickBooks
OAuth + report proxy) and `/api/bankfeed` (via Plaid). Those need an Intuit developer
app and/or a Plaid account. Say the word and these get built out the same way —
Dash already calls them and falls back cleanly until they're live.

------------------------------------------------------------------
## Self-serve accounts and subscriptions (built 27 Nov 2026, off until configured)
Every endpoint below answers `503 not_configured` until its keys are set, so nothing goes on sale early.

| Endpoint | What it does |
|---|---|
| `GET /api/public-config` | Tells a standalone page whether accounts and billing are switched on, the public Supabase URL and anon key, and the approved prices |
| `GET /api/me` | The signed-in customer and the standalones their subscriptions unlock (bundles expand to their members) |
| `POST /api/billing/checkout` | Starts a Stripe Checkout subscription for one product key, for the signed-in customer |
| `POST /api/billing/portal` | Opens the Stripe customer portal (change plan, update card, cancel) |
| `POST /api/billing/webhook` | Stripe calls this; the signature is verified, then the subscription status is stored |

Database: run `supabase/schema.sql` once in the Supabase SQL editor. Row-level security means each customer sees only
their own records, cloud saving works only while a subscription covers the standalone, and only this server can
write subscriptions.

ERP foundation: run `supabase/002_erp_foundation.sql` after `schema.sql`. It adds firms (organisations), members with
five roles (owner, partner, staff, client, viewer), one shared records table for every CRM and ERP record, and an
append-only audit trail. A stale write is refused, the last owner cannot be removed, and a client reads only records
tagged with their own client reference. `supabase/test_002.sh` runs 26 row-level security checks on a local Postgres 16
(run it as the postgres user); all 26 passed on 28 Nov 2026, and a planted leak (a client reading every record) was caught.
Dash Raptor reaches these tables straight from the browser with the public anon key; row-level security, not the page,
decides access.

Dash Ascend (Item 574): run `supabase/004_ascend.sql` after `003_webhook_events.sql`. It adds client companies, their people
(admin, manager, employee, with a reporting line), check-ins, one-on-ones, goals, reviews, recognition and development plans,
anonymous survey answers held under five, and a trail no one can edit. `app-ascend.html` in the Dash app signs people in by
emailed link and reads only what these rules allow. `supabase/test_004.sh` proves the rules on a local Postgres 16 (53 checks).
In Supabase, Authentication → URL Configuration must allow `https://196969.github.io/dash-app-/app-ascend.html` as a redirect URL.

Dash Publishing (Item 576): run `supabase/006_publishing.sql` after `005_ascend_v2.sql`. It adds publishing houses for Dash Publishing LLC, kept apart from DashRite's records: the house, its people (owner, staff, author), one record table for titles, royalty lines, costs, launch tasks, readers and rights, and a trail nobody can edit. Row-level security decides who reads what: staff never read a royalty or a cost, and an author reads only their own titles and royalty lines. The operator list holds the Chair's work address. Then run `supabase/009_publishing_signup.sql` (after 008_ascend_v4.sql): sign-up for Dash Publishing is invite-only — the Before User Created hook admits a sign-up marked `app: publishing` only for the operator or a person a house owner has added; Dash Ascend's rule is unchanged. Tests: `bash supabase/test_006.sh` (47 checks on Postgres 16, the hook included). The page is `app-publishing.html` in dash-app-. In Supabase, Authentication → URL Configuration must allow `https://196969.github.io/dash-app-/app-publishing.html` as a redirect URL.

Product keys: books, command, growth, projects (Dash Operations), people, learn, portal, legal, acquisitions (Dash Deals),
connectors (Dash Systems), and the bundles essentials, professional, rite. `STRIPE_PRICES` maps each key to its Stripe
Price ID. The full go-live steps are in the Self-Serve Go-Live Checklist.


## Item 500 · Bella hears and understands (29 Nov 2026)

- `api/stt.js` — speech to text for Bella. Dash posts each spoken turn (base64 audio, language, up to 150 Dash terms). It is passed to ElevenLabs speech to text (`scribe_v2`, or ELEVENLABS_STT_MODEL) with the terms as keyterms, on the key Bella's voice already uses. No audio is stored. Keyterms carry a surcharge at ElevenLabs.
- `api/intent.js` — routes a plain request to one action from the list Dash sends, through the Claude API (`claude-haiku-5-5`, or ANTHROPIC_MODEL) with one forced tool. An id that is not on the list comes back as `none`. No figure is produced here. It answers 503 not_configured until ANTHROPIC_API_KEY is set in Vercel.
- `/api/status` now reports `stt` and `intent`.
- Tests: `node test/test_500.mjs`, 16 known-answer checks against stand-in providers, including a planted invented action.

- 29 Nov 2026: ELEVENLABS_VOICE_ID set in Vercel to the "Bella - Professional, Bright, Warm" voice; the Dash key now carries Text to Speech, Speech to Text and Voices (read).

## Item 508 · the lock, the picker and action details
- `/api/intent`, `/api/stt` and `/api/tts` answer only the sites in `ALLOW_ORIGIN` (https://196969.github.io is always included), under a size cap and `RATE_PER_MIN` requests a minute per address (default 30). A forged Origin header passes, so the Claude Console spend limit is the backstop.
- The walk-through picker answers through `/api/intent` with `{ "kind": "pick", "text": "...", "services": [...] }` and returns only names from the list. The Hobby plan allows 12 serverless functions, so it has no endpoint of its own.
- For `do:` actions, `/api/intent` also returns `args` (company, person, note, when) taken only from the request's words; `context.turns` carries up to six earlier turns.
- Thrown error text is never returned to the caller. Keys are read trimmed, first token only.
- Tests: `node test/test_500.mjs` (16 checks) and `node test/test_508.mjs` (11 checks).

## Item 560 · the model layer (12 Dec 2026)

- `/api/intent` with `kind` `draft`, `find` or `ocr` (in `api/_model.js`, no new function: the Hobby plan's twelve are in use).
  - `draft`: a correspondence draft in the house standard. Drafts only; nothing is sent.
  - `find`: an answer only from the Rulebook lines Dash sends, citing their IDs; an ID not sent is dropped.
  - `ocr`: a receipt photo read into merchant, date, total, tax and category, only as printed. Nothing is posted.
- Routing: `draft` uses `ANTHROPIC_DRAFT_MODEL` (default `claude-sonnet-5-5`); `find` and `ocr` use `ANTHROPIC_MODEL` (default `claude-haiku-5-5`).
- The cost meter: every answer carries the provider's `usage` (input and output tokens). Dash adds them up on the Model layer screen.
- A receipt body may run to about 4 MB; every other kind keeps the 300 KB cap.
- Webhooks are not built: they need a thirteenth function, which waits on the Chair's plan decision.
- Tests: `node test/test_560.mjs`.

## Item 560, second pass (12 Dec 2026) · Founders 72 rulings
- **No paid plan.** Checkout, portal and the Stripe webhook now run as one function, `api/billing.js` (code in `api/_billing/`). Their addresses are unchanged: `vercel.json` rewrites `/api/billing/<op>`.
- **Webhook receiver, `/api/hooks`.** `POST ?source=qbo` takes QuickBooks Online event notifications, checking the `intuit-signature` header with `QBO_WEBHOOK_VERIFIER` first. `GET` lists the events for Dash. Events are kept in Supabase (`supabase/003_webhook_events.sql`) once that is set; until then only a warm server holds them, and the answer says so.
- **Teams and Slack, `/api/notify`.** Posts Dash's text to `TEAMS_WEBHOOK_URL` (a Teams Workflows webhook) or `SLACK_WEBHOOK_URL` (a Slack incoming webhook), only when the Chair presses Send. Channel addresses are never returned. `GET` reports which channels are set.
- Functions: 12 of 12. Tests: `node test/test_560b.mjs`.


Item 641 (19 Dec 2026): Dash CRM is now Dash Raptor. Run `supabase/031_raptor_name.sql` once in the Supabase SQL editor (after 030). It renames the hand-off stage to "Handed to Dash Raptor" (the old name is still accepted and stored under the new one), names Dash Raptor on the records its links make, and renames the rows already stored, with the links off so nothing is handed twice. Tests: `bash supabase/test_031.sh` (96 checks on Postgres 16, every 024-028 test included).
