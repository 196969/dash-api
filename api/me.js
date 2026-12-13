// Item 585 · the signed-in person, the companies they belong to, and the Dash products each company holds (Dash Core).
import { cors, supabaseReady, notConfigured, currentUser, rest, entitlementsFrom } from './_ss.js';

export default async function handler(req, res) {
  if (cors(req, res, 'GET')) return;
  if (!supabaseReady()) return notConfigured(res, 'accounts');
  try {
    const u = await currentUser(req);
    if (!u) return res.status(401).json({ ok: false, error: 'signed_out' });
    const em = String(u.email || '').toLowerCase();
    const mem = await rest('dash_members?select=company,role&active=is.true&email=eq.' + encodeURIComponent(em));
    const ids = (mem || []).map(m => m.company).filter(c => /^[0-9a-f-]{36}$/.test(c));
    const ents = ids.length ? await rest('dash_entitlements?select=company,product,tier,status,trial_ends&company=in.(' + ids.join(',') + ')') : [];
    res.setHeader('Cache-Control', 'no-store');
    res.status(200).json({ ok: true, email: u.email, companies: mem || [], products: ents || [], entitlements: entitlementsFrom(ents) });
  } catch (e) { res.status(502).json({ ok: false, error: 'upstream' }); }
}
