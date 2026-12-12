// Item 560 · Teams and Slack, as channels Dash drafts into (Founders 72 ruling, 12 Dec 2026). A message is posted only when the Chair
// presses Send in Dash; nothing posts on its own, and nothing here reads a channel.
//   GET  /api/notify   which channels are set: { teams: bool, slack: bool }
//   POST /api/notify   { channel: "teams" | "slack", text }  ->  posted to the incoming-webhook address the Chair set in Vercel:
//        TEAMS_WEBHOOK_URL (a Teams Workflows "post to a channel when a webhook request is received" address) or SLACK_WEBHOOK_URL
//        (a Slack incoming webhook). The addresses are secrets: they are never returned or logged.
import { cors, gate, env } from './_ss.js';
export function teamsBody(text) { return { type: 'message', attachments: [{ contentType: 'application/vnd.microsoft.card.adaptive', contentUrl: null, content: { $schema: 'http://adaptivecards.io/schemas/adaptive-card.json', type: 'AdaptiveCard', version: '1.4', body: [{ type: 'TextBlock', text, wrap: true }] } }] }; }
export function slackBody(text) { return { text }; }
const URLS = { teams: () => env('TEAMS_WEBHOOK_URL'), slack: () => env('SLACK_WEBHOOK_URL') };
const SAFE = { teams: u => /^https:\/\/[a-z0-9.-]+\.(logic\.azure\.com|powerplatform\.com|office\.com|webhook\.office\.com)(:\d+)?\//i.test(u), slack: u => /^https:\/\/hooks\.slack\.com\/services\//.test(u) };
export default async function handler(req, res) {
  if (cors(req, res, 'GET, POST')) return;
  if (req.method === 'GET') return res.status(200).json({ ok: true, teams: !!URLS.teams(), slack: !!URLS.slack() });
  if (req.method !== 'POST') return res.status(405).json({ ok: false, error: 'use_post' });
  if (gate(req, res, 20000)) return;
  let b = req.body; if (typeof b === 'string') { try { b = JSON.parse(b); } catch (e) { b = {}; } } b = b || {};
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
