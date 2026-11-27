// Opens the Stripe customer portal so a customer can change plan, update their card or cancel.
import { cors, billingReady, notConfigured, currentUser, rest, stripe, safeReturn } from '../_ss.js';

export default async function handler(req, res) {
  if (cors(req, res, 'POST')) return;
  if (req.method !== 'POST') return res.status(405).json({ ok: false, error: 'use_post' });
  if (!billingReady()) return notConfigured(res, 'billing');
  try {
    const u = await currentUser(req);
    if (!u) return res.status(401).json({ ok: false, error: 'signed_out' });
    const body = typeof req.body === 'object' && req.body ? req.body : JSON.parse(req.body || '{}');
    const back = safeReturn(body.return_url);
    if (!back) return res.status(400).json({ ok: false, error: 'bad_return_url' });
    const rows = await rest('subscriptions?select=stripe_customer_id&user_id=eq.' + encodeURIComponent(u.id) + '&stripe_customer_id=not.is.null&limit=1');
    if (!rows || !rows.length) return res.status(404).json({ ok: false, error: 'no_customer' });
    const s = await stripe('billing_portal/sessions', { customer: rows[0].stripe_customer_id, return_url: back });
    res.status(200).json({ ok: true, url: s.url });
  } catch (e) { res.status(502).json({ ok: false, error: 'upstream', detail: String(e.message).slice(0, 160) }); }
}
