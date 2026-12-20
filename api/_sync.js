// Item 598 · email and calendar sync for Dash Raptor (the Chair's ruling, 13 Dec 2026, 8:49 PM). Served through /api/hooks so the
// free plan's twelve functions are not exceeded (vercel.json rewrites /api/sync/:op to /api/hooks?sync=:op).
//   POST /api/sync/start     { company, provider: "microsoft" | "google", back }  (signed in)  ->  { url } to the provider's consent page
//   GET  /api/sync/callback  the provider returns here; the refresh token is sealed (AES-256-GCM, SYNC_KEY) and kept server-side only
//   POST /api/sync/run       { company }  (signed in)  ->  reads the last 7 days of the person's own mail headers and calendar and logs an
//                            activity on each CRM contact it touches; GET with ?all=1 from the daily schedule runs every account
// What is read: for Microsoft 365, mail headers only (Mail.ReadBasic: sender, recipients, subject, date, message id; never the body) and
// calendar events (Calendars.Read); for Google, calendar events only (calendar.events.readonly). Gmail is logged through the BCC address,
// because reading Gmail needs Google's restricted-scope security assessment. Nothing is sent, changed or deleted in any mailbox.
// Founders 72 (applied): containment (read-only scopes, one person's own account, the person connects it themselves), privacy (no bodies,
// tokens never reach a browser), cash is the scoreboard (free plan, no new service).
import crypto from 'node:crypto';
import { env, currentUser, rest, safeReturn } from './_ss.js';

const DAYS = 7;
const MS = { auth: 'https://login.microsoftonline.com/common/oauth2/v2.0/authorize', token: 'https://login.microsoftonline.com/common/oauth2/v2.0/token', scope: 'offline_access openid email User.Read Mail.ReadBasic Calendars.Read' };
const GG = { auth: 'https://accounts.google.com/o/oauth2/v2/auth', token: 'https://oauth2.googleapis.com/token', scope: 'openid email https://www.googleapis.com/auth/calendar.events.readonly' };
export const providerReady = p => p === 'microsoft' ? Boolean(env('MS_CLIENT_ID') && env('MS_CLIENT_SECRET')) : p === 'google' ? Boolean(env('GOOGLE_CLIENT_ID') && env('GOOGLE_CLIENT_SECRET')) : false;
export const syncReady = () => Boolean(env('SYNC_KEY') && env('SUPABASE_URL') && env('SUPABASE_SERVICE_ROLE_KEY'));
const base = () => env('SYNC_BASE', 'https://dash-api-steel.vercel.app').replace(/\/$/, '');
export const redirectUri = () => base() + '/api/sync/callback';

function key() { const k = Buffer.from(env('SYNC_KEY', ''), 'base64'); if (k.length !== 32) throw new Error('SYNC_KEY must be 32 bytes, base64'); return k; }
export function seal(text) { const iv = crypto.randomBytes(12); const c = crypto.createCipheriv('aes-256-gcm', key(), iv); const enc = Buffer.concat([c.update(String(text), 'utf8'), c.final()]); return [iv, c.getAuthTag(), enc].map(b => b.toString('base64')).join('.'); }
export function open(sealed) { const [iv, tag, enc] = String(sealed).split('.').map(s => Buffer.from(s, 'base64')); const d = crypto.createDecipheriv('aes-256-gcm', key(), iv); d.setAuthTag(tag); return Buffer.concat([d.update(enc), d.final()]).toString('utf8'); }
// The state carried through the provider: who, which company, where to go back, signed and good for ten minutes.
export function signState(o, now) { const body = Buffer.from(JSON.stringify(Object.assign({}, o, { exp: (now || Date.now()) + 600000 }))).toString('base64url'); return body + '.' + crypto.createHmac('sha256', key()).update(body).digest('base64url'); }
export function readState(s, now) { const [body, mac] = String(s || '').split('.'); if (!body || !mac) return null; const want = crypto.createHmac('sha256', key()).update(body).digest('base64url'); if (want.length !== mac.length || !crypto.timingSafeEqual(Buffer.from(want), Buffer.from(mac))) return null; const o = JSON.parse(Buffer.from(body, 'base64url').toString('utf8')); return o.exp >= (now || Date.now()) ? o : null; }

// Mail and events become { ref, kind, subject, date, people } for public.dash_sync_activity.
export function fromGraphMail(list, me) { return (list || []).map(m => ({ ref: 'ms:' + (m.internetMessageId || m.id), kind: 'Email', subject: String(m.subject || '').slice(0, 200), date: String(m.receivedDateTime || '').slice(0, 10),
  people: [m.from && m.from.emailAddress && m.from.emailAddress.address].concat((m.toRecipients || []).concat(m.ccRecipients || []).map(r => r.emailAddress && r.emailAddress.address)).filter(Boolean).map(x => String(x).toLowerCase()).filter(x => x !== me) })); }
export function fromGraphEvents(list, me) { return (list || []).map(e => ({ ref: 'msc:' + (e.iCalUId || e.id) + ':' + String((e.start && e.start.dateTime) || '').slice(0, 10), kind: 'Meeting', subject: String(e.subject || '').slice(0, 200), date: String((e.start && e.start.dateTime) || '').slice(0, 10),
  people: (e.attendees || []).map(a => a.emailAddress && a.emailAddress.address).concat([e.organizer && e.organizer.emailAddress && e.organizer.emailAddress.address]).filter(Boolean).map(x => String(x).toLowerCase()).filter(x => x !== me) })); }
export function fromGoogleEvents(list, me) { return (list || []).filter(e => e.status !== 'cancelled').map(e => ({ ref: 'gc:' + e.id, kind: 'Meeting', subject: String(e.summary || '').slice(0, 200), date: String((e.start && (e.start.dateTime || e.start.date)) || '').slice(0, 10),
  people: (e.attendees || []).map(a => a.email).concat([e.organizer && e.organizer.email]).filter(Boolean).map(x => String(x).toLowerCase()).filter(x => x !== me) })); }

async function post(url, form) { const r = await fetch(url, { method: 'POST', headers: { 'Content-Type': 'application/x-www-form-urlencoded' }, body: new URLSearchParams(form).toString() }); const j = await r.json().catch(() => ({})); if (!r.ok) throw new Error('token ' + r.status + ' ' + String(j.error || '')); return j; }
const cred = p => p === 'microsoft' ? { client_id: env('MS_CLIENT_ID'), client_secret: env('MS_CLIENT_SECRET') } : { client_id: env('GOOGLE_CLIENT_ID'), client_secret: env('GOOGLE_CLIENT_SECRET') };
async function member(company, email) { const r = await rest('dash_members?select=role&active=is.true&company=eq.' + encodeURIComponent(company) + '&email=eq.' + encodeURIComponent(email)); return r && r[0] && ['owner', 'admin', 'manager', 'member'].includes(r[0].role); }

export async function start(req, body) {
  if (!syncReady()) return { code: 503, json: { ok: false, error: 'not_configured', what: 'SYNC_KEY' } };
  const p = String(body.provider || ''); if (!providerReady(p)) return { code: 503, json: { ok: false, error: 'not_configured', what: p === 'google' ? 'GOOGLE_CLIENT_ID' : 'MS_CLIENT_ID' } };
  const u = await currentUser(req); if (!u) return { code: 401, json: { ok: false, error: 'sign_in_needed' } };
  const company = String(body.company || ''); if (!/^[0-9a-f-]{36}$/.test(company)) return { code: 400, json: { ok: false, error: 'bad_request' } };
  const em = String(u.email || '').toLowerCase(); if (!(await member(company, em))) return { code: 403, json: { ok: false, error: 'not_a_member' } };
  const back = safeReturn(String(body.back || '')) || 'https://raptor.dashriteadvisory.com/';
  const P = p === 'microsoft' ? MS : GG; const q = new URLSearchParams({ client_id: cred(p).client_id, response_type: 'code', redirect_uri: redirectUri(), scope: P.scope, state: signState({ p, company, email: em, back }) });
  if (p === 'microsoft') { q.set('response_mode', 'query'); q.set('login_hint', em); } else { q.set('access_type', 'offline'); q.set('prompt', 'consent'); q.set('login_hint', em); q.set('include_granted_scopes', 'true'); }
  return { code: 200, json: { ok: true, url: P.auth + '?' + q.toString() } };
}

export async function callback(query) {
  const st = syncReady() ? readState(query.state) : null; if (!st) return { code: 400, text: 'This link has expired. Start the connection again from Dash Raptor.' };
  const go = (msg) => { const u = new URL(st.back); u.hash = 'sync'; u.searchParams.set('sync', msg); return { code: 302, location: u.toString() }; };
  if (query.error || !query.code) return go('declined');
  const p = st.p; const P = p === 'microsoft' ? MS : GG;
  try {
    const t = await post(P.token, Object.assign({ grant_type: 'authorization_code', code: String(query.code), redirect_uri: redirectUri() }, cred(p)));
    if (!t.refresh_token) return go('no_offline_access');
    let acct = ''; try { acct = JSON.parse(Buffer.from(String(t.id_token || '').split('.')[1] || '', 'base64url').toString('utf8')).email || ''; } catch (e) {}
    await rest('dash_sync_accounts?on_conflict=company,email,provider', { method: 'POST', headers: { Prefer: 'resolution=merge-duplicates' }, body: [{ company: st.company, email: st.email, provider: p, account: String(acct).toLowerCase().slice(0, 200), secret: seal(t.refresh_token), last_note: 'Connected' }] });
    await rest('dash_audit', { method: 'POST', body: [{ company: st.company, who: st.email, what: (p === 'microsoft' ? 'Microsoft 365' : 'Google Calendar') + ' connected for activity logging' }] });
    return go('connected');
  } catch (e) { return go('failed'); }
}

async function fetchJson(url, tok) { const r = await fetch(url, { headers: { Authorization: 'Bearer ' + tok } }); if (!r.ok) throw new Error('read ' + r.status); return r.json(); }
export async function runAccount(a, now) {
  const p = a.provider; const P = p === 'microsoft' ? MS : GG; const me = String(a.account || a.email).toLowerCase();
  const t = await post(P.token, Object.assign({ grant_type: 'refresh_token', refresh_token: open(a.secret) }, p === 'microsoft' ? { scope: MS.scope } : {}, cred(p)));
  if (t.refresh_token) await rest('dash_sync_accounts?company=eq.' + a.company + '&email=eq.' + encodeURIComponent(a.email) + '&provider=eq.' + p, { method: 'PATCH', body: { secret: seal(t.refresh_token) } });
  const from = new Date((now || Date.now()) - DAYS * 86400000).toISOString(), to = new Date(now || Date.now()).toISOString(); let items = [];
  if (p === 'microsoft') {
    const m = await fetchJson('https://graph.microsoft.com/v1.0/me/messages?$select=subject,from,toRecipients,ccRecipients,receivedDateTime,internetMessageId&$top=200&$filter=' + encodeURIComponent('receivedDateTime ge ' + from), t.access_token);
    const c = await fetchJson('https://graph.microsoft.com/v1.0/me/calendarView?startDateTime=' + encodeURIComponent(from) + '&endDateTime=' + encodeURIComponent(to) + '&$select=subject,start,attendees,organizer,iCalUId&$top=200', t.access_token);
    items = fromGraphMail(m.value, me).concat(fromGraphEvents(c.value, me));
  } else {
    const c = await fetchJson('https://www.googleapis.com/calendar/v3/calendars/primary/events?singleEvents=true&maxResults=250&timeMin=' + encodeURIComponent(from) + '&timeMax=' + encodeURIComponent(to), t.access_token);
    items = fromGoogleEvents(c.items, me);
  }
  items = items.filter(i => i.people.length && /^\d{4}-\d{2}-\d{2}$/.test(i.date)).slice(0, 400);
  const n = await rest('rpc/dash_sync_activity', { method: 'POST', body: { c: a.company, who: a.email, items } });
  return Number(n) || 0;
}
export async function run(req, body, all) {
  if (!syncReady()) return { code: 503, json: { ok: false, error: 'not_configured', what: 'SYNC_KEY' } };
  let accts = [];
  if (all) accts = await rest('dash_sync_accounts?select=company,email,provider,account,secret&order=last_run.asc.nullsfirst&limit=50');
  else {
    const u = await currentUser(req); if (!u) return { code: 401, json: { ok: false, error: 'sign_in_needed' } };
    const company = String(body.company || ''); if (!/^[0-9a-f-]{36}$/.test(company)) return { code: 400, json: { ok: false, error: 'bad_request' } };
    accts = await rest('dash_sync_accounts?select=company,email,provider,account,secret&company=eq.' + company + '&email=eq.' + encodeURIComponent(String(u.email || '').toLowerCase()));
  }
  let logged = 0; const failed = [];
  for (const a of accts || []) { if (!providerReady(a.provider)) continue; try { logged += await runAccount(a); } catch (e) { failed.push(a.provider); await rest('dash_sync_accounts?company=eq.' + a.company + '&email=eq.' + encodeURIComponent(a.email) + '&provider=eq.' + a.provider, { method: 'PATCH', body: { last_run: new Date().toISOString(), last_note: 'Could not read: reconnect the account' } }).catch(() => {}); } }
  return { code: 200, json: { ok: true, accounts: (accts || []).length, logged, failed } };
}
