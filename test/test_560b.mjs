// Item 560 · the webhook receiver, the Teams and Slack channel, and the one billing function. node test/test_560b.mjs
import http from 'node:http'; import crypto from 'node:crypto'; import { Readable } from 'node:stream';
const fails = []; const ok = (c, m) => { if (!c) fails.push(m); };
let last = null; const srv = http.createServer((req, res) => { let b = []; req.on('data', c => b.push(c)); req.on('end', () => { last = { url: req.url, body: JSON.parse(Buffer.concat(b).toString() || '{}') }; res.statusCode = req.url.includes('refuse') ? 400 : 200; res.end('1'); }); });
await new Promise(r => srv.listen(0, r)); const base = 'http://127.0.0.1:' + srv.address().port;
process.env.ALLOW_ORIGIN = 'https://196969.github.io'; process.env.NOTIFY_TEST_BASE = '1'; delete process.env.SUPABASE_URL;
const mkres = () => { const o = { code: 0, json: null, h: {} }; o.res = { setHeader: (k, v) => { o.h[k] = v; }, status(c) { o.code = c; return this; }, json(j) { o.json = j; return this; }, end() { return this; } }; return o; };
const raw = (method, headers, body, query) => { const s = Readable.from([Buffer.from(body || '')]); s.method = method; s.headers = Object.assign({ origin: 'https://196969.github.io', 'x-forwarded-for': '3.3.3.' + Math.floor(Math.random() * 200) }, headers || {}); s.query = query || {}; return s; };
// hooks
const hooks = await import('../api/hooks.js'); process.env.QBO_WEBHOOK_VERIFIER = 'verifier-token';
const ev = JSON.stringify({ eventNotifications: [{ realmId: '9341', dataChangeEvent: { entities: [{ name: 'Invoice', id: '145', operation: 'Create', lastUpdated: '2026-12-12T17:00:00Z' }, { name: 'Payment', id: '77', operation: 'Update', lastUpdated: '2026-12-12T17:01:00Z' }] } }] });
const sig = crypto.createHmac('sha256', 'verifier-token').update(ev).digest('base64');
let o = mkres(); await hooks.default(raw('POST', { 'intuit-signature': sig }, ev, { source: 'qbo' }), o.res); ok(o.code === 200 && o.json.received === 2, 'a signed QuickBooks event is received as two rows (' + JSON.stringify(o.json) + ')');
o = mkres(); await hooks.default(raw('POST', { 'intuit-signature': 'AAAA' + sig.slice(4) }, ev, { source: 'qbo' }), o.res); ok(o.code === 401, 'PLANT: a bad signature is refused');
o = mkres(); await hooks.default(raw('POST', {}, ev, { source: 'qbo' }), o.res); ok(o.code === 401, 'PLANT: a missing signature is refused');
o = mkres(); await hooks.default(raw('POST', { 'intuit-signature': sig }, ev, { source: 'stripe' }), o.res); ok(o.code === 404, 'an unknown source is refused');
o = mkres(); await hooks.default(raw('GET', {}, '', {}), o.res); ok(o.code === 200 && o.json.kept === 'memory' && o.json.events.length === 2 && o.json.events[0].entity === 'Payment' && /Not kept/.test(o.json.note), 'GET lists the events and says they are not kept (' + JSON.stringify(o.json).slice(0, 160) + ')');
o = mkres(); await hooks.default(raw('GET', { origin: 'https://evil.example' }, '', {}), o.res); ok(o.code === 403, 'PLANT: a foreign site cannot read the events');
delete process.env.QBO_WEBHOOK_VERIFIER; o = mkres(); await hooks.default(raw('POST', { 'intuit-signature': sig }, ev, { source: 'qbo' }), o.res); ok(o.code === 503, 'with no verifier the receiver reads not_configured');
// notify
const notify = await import('../api/notify.js');
const call = async (body, headers) => { const x = mkres(); await notify.default({ method: 'POST', headers: Object.assign({ origin: 'https://196969.github.io', 'x-forwarded-for': '4.4.4.' + Math.floor(Math.random() * 200) }, headers || {}), body }, x.res); return x; };
o = await call({ channel: 'slack', text: 'Plant' }); ok(o.code === 503 && o.json.what === 'SLACK_WEBHOOK_URL', 'Slack reads not_configured until its address is set');
process.env.SLACK_WEBHOOK_URL = base + '/slack'; process.env.TEAMS_WEBHOOK_URL = base + '/teams';
o = await call({ channel: 'slack', text: 'Friday check: 2 logged' }); ok(o.code === 200 && last.url === '/slack' && last.body.text === 'Friday check: 2 logged', 'Slack posts the text Dash sent (' + JSON.stringify(last) + ')');
o = await call({ channel: 'teams', text: 'Friday check: 2 logged' }); ok(o.code === 200 && last.url === '/teams' && last.body.attachments[0].content.body[0].text === 'Friday check: 2 logged', 'Teams posts an Adaptive Card with the text');
ok(!JSON.stringify(o.json).includes(base), 'the channel address is never returned');
o = await call({ channel: 'email', text: 'x' }); ok(o.code === 400, 'PLANT: an unknown channel is refused');
o = await call({ channel: 'slack', text: '' }); ok(o.code === 400, 'an empty message is refused');
o = await call({ channel: 'slack', text: 'x' }, { origin: 'https://evil.example' }); ok(o.code === 403, 'PLANT: a foreign site cannot post');
delete process.env.NOTIFY_TEST_BASE; o = await call({ channel: 'slack', text: 'x' }); ok(o.code === 503 && o.json.error === 'bad_address', 'PLANT: a Slack address that is not hooks.slack.com is refused');
// billing as one function
const billing = await import('../api/billing.js');
o = mkres(); await billing.default(Object.assign(raw('POST', {}, '{}', { op: 'nothing' })), o.res); ok(o.code === 404, 'an unknown billing op is refused');
o = mkres(); await billing.default(raw('POST', {}, '{"product":"books"}', { op: 'checkout' }), o.res); ok(o.code === 503 && o.json.what === 'billing', 'checkout still reads not_configured through the one function (' + JSON.stringify(o.json) + ')');
o = mkres(); await billing.default(raw('POST', {}, '{}', { op: 'webhook' }), o.res); ok(o.code === 503, 'the Stripe webhook still answers through the one function');
srv.close(); if (fails.length) { console.log('FAIL\n' + fails.join('\n')); process.exit(1); } console.log('test_560b: all passed');
