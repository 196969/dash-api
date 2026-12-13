// Item 581 · Dash Ascend phone notifications, by known answer against stand-ins for Supabase and a push service.
// Proves: the server makes its own signing key once and reuses it; only a signed-in member can add a device; nobody can remove
// another person's device; a notification arrives encrypted and decrypts, with the phone's own key, to the title and line sent;
// a device the push service reports gone is dropped; the reminder run reaches a person by phone even with email off.
//   node test/test_581.mjs
import http from 'node:http'; import https from 'node:https'; import crypto from 'node:crypto';
import { execFileSync } from 'node:child_process'; import fs from 'node:fs'; import os from 'node:os'; import path from 'node:path';
import * as ece from 'http_ece';
const fails = []; const ok = (c, m) => { if (!c) fails.push(m); };

// a stand-in push service over HTTPS (web-push always speaks HTTPS)
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'push-'));
execFileSync('openssl', ['req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-keyout', dir + '/k.pem', '-out', dir + '/c.pem', '-days', '1', '-subj', '/CN=127.0.0.1'], { stdio: 'ignore' });
process.env.NODE_TLS_REJECT_UNAUTHORIZED = '0';
const GOT = []; let gone = new Set();
const push = https.createServer({ key: fs.readFileSync(dir + '/k.pem'), cert: fs.readFileSync(dir + '/c.pem') }, (req, res) => { const b = []; req.on('data', c => b.push(c)); req.on('end', () => {
  GOT.push({ path: req.url, headers: req.headers, body: Buffer.concat(b) }); res.statusCode = gone.has(req.url) ? 410 : 201; res.end(); }); });
await new Promise(r => push.listen(0, '127.0.0.1', r)); const pbase = 'https://127.0.0.1:' + push.address().port;

// a phone: its own key pair and auth secret, as a browser's PushManager makes them
const phone = crypto.createECDH('prime256v1'); phone.generateKeys(); const authSecret = crypto.randomBytes(16);
const b64u = b => Buffer.from(b).toString('base64url');
const SUB = { endpoint: pbase + '/ep/ann-phone', keys: { p256dh: b64u(phone.getPublicKey()), auth: b64u(authSecret) } };

// a stand-in Supabase
const DB = { keys: [], subs: [], people: [{ id: 'a', company_id: 'c1', user_id: 'u1', active: true, name: 'Ann Admin', email: 'ann@acme.test', email_reminders: true }, { id: 'b', company_id: 'c1', user_id: 'u2', active: true, name: 'Bo', email: 'bo@acme.test', email_reminders: true }] };
let keyInserts = 0;
const C1 = { id: 'c1', name: 'Acme Staffing', active: true, settings: { emails: true } };
const sb = http.createServer((req, res) => { const b = []; req.on('data', c => b.push(c)); req.on('end', () => {
  const u = new URL(req.url, 'http://x'); const t = u.pathname.replace('/rest/v1/', ''); const body = b.length ? JSON.parse(Buffer.concat(b).toString()) : null; const q = k => (u.searchParams.get(k) || '').replace(/^eq\./, '');
  res.setHeader('content-type', 'application/json');
  if (t === 'ascend_push_keys') { if (req.method === 'POST') { keyInserts++; if (!DB.keys.length) DB.keys.push(body[0]); return res.end(''); } return res.end(JSON.stringify(DB.keys)); }
  if (t === 'ascend_push_subs') {
    if (req.method === 'POST') { const r = body[0]; DB.subs = DB.subs.filter(s => s.endpoint !== r.endpoint).concat([r]); return res.end(''); }
    if (req.method === 'DELETE') { DB.subs = DB.subs.filter(s => s.endpoint !== decodeURIComponent(q('endpoint'))); return res.end(''); }
    if (req.method === 'PATCH') return res.end('');
    let rows = DB.subs; if (q('person_id')) rows = rows.filter(s => s.person_id === q('person_id')); if (q('endpoint')) rows = rows.filter(s => s.endpoint === decodeURIComponent(q('endpoint')));
    return res.end(JSON.stringify(rows));
  }
  if (t === 'ascend_people') { let rows = DB.people.filter(p => p.active); if (q('company_id')) rows = rows.filter(p => p.company_id === q('company_id')); if (q('user_id')) rows = rows.filter(p => p.user_id === q('user_id')); if (q('id')) rows = rows.filter(p => p.id === q('id')); return res.end(JSON.stringify(rows)); }
  if (t === 'ascend_companies') return res.end(JSON.stringify([C1]));
  if (t === 'ascend_mail_log' && req.method === 'POST') return res.end(JSON.stringify(body));
  res.end('[]');
}); });
await new Promise(r => sb.listen(0, '127.0.0.1', r));
process.env.SUPABASE_URL = 'http://127.0.0.1:' + sb.address().port; process.env.SUPABASE_SERVICE_ROLE_KEY = 'svc'; delete process.env.RESEND_API_KEY;

const P = await import('../api/_ascendpush.js');
// 1 · the signing key: made once, kept, reused
const k1 = await P.publicKey(); const k2 = await P.publicKey();
ok(/^[A-Za-z0-9_-]{80,}$/.test(k1) && k1 === k2 && keyInserts === 1 && DB.keys.length === 1 && DB.keys[0].private_key, 'the server makes one signing key pair on first use and keeps it (' + keyInserts + ' inserts)');

// 2 · adding a device
ok(!P.validSub({ endpoint: 'http://insecure.test/x', keys: SUB.keys }) && !P.validSub({ endpoint: SUB.endpoint, keys: { p256dh: 'not base64!', auth: 'x' } }) && P.validSub(SUB), 'a device must be an https endpoint with well-formed keys');
let r = await P.subscribe({ id: 'u9' }, 'c1', SUB); ok(r.code === 403 && !DB.subs.length, 'PLANT: someone not in the company cannot add a device');
r = await P.subscribe({ id: 'u1' }, 'c1', { endpoint: 'nope' }); ok(r.code === 400, 'a malformed device is refused');
r = await P.subscribe({ id: 'u1' }, 'c1', SUB, 'iPhone'); ok(r.code === 200 && r.devices === 1 && DB.subs[0].person_id === 'a' && DB.subs[0].label === 'iPhone', 'Ann adds her phone (' + JSON.stringify(r) + ')');

// 3 · a test notification arrives encrypted and decrypts with the phone's key
r = await P.test({ id: 'u1' }, 'c1'); ok(r.code === 200 && r.sent === 1 && GOT.length === 1, 'the test notification is sent (' + JSON.stringify(r) + ')');
const g = GOT[0];
ok(g.headers['content-encoding'] === 'aes128gcm' && /^vapid t=[\w-]+\.[\w-]+\.[\w-]+, k=[\w-]+$/.test(g.headers.authorization || '') && g.headers.ttl === '86400', 'it is signed (VAPID) and encrypted (aes128gcm)');
const jwt = JSON.parse(Buffer.from(g.headers.authorization.split('t=')[1].split('.')[1], 'base64url').toString());
ok(jwt.aud === pbase && jwt.sub === 'mailto:TEdick@dashriteadvisory.com' && jwt.exp > Date.now() / 1000, 'the signature names the push service and DashRite as the sender');
let plain = null; try { plain = JSON.parse(ece.decrypt(g.body, { version: 'aes128gcm', privateKey: phone, authSecret: b64u(authSecret) }).toString()); } catch (e) { plain = { err: e.message }; }
ok(plain && plain.title === 'Dash Ascend' && /Notifications are on/.test(plain.body) && plain.url === 'https://ascend.dashriteadvisory.com/', 'the phone decrypts it to the title, line and address sent (' + JSON.stringify(plain) + ')');
const wrong = crypto.createECDH('prime256v1'); wrong.generateKeys(); let leaked = true; try { ece.decrypt(g.body, { version: 'aes128gcm', privateKey: wrong, authSecret: b64u(authSecret) }); } catch (e) { leaked = false; }
ok(!leaked, 'PLANT: another device\'s key cannot read it');

// 4 · removing a device: only your own
r = await P.unsubscribe({ id: 'u2' }, SUB.endpoint); ok(r.code === 403 && DB.subs.length === 1, 'PLANT: Bo cannot remove Ann\'s phone');

// 5 · the reminder run reaches Ann by phone with email off
const M = await import('../api/_ascendmail.js'); GOT.length = 0;
const t = await M.run(new Date('2026-12-18T14:00:00Z'));
ok(t.mail === 'not_configured' && t.sent >= 1 && GOT.length >= 1, 'with email off, the Friday reminder still reaches the phone (' + JSON.stringify(t) + ')');
const rem = JSON.parse(ece.decrypt(GOT[0].body, { version: 'aes128gcm', privateKey: phone, authSecret: b64u(authSecret) }).toString());
ok(/check-in/i.test(rem.title) && rem.tag === 'ascend-checkin' && !/wins|roadblock answer/i.test(JSON.stringify(rem).replace(/Your wins/, '')), 'the reminder carries the check-in title and no one\'s record (' + JSON.stringify(rem) + ')');

// 6 · a device the push service says is gone is dropped
gone.add('/ep/ann-phone'); r = await P.test({ id: 'u1' }, 'c1'); ok(r.sent === 0 && DB.subs.length === 0, 'a device reported gone (410) is removed');
r = await P.unsubscribe({ id: 'u1' }, SUB.endpoint); ok(r.code === 200 && r.on === false, 'removing a device that is already gone is fine');

push.close(); sb.close();
if (fails.length) { console.log('test_581 FAILED:\n- ' + fails.join('\n- ')); process.exit(1); } else console.log('test_581: all passed');
