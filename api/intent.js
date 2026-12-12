// Item 500 · Bella understands: turns a plain request into one of the actions Dash itself offers (Vercel serverless function).
// POST { q: "how am I doing on Q1", actions: [{ id: "open:dash", label: "Open Today" }, ...], context: { view, last } }
//   ->  { ok: true, action: "open:dash", args: {}, why: "...", confidence: 0.0-1.0 }   or   { ok: true, action: "none", why }
// Provider: the Claude API (POST https://api.anthropic.com/v1/messages, headers Authorization: Bearer and anthropic-version; Anthropic names x-api-key legacy and personal keys sk-ant-usr returned 401 on it, 29 Nov), read from
// Anthropic's docs on 29 Nov 2026. Model ANTHROPIC_MODEL, default claude-haiku-5-5. One forced tool; the answer must name an
// action from the list Dash sent, so Bella can never invent one. No money figure is produced here: figures come only from Dash.
import { cors, gate } from './_ss.js';
import { pickHandler } from './_pick.js';
import { modelHandler, MODEL_KINDS } from './_model.js';

export function clean(actions) {
  const out = []; const seen = new Set();
  for (const a of Array.isArray(actions) ? actions : []) {
    const id = String((a && a.id) || '').slice(0, 80); const label = String((a && a.label) || '').slice(0, 120);
    if (!id || !/^[a-z]+:[A-Za-z0-9_.-]+$/.test(id) || seen.has(id)) continue; seen.add(id); out.push({ id, label });
    if (out.length >= 900) break;
  }
  return out;
}

export function buildRequest(q, actions, context, model) {
  const ids = actions.map(a => a.id).concat(['none']);
  const list = actions.map(a => a.id + ' | ' + a.label).join('\n');
  return {
    model, max_tokens: 400,
    system: 'You route requests inside Dash, a CRM and accounting app for a small advisory firm. Choose exactly one action id from the list, or "none" when nothing fits or the request needs a figure Dash must compute. Never invent an id, a number or a fact. For a money or calculation question choose the matching "ask:" action so Dash computes the answer from its own book. For a "do:" action fill args only with words the user actually said (company, person, note, when); leave a field out rather than guess it. Nothing you choose is sent or saved without the owner\u2019s approval.\n\nActions (id | label):\n' + list,
    tools: [{ name: 'dash_action', description: 'The one Dash action that best fulfils the request.', input_schema: { type: 'object', properties: { action: { type: 'string', enum: ids }, args: { type: 'object', properties: { company: { type: 'string' }, person: { type: 'string' }, note: { type: 'string' }, when: { type: 'string' } } }, why: { type: 'string', description: 'One short sentence on why this action fits.' }, confidence: { type: 'number', minimum: 0, maximum: 1 } }, required: ['action', 'why', 'confidence'] } }],
    tool_choice: { type: 'tool', name: 'dash_action' },
    messages: [{ role: 'user', content: (context && Array.isArray(context.turns) && context.turns.length ? 'Earlier in this conversation:\n' + context.turns.slice(-6).map(t => '- ' + String(t).slice(0, 160)).join('\n') + '\n' : context && context.last ? 'Previous request: ' + String(context.last).slice(0, 200) + '\n' : '') + (context && context.view ? 'Screen open now: ' + String(context.view).slice(0, 60) + '\n' : '') + 'Request: ' + String(q).slice(0, 400) }],
  };
}

export function readAnswer(d, actions) {
  const block = (d && Array.isArray(d.content) ? d.content : []).find(b => b && b.type === 'tool_use' && b.name === 'dash_action');
  const ids = new Set(actions.map(a => a.id));
  if (!block || !block.input) return { action: 'none', why: 'No routing came back', confidence: 0 };
  const a = String(block.input.action || 'none');
  const c = Math.max(0, Math.min(1, Number(block.input.confidence) || 0));
  const A = block.input.args && typeof block.input.args === 'object' ? block.input.args : {}; const args = {}; ['company', 'person', 'note', 'when'].forEach(k => { if (A[k] != null && String(A[k]).trim()) args[k] = String(A[k]).trim().slice(0, k === 'note' ? 400 : 120); });
  return ids.has(a) ? { action: a, args, why: String(block.input.why || '').slice(0, 200), confidence: c } : { action: 'none', why: String(block.input.why || 'Nothing in the list fits').slice(0, 200), confidence: a === 'none' ? c : 0 };
}

export default async function handler(req, res) {
  if (cors(req, res, 'POST')) return;
  if (req.method !== 'POST') { res.status(405).json({ error: 'Use POST' }); return; }
  if (gate(req, res, 4400000)) return;   /* Item 560: a receipt photo may run to about 4 MB; every other kind keeps the 300 KB cap below */
  { let b0 = req.body; if (typeof b0 === 'string') { try { b0 = JSON.parse(b0); } catch (e) { b0 = {}; } } if (!(b0 && b0.kind === 'ocr') && Number(req.headers['content-length'] || 0) > 300000) { res.status(413).json({ ok: false, error: 'too_large' }); return; } if (b0 && b0.kind === 'pick') { req.body = b0; return pickHandler(req, res); } if (b0 && MODEL_KINDS.indexOf(b0.kind) !== -1) return modelHandler(req, res, b0); }
  const key = String(process.env.ANTHROPIC_API_KEY || '').trim().split(/\s+/)[0]; /* a pasted value can carry stray line breaks or a second copy */
  if (!key) { res.status(503).json({ ok: false, error: 'not_configured', what: 'ANTHROPIC_API_KEY' }); return; }
  try {
    let body = req.body; if (typeof body === 'string') { try { body = JSON.parse(body); } catch (e) { body = {}; } }
    const q = String((body && body.q) || '').trim(); const actions = clean(body && body.actions);
    if (!q) { res.status(400).json({ ok: false, error: 'No request' }); return; }
    if (!actions.length) { res.status(400).json({ ok: false, error: 'No actions' }); return; }
    const r = await fetch((process.env.ANTHROPIC_BASE || 'https://api.anthropic.com') + '/v1/messages', {
      method: 'POST', headers: { Authorization: 'Bearer ' + key, 'anthropic-version': process.env.ANTHROPIC_VERSION || '2023-06-01', 'content-type': 'application/json' },
      body: JSON.stringify(buildRequest(q, actions, body.context || {}, process.env.ANTHROPIC_MODEL || 'claude-haiku-5-5')),
    });
    if (!r.ok) { const d = await r.text().catch(() => ''); res.status(502).json({ ok: false, error: 'intent_provider', status: r.status, detail: d.slice(0, 300) }); return; }
    const out = readAnswer(await r.json(), actions);
    res.setHeader('Cache-Control', 'no-store'); res.status(200).json(Object.assign({ ok: true }, out));
  } catch (e) {
    res.status(500).json({ ok: false, error: 'intent_failed' }); /* the thrown text can carry request headers, so it is never echoed */
  }
}
