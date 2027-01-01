// Self-serve shared helpers: CORS, configuration, the product list, Supabase and Stripe calls.
// Every endpoint built on this file answers 503 "not configured" until its keys are set in Vercel,
// so nothing switches on before the Chair's Supabase project and Stripe account exist.
import crypto from 'node:crypto';

export const env = (k, d) => process.env[k] || d;

// Item 585 · the Dash family's customer products (Master Standalone Build Brief, Revision 2, approved 13 Dec 2026). No price is kept
// here or sent to a browser: prices live in Dash Raptor and in Stripe (STRIPE_PRICES maps "product:tier" to a Stripe price id).
// Dash Mentorship is invitation only and is not sold through checkout.
export const TIERS = ['starter', 'growth', 'pro'];
export const PRODUCTS = {
  crm: { name: 'Dash Raptor', origin: 'https://raptor.dashriteadvisory.com' },
  growth: { name: 'Dash Growth', origin: 'https://growth.dashriteadvisory.com' },   /* Item 596 */
  ascend: { name: 'Dash Ascend', origin: 'https://ascend.dashriteadvisory.com' },
  books: { name: 'Dash Books', origin: 'https://books.dashriteadvisory.com' },
  legal: { name: 'Dash Legal', origin: 'https://legal.dashriteadvisory.com' },
  portal: { name: 'Dash Client Portal', origin: 'https://portal.dashriteadvisory.com' },
  learn: { name: 'Dash Learning and Development', origin: 'https://learn.dashriteadvisory.com' },
};
export const MEMBER_ONLY = { mentor: { name: 'Dash Mentorship', origin: 'https://mentorship.dashriteadvisory.com' } };
export const ACTIVE = ['active', 'trialing'];

export const ASCEND_ORIGIN = 'https://ascend.dashriteadvisory.com';   // Item 579: Dash Ascend's own address
export function origins() { const l = env('ALLOW_ORIGIN', 'https://196969.github.io').split(',').map(s => s.trim()).filter(Boolean); const own = Object.values(PRODUCTS).concat(Object.values(MEMBER_ONLY)).map(p => p.origin).concat(['https://crm.dashriteadvisory.com', 'https://mentor.dashriteadvisory.com', 'https://publishing.dashriteadvisory.com']);   /* Item 642: Dash Raptor's home is raptor.; the older crm. address serves the same page. Item 644: Dash Publishing's own address (not a sold product, so not in PRODUCTS) */ own.forEach(o => { if (!l.includes(o)) l.push(o); }); return l; }   /* Item 585: every family address is allowed by default */

// Item 508 · the lock on endpoints that spend money (Claude and ElevenLabs): the request must come from an allowed
// site, stay under a size cap and under a per-minute count for its address. A script can forge an Origin header, so
// this stops casual misuse from a browser, not a determined attacker; the Console spend limit is the backstop.
const HITS = new Map();
export function allowedSites() { const l = origins().filter(o => o && o !== '*'); return l.includes('https://196969.github.io') ? l : l.concat(['https://196969.github.io']); }
export function gate(req, res, maxBytes) {
  const o = String(req.headers.origin || '');
  if (!allowedSites().includes(o)) { res.status(403).json({ ok: false, error: 'origin_not_allowed' }); return true; }
  const len = Number(req.headers['content-length'] || 0); if (maxBytes && len > maxBytes) { res.status(413).json({ ok: false, error: 'too_large' }); return true; }
  const ip = String(req.headers['x-forwarded-for'] || '').split(',')[0].trim() || 'unknown';
  const per = Number(env('RATE_PER_MIN', '30')) || 30; const now = Date.now(); const a = (HITS.get(ip) || []).filter(t => now - t < 60000);
  if (a.length >= per) { res.setHeader('Retry-After', '60'); res.status(429).json({ ok: false, error: 'rate_limited' }); return true; }
  a.push(now); HITS.set(ip, a); if (HITS.size > 5000) HITS.clear(); return false;
}
export function resetGate() { HITS.clear(); }

export function cors(req, res, methods) {
  const o = req.headers.origin; const list = origins();
  res.setHeader('Access-Control-Allow-Origin', o && list.includes(o) ? o : list[0]);
  res.setHeader('Vary', 'Origin');
  res.setHeader('Access-Control-Allow-Methods', (methods || 'GET, POST') + ', OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type, Authorization');
  if (req.method === 'OPTIONS') { res.status(204).end(); return true; }
  return false;
}

export const supabaseReady = () => Boolean(env('SUPABASE_URL') && env('SUPABASE_ANON_KEY') && env('SUPABASE_SERVICE_ROLE_KEY'));
export function stripePrices() { try { return JSON.parse(env('STRIPE_PRICES', '{}')) || {}; } catch (e) { return {}; } }
export const billingReady = () => Boolean(env('STRIPE_SECRET_KEY') && env('STRIPE_WEBHOOK_SECRET') && Object.keys(stripePrices()).length) && supabaseReady();

export function notConfigured(res, what) { res.status(503).json({ ok: false, error: 'not_configured', what }); }

// The signed-in customer, read from Supabase with the access token the browser holds.
export async function currentUser(req) {
  const h = req.headers.authorization || ''; const tok = h.startsWith('Bearer ') ? h.slice(7) : '';
  if (!tok) return null;
  const r = await fetch(env('SUPABASE_URL').replace(/\/$/, '') + '/auth/v1/user', { headers: { Authorization: 'Bearer ' + tok, apikey: env('SUPABASE_ANON_KEY') } });
  if (!r.ok) return null;
  const u = await r.json();
  return u && u.id ? { id: u.id, email: u.email || '' } : null;
}

// PostgREST with the service-role key: server-side only, never sent to a browser.
export async function rest(path, opts = {}) {
  const r = await fetch(env('SUPABASE_URL').replace(/\/$/, '') + '/rest/v1/' + path, {
    method: opts.method || 'GET',
    headers: Object.assign({ apikey: env('SUPABASE_SERVICE_ROLE_KEY'), Authorization: 'Bearer ' + env('SUPABASE_SERVICE_ROLE_KEY'), 'Content-Type': 'application/json' }, opts.headers || {}),
    body: opts.body ? JSON.stringify(opts.body) : undefined,
  });
  const text = await r.text();
  if (!r.ok) throw new Error('supabase ' + r.status + ' ' + text.slice(0, 200));
  return text ? JSON.parse(text) : null;
}

// Stripe REST, form-encoded, with nested keys written as a[b][c].
function form(obj, pre, out) {
  out = out || [];
  for (const [k, v] of Object.entries(obj)) {
    if (v === undefined || v === null) continue;
    const key = pre ? pre + '[' + k + ']' : k;
    if (typeof v === 'object') form(v, key, out); else out.push(encodeURIComponent(key) + '=' + encodeURIComponent(String(v)));
  }
  return out.join('&');
}
export async function stripe(path, params) {
  const r = await fetch('https://api.stripe.com/v1/' + path, {
    method: 'POST', headers: { Authorization: 'Bearer ' + env('STRIPE_SECRET_KEY'), 'Content-Type': 'application/x-www-form-urlencoded' }, body: form(params || {}),
  });
  const j = await r.json();
  if (!r.ok) throw new Error('stripe ' + r.status + ' ' + ((j.error && j.error.message) || ''));
  return j;
}
export { form as stripeForm };

// Stripe webhook signature: HMAC-SHA256 over "<t>.<raw body>" with the endpoint's whsec_ secret, 5-minute tolerance.
export function verifyStripe(raw, header, secret, now, tolerance) {
  const parts = String(header || '').split(',').map(s => s.split('=')); const t = (parts.find(p => p[0] === 't') || [])[1];
  const sigs = parts.filter(p => p[0] === 'v1').map(p => p[1]);
  if (!t || !sigs.length) return false;
  if (Math.abs((now || Math.floor(Date.now() / 1000)) - Number(t)) > (tolerance == null ? 300 : tolerance)) return false;
  const want = crypto.createHmac('sha256', secret).update(t + '.' + raw, 'utf8').digest('hex');
  return sigs.some(s => s.length === want.length && crypto.timingSafeEqual(Buffer.from(s), Buffer.from(want)));
}

export async function rawBody(req) {
  if (typeof req.body === 'string') return req.body;
  if (Buffer.isBuffer(req.body)) return req.body.toString('utf8');
  const chunks = []; for await (const c of req) chunks.push(typeof c === 'string' ? Buffer.from(c) : c);
  return Buffer.concat(chunks).toString('utf8');
}

export function safeReturn(url) {
  try { const u = new URL(url); return origins().includes(u.origin) ? u.toString() : null; } catch (e) { return null; }
}

// Item 585 · which products a person can open, read from Dash Core rows: a live trial or an active subscription.
export function entitlementsFrom(rows, today) {
  const d = today || new Date().toISOString().slice(0, 10);
  return (rows || []).filter(r => r && (r.status === 'active' || (r.status === 'trial' && String(r.trial_ends || '') >= d)))
    .map(r => r.company + ':' + r.product).sort();
}
// Stripe subscription status to the Dash Core word.
export function coreStatus(stripeStatus, deleted) {
  if (deleted || stripeStatus === 'canceled' || stripeStatus === 'incomplete_expired') return 'cancelled';
  if (ACTIVE.includes(stripeStatus)) return 'active';
  return 'lapsed';
}
