// Item 508 · known-answer tests for the lock, the walk-through picker and action details. node test/test_508.mjs
import http from 'node:http';
const fails = []; const ok = (c, m) => { if (!c) fails.push(m); };
let last = {};
const srv = http.createServer((req, res) => { let b = []; req.on('data', c => b.push(c)); req.on('end', () => { last = { headers: req.headers, body: Buffer.concat(b) };
  const j = JSON.parse(last.body.toString() || '{}'); res.setHeader('content-type', 'application/json');
  if (j.tool_choice && j.tool_choice.name === 'pick_services') { res.end(JSON.stringify({ content: [{ type: 'tool_use', name: 'pick_services', input: { picks: ['Monthly bookkeeping', 'Made-up service', 'Monthly bookkeeping', 'Fractional Chief Financial Officer'] } }] })); return; }
  if (j.tool_choice && j.tool_choice.name === 'dash_action') { res.end(JSON.stringify({ content: [{ type: 'tool_use', name: 'dash_action', input: { action: 'do:logcall', args: { company: 'Smithfield Foods', note: 'Interested, wants pricing', when: 'Friday', extra: 'dropped' }, why: 'A call to log', confidence: 0.9 } }] })); return; }
  res.statusCode = 404; res.end('{}'); }); });
await new Promise(r => srv.listen(0, r)); process.env.ANTHROPIC_BASE = 'http://127.0.0.1:' + srv.address().port; process.env.ANTHROPIC_API_KEY = 'test-anthropic'; process.env.ALLOW_ORIGIN = 'https://196969.github.io';
const call = async (mod, body, headers) => { const out = { code: 0, json: null, headers: {} }; const res = { setHeader: (k, v) => { out.headers[k] = v; }, status(c) { out.code = c; return this; }, json(j) { out.json = j; return this; }, end() { return this; }, send() { return this; } };
  await mod.default({ method: 'POST', headers: Object.assign({ origin: 'https://196969.github.io', 'x-forwarded-for': '1.1.1.1' }, headers || {}), body }, res); return out; };
const ss = await import('../api/_ss.js'); const intentMod = await import('../api/intent.js'); const pick = { default: (req, res) => { req.body = Object.assign({ kind: 'pick' }, req.body); return intentMod.default(req, res); } }; const intent = await import('../api/intent.js'); const tts = await import('../api/tts.js');
const svc = ['Monthly bookkeeping', 'Payroll processing and payroll-tax filing', 'Fractional Chief Financial Officer'];
let r = await call(pick, { text: 'books and a part-time finance lead', services: svc }); ok(r.code === 200 && JSON.stringify(r.json.picks) === JSON.stringify(['Monthly bookkeeping', 'Fractional Chief Financial Officer']), 'pick returns only listed names, once each (' + JSON.stringify(r.json) + ')');
const sent = JSON.parse(last.body.toString()); ok(JSON.stringify(sent.tools[0].input_schema.properties.picks.items.enum) === JSON.stringify(svc), 'pick offers exactly the catalog names');
ok(last.headers['authorization'] === 'Bearer test-anthropic', 'pick sends the key as a bearer token');
r = await call(pick, { text: 'x', services: svc }, { origin: 'https://evil.example' }); ok(r.code === 403 && r.json.error === 'origin_not_allowed', 'PLANT: a foreign site is refused (' + r.code + ')');
r = await call(pick, { text: 'x', services: svc }, { origin: '' }); ok(r.code === 403, 'PLANT: a request with no site is refused');
r = await call(tts, { text: 'hello' }, { origin: 'https://evil.example' }); ok(r.code === 403, 'PLANT: tts refuses a foreign site');
r = await call(pick, { text: 'x', services: svc }, { 'content-length': '999999' }); ok(r.code === 413, 'pick refuses an oversized body');
ss.resetGate(); process.env.RATE_PER_MIN = '3'; const codes = []; for (let i = 0; i < 4; i++) codes.push((await call(pick, { text: 'books', services: svc }, { 'x-forwarded-for': '9.9.9.9' })).code);
ok(JSON.stringify(codes) === '[200,200,200,429]', 'PLANT: the fourth call in a minute from one address is refused (' + codes + ')');
ok((await call(pick, { text: 'books', services: svc }, { 'x-forwarded-for': '8.8.8.8' })).code === 200, 'another address is still served');
delete process.env.RATE_PER_MIN; ss.resetGate();
const actions = [{ id: 'do:logcall', label: 'Log a call' }, { id: 'open:dash', label: 'Open Today' }];
r = await call(intent, { q: 'log that I called Smithfield, interested, follow up Friday', actions, context: { turns: ['show me my hot leads', 'open Smithfield'] } });
ok(r.code === 200 && r.json.action === 'do:logcall' && r.json.args.company === 'Smithfield Foods' && r.json.args.when === 'Friday' && !('extra' in r.json.args), 'intent returns the action with only the four known details (' + JSON.stringify(r.json) + ')');
const s2 = JSON.parse(last.body.toString()); ok(/Earlier in this conversation:\n- show me my hot leads\n- open Smithfield/.test(s2.messages[0].content), 'intent carries the earlier turns');
srv.close(); console.log(fails.length ? 'FAIL\n - ' + fails.join('\n - ') : 'PASS: 11 checks on the lock, /api/pick and action details'); process.exit(fails.length ? 1 : 0);
