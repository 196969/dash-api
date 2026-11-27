// The signed-in customer and the standalones their subscriptions unlock.
import { cors, supabaseReady, notConfigured, currentUser, rest, entitlementsFrom } from './_ss.js';

export default async function handler(req, res) {
  if (cors(req, res, 'GET')) return;
  if (!supabaseReady()) return notConfigured(res, 'accounts');
  try {
    const u = await currentUser(req);
    if (!u) return res.status(401).json({ ok: false, error: 'signed_out' });
    const rows = await rest('subscriptions?select=product,status,current_period_end&user_id=eq.' + encodeURIComponent(u.id));
    res.setHeader('Cache-Control', 'no-store');
    res.status(200).json({ ok: true, email: u.email, entitlements: entitlementsFrom(rows), subscriptions: rows });
  } catch (e) { res.status(502).json({ ok: false, error: 'upstream', detail: String(e.message).slice(0, 160) }); }
}
