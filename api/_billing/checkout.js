// Item 585 · starts a Stripe Checkout subscription for one Dash product and tier, for a company the signed-in person owns or
// administers. The price shown to the buyer is Stripe's hosted page; no price is held in the product.
import { cors, billingReady, notConfigured, currentUser, stripe, stripePrices, safeReturn, rest, PRODUCTS, TIERS } from '../_ss.js';

export default async function handler(req, res) {
  if (cors(req, res, 'POST')) return;
  if (req.method !== 'POST') return res.status(405).json({ ok: false, error: 'use_post' });
  if (!billingReady()) return notConfigured(res, 'billing');
  try {
    const u = await currentUser(req);
    if (!u) return res.status(401).json({ ok: false, error: 'signed_out' });
    const body = typeof req.body === 'object' && req.body ? req.body : JSON.parse(req.body || '{}');
    const product = String(body.product || ''), tier = String(body.tier || ''), company = String(body.company || '');
    const price = stripePrices()[product + ':' + tier];
    if (!PRODUCTS[product] || !TIERS.includes(tier) || !price) return res.status(400).json({ ok: false, error: 'unknown_product' });
    if (!/^[0-9a-f-]{36}$/.test(company)) return res.status(400).json({ ok: false, error: 'bad_company' });
    const me = await rest('dash_members?select=role&active=is.true&company=eq.' + company + '&email=eq.' + encodeURIComponent(String(u.email || '').toLowerCase()));
    if (!me || !me.length || !['owner', 'admin'].includes(me[0].role)) return res.status(403).json({ ok: false, error: 'owner_or_admin_only' });
    const back = safeReturn(body.return_url);
    if (!back) return res.status(400).json({ ok: false, error: 'bad_return_url' });
    const meta = { company, product, tier, user_id: u.id };
    const s = await stripe('checkout/sessions', {
      mode: 'subscription',
      line_items: { 0: { price, quantity: 1 } },
      success_url: back + (back.includes('?') ? '&' : '?') + 'subscribed=1',
      cancel_url: back,
      client_reference_id: company,
      customer_email: u.email || undefined,
      allow_promotion_codes: 'true',
      metadata: meta,
      subscription_data: { metadata: meta },
    });
    res.status(200).json({ ok: true, url: s.url });
  } catch (e) { res.status(502).json({ ok: false, error: 'upstream' }); }
}
