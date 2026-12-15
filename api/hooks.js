// Item 560 · the webhook receiver (Founders 72 ruling, 12 Dec 2026: built on the free plan). Inbound only; nothing is sent from here.
//   POST /api/hooks?source=qbo  QuickBooks Online event notifications. The intuit-signature header is checked on the raw body with
//                               QBO_WEBHOOK_VERIFIER (HMAC-SHA256, base64) before anything is read. A bad or missing signature is refused.
//   GET  /api/hooks             the events received, for Dash (allowed sites only). With Supabase set they are kept in the table
//                               webhook_events (supabase/003_webhook_events.sql); without it, only while this server stays warm, and
//                               the answer says so.
import crypto from 'node:crypto';
import { cors, gate, env, rawBody, rest, supabaseReady } from './_ss.js';
import * as Sync from './_sync.js';   /* Item 598 · email and calendar sync, through this function (the free plan's twelve) */
export const config = { api: { bodyParser: false } };
const MEM = [];
export function verifyIntuit(raw, sig, token) {
  if (!token || !sig) return false;
  const want = crypto.createHmac('sha256', token).update(raw, 'utf8').digest('base64');
  const a = Buffer.from(want), b = Buffer.from(String(sig));
  return a.length === b.length && crypto.timingSafeEqual(a, b);
}
export function readQbo(j) {   // one row per entity change: realm, entity, id, operation, time
  const out = [];
  for (const n of Array.isArray(j && j.eventNotifications) ? j.eventNotifications : []) {
    for (const e of (n.dataChangeEvent && Array.isArray(n.dataChangeEvent.entities)) ? n.dataChangeEvent.entities : []) {
      out.push({ source: 'qbo', realm: String(n.realmId || '').slice(0, 40), entity: String(e.name || '').slice(0, 40), entity_id: String(e.id || '').slice(0, 40), operation: String(e.operation || '').slice(0, 20), changed_at: String(e.lastUpdated || '').slice(0, 40) });
      if (out.length >= 500) return out;
    }
  }
  return out;
}
// Item 613 · the HOT Leads open image: GET /api/o/<token>.gif (rewritten to /api/hooks?open=<token>). Always answers the same
// transparent 1x1 GIF, whether or not the token exists, so the image reveals nothing; the count runs through hl_open (024_hotleads.sql),
// which can only add an open to a touch that exists. Nothing is sent from here.
const GIF = Buffer.from('R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7', 'base64');
export async function countOpen(token, rpc) {
  const t = String(token || '').toLowerCase().replace(/\.gif$/, '');
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(t)) return false;
  try { return !!(await rpc('rpc/hl_open', { method: 'POST', body: { t } })); } catch (e) { return false; }
}
// Item 618 · the HOT Leads click: GET /api/c/<token>?u=<address> (rewritten to /api/hooks?click=<token>&u=...). Counts the click through
// hl_click (028) and sends the reader on. Only DashRite's own addresses are followed, so this can never be used to send someone elsewhere;
// any other address answers 400. A failing database never stops the reader reaching the page.
export const CLICK_HOSTS = ['dashriteadvisory.com', '196969.github.io'];
export function clickTarget(u) {
  try {
    const x = new URL(String(u || ''));
    if (x.protocol !== 'https:') return '';
    const h = x.hostname.toLowerCase();
    return CLICK_HOSTS.some(d => h === d || h.endsWith('.' + d)) ? x.toString() : '';
  } catch (e) { return ''; }
}
export async function countClick(token, rpc) {
  const t = String(token || '').toLowerCase();
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(t)) return false;
  try { return !!(await rpc('rpc/hl_click', { method: 'POST', body: { t } })); } catch (e) { return false; }
}
export default async function handler(req, res) {
  const op = req.query && req.query.sync;
  if (req.query && req.query.click) {
    const to = clickTarget(req.query.u);
    if (!to) { res.setHeader('Content-Type', 'text/plain; charset=utf-8'); return res.status(400).end('This link goes only to DashRite pages.'); }
    if (supabaseReady()) await countClick(req.query.click, rest);
    res.setHeader('Cache-Control', 'no-store, max-age=0'); res.setHeader('Location', to); return res.status(302).end();
  }
  if (req.query && req.query.open) {
    if (supabaseReady()) await countOpen(req.query.open, rest);
    res.setHeader('Content-Type', 'image/gif'); res.setHeader('Cache-Control', 'no-store, max-age=0'); res.setHeader('Access-Control-Allow-Origin', '*');
    return res.status(200).end(GIF);
  }   // Item 598 · /api/sync/:op
  if (op) {
    if (op === 'callback' && req.method === 'GET') { const r = await Sync.callback(req.query || {}); if (r.location) { res.setHeader('Location', r.location); return res.status(302).end(); } res.setHeader('Content-Type', 'text/plain; charset=utf-8'); return res.status(r.code).end(r.text || ''); }
    if (op === 'run' && req.method === 'GET' && req.query.all === '1') { if (String(req.headers.authorization || '') !== 'Bearer ' + env('CRON_SECRET', '\u0000none')) return res.status(401).json({ ok: false, error: 'cron_only' }); const r = await Sync.run(req, {}, true); return res.status(r.code).json(r.json); }
    if (cors(req, res, 'POST')) return;
    if (req.method !== 'POST') return res.status(405).json({ ok: false, error: 'use_post' });
    if (gate(req, res, 4000)) return;
    let b = await rawBody(req); try { b = JSON.parse(b || '{}'); } catch (e) { b = {}; }
    try { const r = op === 'start' ? await Sync.start(req, b) : op === 'run' ? await Sync.run(req, b, false) : { code: 404, json: { ok: false, error: 'unknown' } }; return res.status(r.code).json(r.json); }
    catch (e) { return res.status(502).json({ ok: false, error: 'upstream' }); }
  }
  if (req.method === 'GET' || req.method === 'OPTIONS') {
    if (cors(req, res, 'GET')) return;
    if (gate(req, res, 1000)) return;
    res.setHeader('Cache-Control', 'no-store');
    if (supabaseReady()) { try { const rows = await rest('webhook_events?select=*&order=received_at.desc&limit=200'); return res.status(200).json({ ok: true, kept: 'supabase', events: rows || [] }); } catch (e) { return res.status(502).json({ ok: false, error: 'event_store' }); } }
    return res.status(200).json({ ok: true, kept: 'memory', note: 'Not kept: no event store is set, so only events this warm server received are listed', events: MEM.slice(0, 200) });
  }
  if (req.method !== 'POST') return res.status(405).json({ ok: false, error: 'use_post' });
  const source = String((req.query && req.query.source) || '');
  if (source !== 'qbo') return res.status(404).json({ ok: false, error: 'unknown_source' });
  const token = env('QBO_WEBHOOK_VERIFIER'); if (!token) return res.status(503).json({ ok: false, error: 'not_configured', what: 'QBO_WEBHOOK_VERIFIER' });
  const raw = await rawBody(req); if (raw.length > 1000000) return res.status(413).json({ ok: false, error: 'too_large' });
  if (!verifyIntuit(raw, req.headers['intuit-signature'], token)) return res.status(401).json({ ok: false, error: 'bad_signature' });
  let j; try { j = JSON.parse(raw); } catch (e) { return res.status(400).json({ ok: false, error: 'bad_json' }); }
  const rows = readQbo(j).map(r => Object.assign({ received_at: new Date().toISOString() }, r));
  if (supabaseReady() && rows.length) { try { await rest('webhook_events', { method: 'POST', body: rows, headers: { Prefer: 'return=minimal' } }); } catch (e) { return res.status(502).json({ ok: false, error: 'event_store' }); } }
  else { rows.forEach(r => MEM.unshift(r)); MEM.length = Math.min(MEM.length, 500); }
  return res.status(200).json({ ok: true, received: rows.length });
}
