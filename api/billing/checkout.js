// Starts a Stripe Checkout subscription for one standalone or bundle, for the signed-in customer.
import { cors, billingReady, notConfigured, currentUser, stripe, stripePrices, safeReturn, PRODUCTS } from '../_ss.js';

export default async function handler(req, res) {
  if (cors(req, res, 'POST')) return;
  if (req.method !== 'POST') return res.status(405).json({ ok: false, error: 'use_post' });
  if (!billingReady()) return notConfigured(res, 'billing');
  try {
    const u = await currentUser(req);
    if (!u) return res.status(401).json({ ok: false, error: 'signed_out' });
    const body = typeof req.body === 'object' && req.body ? req.body : JSON.parse(req.body || '{}');
    const product = String(body.product || ''); const price = stripePrices()[product];
    if (!PRODUCTS[product] || !price) return res.status(400).json({ ok: false, error: 'unknown_product' });
    const back = safeReturn(body.return_url);
    if (!back) return res.status(400).json({ ok: false, error: 'bad_return_url' });
    const s = await stripe('checkout/sessions', {
      mode: 'subscription',
      line_items: { 0: { price, quantity: 1 } },
      success_url: back + (back.includes('?') ? '&' : '?') + 'subscribed=1',
      cancel_url: back,
      client_reference_id: u.id,
      customer_email: u.email || undefined,
      allow_promotion_codes: 'true',
      metadata: { user_id: u.id, product },
      subscription_data: { metadata: { user_id: u.id, product } },
    });
    res.status(200).json({ ok: true, url: s.url });
  } catch (e) { res.status(502).json({ ok: false, error: 'upstream', detail: String(e.message).slice(0, 160) }); }
}
