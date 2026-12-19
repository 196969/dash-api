// What a Dash product page needs to offer sign-in and subscriptions. The Supabase URL and anon key are public by design; row-level
// security (supabase/013_dash_core.sql) is what protects each company's records. No price is sent: prices live in Dash Raptor and Stripe.
import { cors, env, supabaseReady, billingReady, stripePrices, PRODUCTS, MEMBER_ONLY, TIERS } from './_ss.js';

export default async function handler(req, res) {
  if (cors(req, res, 'GET')) return;
  if (req.query && req.query.for === 'capture') res.setHeader('Access-Control-Allow-Origin', '*');   // Item 598 · the website form on any customer site reads the public Supabase address and key, nothing else
  const prices = stripePrices();
  res.setHeader('Cache-Control', 'no-store');
  res.status(200).json({
    ok: true,
    accounts: supabaseReady() ? { enabled: true, supabaseUrl: env('SUPABASE_URL'), supabaseAnonKey: env('SUPABASE_ANON_KEY'), microsoft: env('MICROSOFT_SIGNIN') === 'on' } : { enabled: false },   /* Item 579: Microsoft sign-in shows once the Chair switches it on */
    billing: { enabled: billingReady() },
    trialDays: 14,
    products: Object.fromEntries(Object.entries(PRODUCTS).map(([k, p]) => [k, { name: p.name, address: p.origin, trial: true, tiers: TIERS, onSale: billingReady() && TIERS.some(t => Boolean(prices[k + ':' + t])) }])
      .concat(Object.entries(MEMBER_ONLY).map(([k, p]) => [k, { name: p.name, address: p.origin, trial: false, invitationOnly: true, onSale: false }]))),
  });
}
