// Item 560 · the model layer for Dash Raptor · A World-Class ERP Software Program, served through /api/intent by kind (the Hobby plan allows twelve functions):
//   kind "draft": a correspondence draft in the house standard. Drafts only; nothing is sent from here or from Dash.
//   kind "find":  an answer drawn only from the Rulebook lines Dash sends, citing their IDs; with nothing that answers, it says so.
//   kind "ocr":   a receipt photo read into merchant, date, total, tax and category. Read only; nothing is posted to the books.
//   kind "ascend": Ascend Assist (Item 577): a draft of review evidence or a one-on-one agenda from notes the page sends with names
//                  removed. Drafts only: never a rating, a ranking or a decision. Off in a company until its admin switches it on.
// Routing: find and ocr use ANTHROPIC_MODEL (default claude-haiku-5-5); draft uses ANTHROPIC_DRAFT_MODEL (default claude-sonnet-5-5).
// The cost meter: every answer carries the provider's usage (input and output tokens). No money figure is produced here.
const MAX_OUT = { draft: 1200, find: 600, ocr: 400, ascend: 700 };
export const ASCEND_PURPOSES = { review: 'review evidence for a manager review: what the person did and the results, in short plain sentences', agenda: 'an agenda for a 15-minute one-on-one: wins, priorities, what is in the way, one piece of feedback each way, then actions' };
export function routeModel(kind, env) { return kind === 'draft' || kind === 'ascend' ? (env.ANTHROPIC_DRAFT_MODEL || 'claude-sonnet-5-5') : (env.ANTHROPIC_MODEL || 'claude-haiku-5-5'); }
const clip = (v, n) => String(v == null ? '' : v).slice(0, n);
export function cleanRules(list) { const out = []; for (const r of Array.isArray(list) ? list : []) { const id = clip(r && r.id, 40).trim(); const text = clip(r && r.text, 800).trim(); if (id && text) out.push({ id, text, src: clip(r && r.src, 160) }); if (out.length >= 25) break; } return out; }
export function buildModel(kind, body, model) {
  if (kind === 'draft') {
    return { model, max_tokens: MAX_OUT.draft,
      system: 'You draft business correspondence for DashRite Advisory LLC. Follow the house standard you are given. Write only the letter: a subject line, then the body. Never invent a fact, figure, date, name, price or promise that the points do not state; where something is needed and not given, write [to confirm]. The draft is for the owner to read; it is never sent by you.',
      messages: [{ role: 'user', content: 'House standard: ' + clip(body.house, 600) + '\nTo: ' + clip(body.to, 200) + '\nPurpose: ' + clip(body.purpose, 400) + '\nPoints to make:\n' + clip(body.points, 3000) }] };
  }
  if (kind === 'find') {
    const rules = cleanRules(body.rules);
    return { model, max_tokens: MAX_OUT.find,
      system: 'Answer the question only from the rules given. Cite every rule you use by its ID in square brackets, e.g. [T1]. If the rules do not answer the question, say exactly: No rule on file answers that. Never add a rule, a fact or a figure of your own.',
      messages: [{ role: 'user', content: 'Rules:\n' + rules.map(r => '[' + r.id + '] ' + r.text + (r.src ? ' (source: ' + r.src + ')' : '')).join('\n') + '\n\nQuestion: ' + clip(body.q, 400) }] };
  }
  if (kind === 'ascend') {
    return { model, max_tokens: MAX_OUT.ascend,
      system: 'You draft performance-management text for a manager in a client company of DashRite Advisory. Use only the notes given; they refer to "the person". Never give, suggest or imply a rating, score, ranking, readiness, potential, pay or any decision. Never invent an achievement, figure, date, name or event; where something is needed and not given, write [to confirm]. Plain, specific, kind and direct US English. Output only the draft text, no heading and no preamble. A person reads and edits it before anything is saved.',
      messages: [{ role: 'user', content: 'Write: ' + ASCEND_PURPOSES[body.purpose] + '\n\nNotes:\n' + clip(body.notes, 4000) }] };
  }
  if (kind === 'ocr') {
    return { model, max_tokens: MAX_OUT.ocr,
      system: 'Read the receipt in the image. Report only what is printed. Leave a field out when it is not printed or not legible; never estimate it.',
      tools: [{ name: 'receipt', description: 'The fields printed on the receipt.', input_schema: { type: 'object', properties: { merchant: { type: 'string' }, date: { type: 'string', description: 'As printed' }, total: { type: 'string', description: 'As printed, with the currency symbol' }, tax: { type: 'string' }, category: { type: 'string', description: 'A plain expense category, e.g. Meals, Travel, Office supplies' } } } }],
      tool_choice: { type: 'tool', name: 'receipt' },
      messages: [{ role: 'user', content: [{ type: 'image', source: { type: 'base64', media_type: clip(body.media, 40), data: String(body.data || '') } }, { type: 'text', text: 'Read this receipt.' }] }] };
  }
  return null;
}
export function readModel(kind, d, body) {
  const usage = d && d.usage ? { input_tokens: Number(d.usage.input_tokens) || 0, output_tokens: Number(d.usage.output_tokens) || 0 } : { input_tokens: 0, output_tokens: 0 };
  const blocks = d && Array.isArray(d.content) ? d.content : [];
  if (kind === 'ocr') { const b = blocks.find(x => x && x.type === 'tool_use' && x.name === 'receipt'); const f = {}; ['merchant', 'date', 'total', 'tax', 'category'].forEach(k => { if (b && b.input && b.input[k] != null && String(b.input[k]).trim()) f[k] = clip(b.input[k], 120).trim(); }); return { fields: f, usage }; }
  const text = blocks.filter(x => x && x.type === 'text').map(x => x.text).join('\n').trim();
  if (kind === 'find') { const ids = new Set(cleanRules(body.rules).map(r => r.id)); const cites = [...new Set((text.match(/\[([^\]\s]{1,40})\]/g) || []).map(s => s.slice(1, -1)))].filter(id => ids.has(id)); return { text: clip(text, 3000), cites, usage }; }
  return { text: clip(text, 6000), usage };
}
export const MODEL_KINDS = ['draft', 'find', 'ocr', 'ascend'];
export async function modelHandler(req, res, body) {
  const key = String(process.env.ANTHROPIC_API_KEY || '').trim().split(/\s+/)[0];
  if (!key) { res.status(503).json({ ok: false, error: 'not_configured', what: 'ANTHROPIC_API_KEY' }); return; }
  const kind = String(body.kind || '');
  if (kind === 'draft' && !String(body.purpose || '').trim()) { res.status(400).json({ ok: false, error: 'No purpose' }); return; }
  if (kind === 'find' && (!String(body.q || '').trim() || !cleanRules(body.rules).length)) { res.status(400).json({ ok: false, error: 'No question or no rules' }); return; }
  if (kind === 'ascend' && (!ASCEND_PURPOSES[String(body.purpose || '')] || !String(body.notes || '').trim())) { res.status(400).json({ ok: false, error: 'No purpose or no notes' }); return; }
  if (kind === 'ocr' && (!/^image\/(png|jpeg|webp|gif)$/.test(String(body.media || '')) || !String(body.data || '').length)) { res.status(400).json({ ok: false, error: 'No image' }); return; }
  try {
    const r = await fetch((process.env.ANTHROPIC_BASE || 'https://api.anthropic.com') + '/v1/messages', {
      method: 'POST', headers: { Authorization: 'Bearer ' + key, 'anthropic-version': process.env.ANTHROPIC_VERSION || '2023-06-01', 'content-type': 'application/json' },
      body: JSON.stringify(buildModel(kind, body, routeModel(kind, process.env))),
    });
    if (!r.ok) { res.status(502).json({ ok: false, error: 'model_provider', status: r.status }); return; }
    res.setHeader('Cache-Control', 'no-store'); res.status(200).json(Object.assign({ ok: true, kind, model: routeModel(kind, process.env) }, readModel(kind, await r.json(), body)));
  } catch (e) { res.status(500).json({ ok: false, error: 'model_failed' }); }
}
