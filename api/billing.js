// Item 560 (Founders 72 ruling, 12 Dec 2026: no paid plan) · the three billing endpoints as one function, so the free plan's twelve
// functions leave room for the webhook receiver and the Teams and Slack channel. The addresses are unchanged: vercel.json rewrites
// /api/billing/checkout, /api/billing/portal and /api/billing/webhook to /api/billing?op=...
import checkout from './_billing/checkout.js';
import portal from './_billing/portal.js';
import webhook from './_billing/webhook.js';
import { rawBody } from './_ss.js';
export const config = { api: { bodyParser: false } };   // the Stripe signature is checked on the raw body
const OPS = { checkout, portal, webhook };
export default async function handler(req, res) {
  const op = String((req.query && req.query.op) || '').replace(/[^a-z]/g, '');
  const fn = OPS[op]; if (!fn) return res.status(404).json({ ok: false, error: 'unknown_billing_op' });
  if (op !== 'webhook' && req.method === 'POST') { const raw = await rawBody(req); req.body = raw || '{}'; }
  return fn(req, res);
}
