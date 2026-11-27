// Stripe webhook: records each subscription's status against the customer, so the database can unlock or lock access.
// The signature is verified on the raw body before anything is read or written.
import { env, billingReady, notConfigured, rawBody, verifyStripe, rest, PRODUCTS } from '../_ss.js';

export const config = { api: { bodyParser: false } };

const EVENTS = ['customer.subscription.created', 'customer.subscription.updated', 'customer.subscription.deleted'];

export default async function handler(req, res) {
  if (req.method !== 'POST') return res.status(405).json({ ok: false, error: 'use_post' });
  if (!billingReady()) return notConfigured(res, 'billing');
  const raw = await rawBody(req);
  if (!verifyStripe(raw, req.headers['stripe-signature'], env('STRIPE_WEBHOOK_SECRET'))) return res.status(400).json({ ok: false, error: 'bad_signature' });
  let ev; try { ev = JSON.parse(raw); } catch (e) { return res.status(400).json({ ok: false, error: 'bad_json' }); }
  try {
    if (EVENTS.includes(ev.type)) {
      const s = ev.data.object; const m = s.metadata || {};
      if (!m.user_id || !PRODUCTS[m.product]) return res.status(200).json({ ok: true, skipped: 'no_dash_metadata' });
      const item = s.items && s.items.data && s.items.data[0];
      const end = s.current_period_end || (item && item.current_period_end) || null;
      await rest('subscriptions?on_conflict=stripe_subscription_id', {
        method: 'POST', headers: { Prefer: 'resolution=merge-duplicates,return=minimal' },
        body: [{ stripe_subscription_id: s.id, stripe_customer_id: s.customer, user_id: m.user_id, product: m.product,
          status: ev.type === 'customer.subscription.deleted' ? 'canceled' : s.status,
          current_period_end: end ? new Date(end * 1000).toISOString() : null, updated_at: new Date().toISOString() }],
      });
    }
    res.status(200).json({ ok: true });
  } catch (e) { res.status(500).json({ ok: false, error: 'store_failed', detail: String(e.message).slice(0, 160) }); }
}
