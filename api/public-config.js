// What a standalone page needs to offer accounts and subscriptions. The Supabase URL and anon key are public by design;
// row-level security in supabase/schema.sql is what protects each customer's records. Answers enabled:false until configured.
import { cors, env, supabaseReady, billingReady, stripePrices, PRODUCTS } from './_ss.js';

export default async function handler(req, res) {
  if (cors(req, res, 'GET')) return;
  const prices = stripePrices();
  res.setHeader('Cache-Control', 'no-store');
  res.status(200).json({
    ok: true,
    accounts: supabaseReady() ? { enabled: true, supabaseUrl: env('SUPABASE_URL'), supabaseAnonKey: env('SUPABASE_ANON_KEY'), microsoft: env('MICROSOFT_SIGNIN') === 'on' } : { enabled: false },   /* Item 579: Microsoft sign-in shows once the Chair switches it on */
    billing: { enabled: billingReady() },
    products: Object.fromEntries(Object.entries(PRODUCTS).map(([k, p]) => [k, { name: p.name, monthly: p.monthly, members: p.members || [k], onSale: billingReady() && Boolean(prices[k]) }])),
  });
}
