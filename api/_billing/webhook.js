// Stripe webhook: records each subscription's status against the company in Dash Core (Item 585), so the database unlocks or locks
// the product. Only this server, with the service-role key, writes dash_entitlements; a browser never can.
// The signature is verified on the raw body before anything is read or written.
import { env, billingReady, notConfigured, rawBody, verifyStripe, rest, PRODUCTS, TIERS, coreStatus } from '../_ss.js';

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
      if (!/^[0-9a-f-]{36}$/.test(String(m.company || '')) || !PRODUCTS[m.product]) return res.status(200).json({ ok: true, skipped: 'no_dash_metadata' });
      await rest('dash_entitlements?on_conflict=company,product', {
        method: 'POST', headers: { Prefer: 'resolution=merge-duplicates,return=minimal' },
        body: [{ company: m.company, product: m.product, tier: TIERS.includes(m.tier) ? m.tier : 'growth',
          status: coreStatus(s.status, ev.type === 'customer.subscription.deleted'),
          stripe_customer: s.customer, stripe_subscription: s.id, updated_at: new Date().toISOString() }],
      });
    }
    res.status(200).json({ ok: true });
  } catch (e) { res.status(500).json({ ok: false, error: 'store_failed' }); }
}
