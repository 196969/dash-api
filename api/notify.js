// Item 560 · Teams and Slack, as channels Dash drafts into (Founders 72 ruling, 12 Dec 2026). A message is posted only when the Chair
// presses Send in Dash; nothing posts on its own, and nothing here reads a channel.
//   GET  /api/notify   which channels are set: { teams: bool, slack: bool }
//   POST /api/notify   { channel: "teams" | "slack", text }  ->  posted to the incoming-webhook address the Chair set in Vercel:
//        TEAMS_WEBHOOK_URL (a Teams Workflows "post to a channel when a webhook request is received" address) or SLACK_WEBHOOK_URL
//        (a Slack incoming webhook). The addresses are secrets: they are never returned or logged.
import { cors, gate, env, currentUser } from './_ss.js';
import { mailReady, run as ascendRun, invite as ascendInvite } from './_ascendmail.js';
import * as Push from './_ascendpush.js';
import * as Sms from './_sms.js';   // Item 646 · text alerts for Dash Raptor and Dash Books
export function teamsBody(text) { return { type: 'message', attachments: [{ contentType: 'application/vnd.microsoft.card.adaptive', contentUrl: null, content: { $schema: 'http://adaptivecards.io/schemas/adaptive-card.json', type: 'AdaptiveCard', version: '1.4', body: [{ type: 'TextBlock', text, wrap: true }] } }] }; }
export function slackBody(text) { return { text }; }
const URLS = { teams: () => env('TEAMS_WEBHOOK_URL'), slack: () => env('SLACK_WEBHOOK_URL') };
const SAFE = { teams: u => /^https:\/\/[a-z0-9.-]+\.(logic\.azure\.com|powerplatform\.com|office\.com|webhook\.office\.com)(:\d+)?\//i.test(u), slack: u => /^https:\/\/hooks\.slack\.com\/services\//.test(u) };
export default async function handler(req, res) {
  if (cors(req, res, 'GET, POST')) return;
  // Item 578 · Dash Ascend's daily reminder run (Vercel schedule, /api/ascend-run). Safe to call any number of times: each send is claimed once.
  if (req.method === 'GET' && req.query && req.query.run === 'ascend') {
    if (!env('SUPABASE_URL') || !env('SUPABASE_SERVICE_ROLE_KEY')) return res.status(503).json({ ok: false, error: 'not_configured', what: 'SUPABASE' });
    let texts = null; if (Sms.smsReady()) { try { texts = await Sms.run(new Date()); } catch (e) { texts = { error: 'text_run_failed' }; } }   // Item 646: the daily text alerts ride the same schedule
    try { const t = await ascendRun(new Date()); res.setHeader('Cache-Control', 'no-store'); return res.status(200).json(Object.assign({ ok: true, texts }, t)); }
    catch (e) { return res.status(500).json({ ok: false, error: 'run_failed' }); }
  }
  // Item 581 · the public half of the phone-notification signing key (made on first use; the private half never leaves the server)
  if (req.method === 'GET' && req.query && req.query.push === 'key') {
    if (!env('SUPABASE_URL') || !env('SUPABASE_SERVICE_ROLE_KEY')) return res.status(503).json({ ok: false, error: 'not_configured' });
    try { return res.status(200).json({ ok: true, publicKey: await Push.publicKey() }); } catch (e) { return res.status(500).json({ ok: false, error: 'key_failed' }); }
  }
  if (req.method === 'GET') return res.status(200).json({ ok: true, teams: !!URLS.teams(), slack: !!URLS.slack(), ascendMail: mailReady(), ascendPush: !!(env('SUPABASE_URL') && env('SUPABASE_SERVICE_ROLE_KEY')), texts: Sms.smsReady() });
  if (req.method !== 'POST') return res.status(405).json({ ok: false, error: 'use_post' });
  if (gate(req, res, 20000)) return;
  let b = req.body; if (typeof b === 'string') { try { b = JSON.parse(b); } catch (e) { b = {}; } } b = b || {};
  if (String(b.channel || '') === 'dash-sms-test') {   // Item 646 · an owner or admin sends a test text to the number on Settings
    if (!Sms.smsReady()) return res.status(503).json({ ok: false, error: 'not_configured', what: 'TWILIO' });
    const user = await currentUser(req); if (!user) return res.status(401).json({ ok: false, error: 'sign_in_needed' });
    if (!/^[0-9a-f-]{36}$/.test(String(b.company || ''))) return res.status(400).json({ ok: false, error: 'bad_request' });
    try { const r = await Sms.test(user, b.company, String(b.product || '')); return res.status(r.code).json(Object.assign({ ok: r.code === 200 }, r.error ? { error: r.error } : {})); }
    catch (e) { console.error('sms test failed', e && e.message); return res.status(502).json({ ok: false, error: 'text_failed: ' + String((e && e.twilio) || (e && e.message) || 'no answer') }); }
  }
  if (String(b.channel || '') === 'ascend-invite') {   // Item 578 · the company admin emails a person their Dash Ascend invite
    if (!mailReady()) return res.status(503).json({ ok: false, error: 'not_configured', what: 'RESEND_API_KEY' });
    const user = await currentUser(req); if (!user) return res.status(401).json({ ok: false, error: 'sign_in_needed' });
    if (!/^[0-9a-f-]{36}$/.test(String(b.company || '')) || !/^[0-9a-f-]{36}$/.test(String(b.person || ''))) return res.status(400).json({ ok: false, error: 'bad_request' });
    try { const r = await ascendInvite(user, b.company, b.person); return res.status(r.code).json(Object.assign({ ok: r.code === 200 }, r.error ? { error: r.error } : {}, 'sent' in r ? { sent: r.sent } : {}, r.why ? { why: r.why } : {})); }
    catch (e) { return res.status(500).json({ ok: false, error: 'invite_failed' }); }
  }
  if (String(b.channel || '') === 'ascend-push') {   // Item 581 · a signed-in person turns phone notifications on or off for a device, or sends a test
    const user = await currentUser(req); if (!user) return res.status(401).json({ ok: false, error: 'sign_in_needed' });
    const act = String(b.action || ''); const co = String(b.company || '');
    if (act !== 'off' && !/^[0-9a-f-]{36}$/.test(co)) return res.status(400).json({ ok: false, error: 'bad_request' });
    try {
      const r = act === 'on' ? await Push.subscribe(user, co, b.subscription, b.label) : act === 'off' ? await Push.unsubscribe(user, String(b.endpoint || '')) : act === 'test' ? await Push.test(user, co) : act === 'status' ? await Push.status(user, co) : { code: 400, error: 'bad_action' };
      res.setHeader('Cache-Control', 'no-store'); return res.status(r.code).json(Object.assign({ ok: r.code === 200 }, r));
    } catch (e) { return res.status(500).json({ ok: false, error: 'push_failed' }); }
  }
  const ch = String(b.channel || ''); const text = String(b.text || '').trim().slice(0, 3000);
  if (!URLS[ch]) return res.status(400).json({ ok: false, error: 'unknown_channel' });
  if (!text) return res.status(400).json({ ok: false, error: 'no_text' });
  const url = URLS[ch](); if (!url) return res.status(503).json({ ok: false, error: 'not_configured', what: ch === 'teams' ? 'TEAMS_WEBHOOK_URL' : 'SLACK_WEBHOOK_URL' });
  if (!SAFE[ch](url) && !process.env.NOTIFY_TEST_BASE) return res.status(503).json({ ok: false, error: 'bad_address', what: ch });
  try {
    const r = await fetch(url, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(ch === 'teams' ? teamsBody(text) : slackBody(text)) });
    if (!r.ok) return res.status(502).json({ ok: false, error: 'channel_refused', status: r.status });
    res.setHeader('Cache-Control', 'no-store'); return res.status(200).json({ ok: true, channel: ch, posted: true });
  } catch (e) { return res.status(500).json({ ok: false, error: 'notify_failed' }); }
}
