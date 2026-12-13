// Item 560 · known-answer tests for the model layer: routing, drafts only, Find cites only rules sent, receipt fields only as printed, the cost meter, the lock. node test/test_560.mjs
import http from 'node:http';
const fails = []; const ok = (c, m) => { if (!c) fails.push(m); };
let last = {};
const srv = http.createServer((req, res) => { let b = []; req.on('data', c => b.push(c)); req.on('end', () => { last = { headers: req.headers, body: JSON.parse(Buffer.concat(b).toString() || '{}') }; res.setHeader('content-type', 'application/json');
  const j = last.body; const usage = { input_tokens: 120, output_tokens: 45 };
  if (j.tool_choice && j.tool_choice.name === 'receipt') { res.end(JSON.stringify({ usage, content: [{ type: 'tool_use', name: 'receipt', input: { merchant: 'FedEx Office', total: '$9.12', date: '', tax: ' ' } }] })); return; }
  if (/Rules:/.test(JSON.stringify(j.messages))) { res.end(JSON.stringify({ usage, content: [{ type: 'text', text: 'Send only from Outlook on the web [T1]. Also [Z99].' }] })); return; }
  res.end(JSON.stringify({ usage, content: [{ type: 'text', text: 'Subject: Next steps\n\nDear Pat, [to confirm]' }] })); }); });
await new Promise(r => srv.listen(0, r)); process.env.ANTHROPIC_BASE = 'http://127.0.0.1:' + srv.address().port; process.env.ANTHROPIC_API_KEY = 'test-anthropic'; process.env.ALLOW_ORIGIN = 'https://196969.github.io'; delete process.env.ANTHROPIC_MODEL; delete process.env.ANTHROPIC_DRAFT_MODEL;
const intent = await import('../api/intent.js'); const status = await import('../api/status.js');
const call = async (body, headers) => { const out = { code: 0, json: null }; const res = { setHeader() {}, status(c) { out.code = c; return this; }, json(j) { out.json = j; return this; }, end() { return this; } };
  await intent.default({ method: 'POST', headers: Object.assign({ origin: 'https://196969.github.io', 'x-forwarded-for': '2.2.2.' + Math.floor(Math.random() * 200) }, headers || {}), body }, res); return out; };
let r = await call({ kind: 'draft', to: 'Pat Lee, Acme', purpose: 'Follow up on the assessment', points: 'Thank them\nOffer a call', house: 'US English' });
ok(r.code === 200 && r.json.ok && /^Subject: Next steps/.test(r.json.text), 'draft returns the drafted text (' + JSON.stringify(r.json) + ')');
ok(last.body.model === 'claude-sonnet-5-5', 'draft routes to the drafting model (' + last.body.model + ')');
ok(r.json.usage && r.json.usage.input_tokens === 120 && r.json.usage.output_tokens === 45, 'draft carries the usage for the cost meter');
r = await call({ kind: 'find', q: 'how is prospect email sent', rules: [{ id: 'T1', text: 'Prospect email goes from Outlook on the web.', src: 'Standard, T1' }] });
ok(r.code === 200 && JSON.stringify(r.json.cites) === JSON.stringify(['T1']), 'find cites only rules that were sent (' + JSON.stringify(r.json.cites) + ')');
ok(last.body.model === 'claude-haiku-5-5', 'find routes to the fast model');
r = await call({ kind: 'find', q: 'anything', rules: [] }); ok(r.code === 400, 'PLANT: find with no rules is refused');
r = await call({ kind: 'ocr', media: 'image/png', data: 'iVBORw0KGgo=' });
ok(r.code === 200 && r.json.fields.merchant === 'FedEx Office' && r.json.fields.total === '$9.12' && !('date' in r.json.fields) && !('tax' in r.json.fields), 'ocr keeps only printed, non-empty fields (' + JSON.stringify(r.json.fields) + ')');
r = await call({ kind: 'ocr', media: 'text/html', data: 'x' }); ok(r.code === 400, 'PLANT: a non-image is refused');
r = await call({ kind: 'ascend', purpose: 'review', notes: 'Week 49: closed two orders. Roadblock: background checks.' });
ok(r.code === 200 && r.json.ok && r.json.kind === 'ascend' && typeof r.json.text === 'string', 'Item 577: Ascend Assist returns a draft (' + JSON.stringify(r.json) + ')');
ok(/Never give, suggest or imply a rating/.test(last.body.system) && /the person/.test(last.body.system), 'Item 577: Assist is told never to rate and to keep names out');
ok(last.body.model === 'claude-sonnet-5-5', 'Item 577: Assist routes to the drafting model');
r = await call({ kind: 'ascend', purpose: 'rate', notes: 'x' }); ok(r.code === 400, 'Item 577 PLANT: a purpose that is not a draft is refused');
r = await call({ kind: 'ascend', purpose: 'agenda', notes: '  ' }); ok(r.code === 400, 'Item 577 PLANT: Assist with no notes is refused');
r = await call({ kind: 'draft', purpose: 'x' }, { origin: 'https://evil.example' }); ok(r.code === 403, 'PLANT: a foreign site is refused');
r = await call({ kind: 'draft', purpose: 'x' }, { 'content-length': '400000' }); ok(r.code === 413, 'PLANT: a large non-receipt body is refused');
delete process.env.ANTHROPIC_API_KEY; r = await call({ kind: 'draft', purpose: 'x' }); ok(r.code === 503 && r.json.error === 'not_configured', 'with no key the model layer reads not_configured');
const so = { code: 0, json: null }; await status.default({ method: 'GET', headers: {} }, { setHeader() {}, status(c) { so.code = c; return this; }, json(j) { so.json = j; return this; }, end() { return this; } });
ok(so.json.model && so.json.model.routing.draft === 'claude-sonnet-5-5' && so.json.model.configured === false, 'status reports the model layer and its routing');
srv.close(); if (fails.length) { console.log('FAIL\n' + fails.join('\n')); process.exit(1); } console.log('test_560: all passed');
