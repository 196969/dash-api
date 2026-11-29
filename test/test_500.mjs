// Item 500 · known-answer tests for /api/stt and /api/intent against stand-in provider servers. node test/test_500.mjs
import http from 'node:http';
const fails = []; const ok = (c, m) => { if (!c) fails.push(m); };
let last = {};
const srv = http.createServer((req, res) => { let b = []; req.on('data', c => b.push(c)); req.on('end', () => { const body = Buffer.concat(b); last = { url: req.url, headers: req.headers, body };
  if (req.url === '/v1/speech-to-text') { res.setHeader('content-type', 'application/json'); res.end(JSON.stringify({ text: ' open the weekly review ', language_code: 'en', words: [{ type: 'word', text: 'open', logprob: -0.05 }, { type: 'spacing', text: ' ' }, { type: 'word', text: 'review', logprob: -0.15 }] })); return; }
  if (req.url === '/v1/messages') { const j = JSON.parse(body.toString()); const q = j.messages[0].content; const pick = /invent/.test(q) ? 'open:madeup' : /weekly/.test(q) ? 'open:friday' : 'none'; res.setHeader('content-type', 'application/json'); res.end(JSON.stringify({ content: [{ type: 'tool_use', id: 't1', name: 'dash_action', input: { action: pick, why: 'stand-in', confidence: 0.9 } }], stop_reason: 'tool_use' })); return; }
  res.statusCode = 404; res.end('no'); }); });
await new Promise(r => srv.listen(0, r)); const base = 'http://127.0.0.1:' + srv.address().port;
process.env.ELEVENLABS_BASE = base; process.env.ANTHROPIC_BASE = base; process.env.ALLOW_ORIGIN = 'https://196969.github.io';
const call = async (mod, body, method = 'POST') => { const out = { code: 0, json: null, headers: {} }; const res = { setHeader: (k, v) => { out.headers[k] = v; }, status(c) { out.code = c; return this; }, json(j) { out.json = j; return this; }, end() { return this; }, send() { return this; } };
  await mod.default({ method, headers: { origin: 'https://196969.github.io' }, body }, res); return out; };
const stt = await import('../api/stt.js'); const intent = await import('../api/intent.js');
delete process.env.ELEVENLABS_API_KEY; let r = await call(stt, { audio: 'AAAA' }); ok(r.code === 503 && r.json.error === 'not_configured', 'stt without a key must read not_configured');
process.env.ELEVENLABS_API_KEY = 'test-key'; const audio = Buffer.alloc(800, 7).toString('base64');
r = await call(stt, { audio, mime: 'audio/webm;codecs=opus', lang: 'en', vocab: ['Everlast', 'Built RITE!', 'bad{term}', 'a b c d e f', 'Everlast'] });
ok(r.code === 200 && r.json.text === 'open the weekly review', 'stt returns the trimmed transcript (' + JSON.stringify(r.json) + ')');
ok(r.json.confidence > 0.89 && r.json.confidence < 0.92, 'stt confidence is exp(mean logprob) = 0.905 (' + r.json.confidence + ')');
ok(last.headers['xi-api-key'] === 'test-key', 'stt sends the key in xi-api-key');
const form = last.body.toString('latin1'); ok(/name="model_id"\r\n\r\nscribe_v2/.test(form), 'stt sends model scribe_v2'); ok((form.match(/name="keyterms"/g) || []).length === 2, 'stt keeps 2 valid unique keyterms of 5'); ok(/name="language_code"\r\n\r\nen/.test(form), 'stt passes the language');
r = await call(stt, { audio: 'A'.repeat(4_000_001) }); ok(r.code === 413, 'stt refuses an oversized turn');
r = await call(stt, {}, 'GET'); ok(r.code === 405, 'stt refuses GET');
const actions = [{ id: 'open:friday', label: 'Open Weekly review' }, { id: 'ask:runway', label: 'Answer: runway' }, { id: 'bad id', label: 'x' }];
delete process.env.ANTHROPIC_API_KEY; r = await call(intent, { q: 'weekly review', actions }); ok(r.code === 503 && r.json.what === 'ANTHROPIC_API_KEY', 'intent without a key must read not_configured');
process.env.ANTHROPIC_API_KEY = 'test-anthropic';
r = await call(intent, { q: 'take me to the weekly thing', actions }); ok(r.code === 200 && r.json.action === 'open:friday', 'intent returns the routed action (' + JSON.stringify(r.json) + ')');
const sent = JSON.parse(last.body.toString()); ok(last.headers['authorization'] === 'Bearer test-anthropic' && last.headers['anthropic-version'] === '2023-06-01', 'intent sends the key as a bearer token with anthropic-version');
ok(sent.model === 'claude-haiku-5-5' && sent.tool_choice.name === 'dash_action', 'intent forces the one tool on claude-haiku-5-5');
ok(JSON.stringify(sent.tools[0].input_schema.properties.action.enum) === JSON.stringify(['open:friday', 'ask:runway', 'none']), 'intent offers only the clean action ids plus none');
r = await call(intent, { q: 'invent something', actions }); ok(r.json.action === 'none' && r.json.confidence === 0, 'PLANT: an invented action id must come back as none');
srv.close(); console.log(fails.length ? 'FAIL\n - ' + fails.join('\n - ') : 'PASS: 16 checks on /api/stt and /api/intent'); process.exit(fails.length ? 1 : 0);
