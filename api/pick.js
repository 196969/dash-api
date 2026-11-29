// Item 508 · the walk-through picker: which catalog services a spoken or pasted job walk-through names or clearly describes.
// POST { text: "...", services: ["Monthly bookkeeping", ...] }  ->  { ok: true, picks: [...] }  (only names from the list)
// Provider: the Claude API, the same key, header and model as /api/intent. Nothing is priced or sent here.
import { cors, gate } from './_ss.js';

export function cleanNames(list) { const out = []; const seen = new Set(); for (const n of Array.isArray(list) ? list : []) { const t = String(n || '').trim().slice(0, 120); if (t && !seen.has(t)) { seen.add(t); out.push(t); } if (out.length >= 600) break; } return out; }

export function buildPick(text, names, model) {
  return {
    model, max_tokens: 500,
    system: 'You read a job walk-through for a small advisory firm and pick the catalog services it names or clearly describes. Pick only from the list. Pick nothing that is merely possible; when unsure, leave it out. Never invent a service.\n\nCatalog:\n' + names.join('\n'),
    tools: [{ name: 'pick_services', description: 'The catalog services the walk-through asks for.', input_schema: { type: 'object', properties: { picks: { type: 'array', items: { type: 'string', enum: names }, maxItems: 12 } }, required: ['picks'] } }],
    tool_choice: { type: 'tool', name: 'pick_services' },
    messages: [{ role: 'user', content: 'Walk-through: ' + String(text).slice(0, 4000) }],
  };
}

export function readPick(d, names) {
  const block = (d && Array.isArray(d.content) ? d.content : []).find(b => b && b.type === 'tool_use' && b.name === 'pick_services');
  const ok = new Set(names); const out = [];
  for (const p of (block && block.input && Array.isArray(block.input.picks)) ? block.input.picks : []) { const t = String(p); if (ok.has(t) && out.indexOf(t) < 0) out.push(t); }
  return out.slice(0, 12);
}

export default async function handler(req, res) {
  if (cors(req, res, 'POST')) return;
  if (req.method !== 'POST') { res.status(405).json({ error: 'Use POST' }); return; }
  if (gate(req, res, 120000)) return;
  const key = String(process.env.ANTHROPIC_API_KEY || '').trim().split(/\s+/)[0];
  if (!key) { res.status(503).json({ ok: false, error: 'not_configured', what: 'ANTHROPIC_API_KEY' }); return; }
  try {
    let body = req.body; if (typeof body === 'string') { try { body = JSON.parse(body); } catch (e) { body = {}; } }
    const text = String((body && body.text) || '').trim(); const names = cleanNames(body && body.services);
    if (!text) { res.status(400).json({ ok: false, error: 'No walk-through' }); return; }
    if (!names.length) { res.status(400).json({ ok: false, error: 'No services' }); return; }
    const r = await fetch((process.env.ANTHROPIC_BASE || 'https://api.anthropic.com') + '/v1/messages', {
      method: 'POST', headers: { Authorization: 'Bearer ' + key, 'anthropic-version': process.env.ANTHROPIC_VERSION || '2023-06-01', 'content-type': 'application/json' },
      body: JSON.stringify(buildPick(text, names, process.env.ANTHROPIC_MODEL || 'claude-haiku-5-5')),
    });
    if (!r.ok) { res.status(502).json({ ok: false, error: 'pick_provider', status: r.status }); return; }
    res.setHeader('Cache-Control', 'no-store'); res.status(200).json({ ok: true, picks: readPick(await r.json(), names) });
  } catch (e) { res.status(500).json({ ok: false, error: 'pick_failed' }); }
}
