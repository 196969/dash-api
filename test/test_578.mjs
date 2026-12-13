// Item 578 · Dash Ascend email: the reminder plan by known answer, the run against stand-ins for Supabase and Resend (a person gets
// each reminder once however often the run is called), and the admin-only invite. node test/test_578.mjs
import http from 'node:http';
const fails = []; const ok = (c, m) => { if (!c) fails.push(m); };
const M = await import('../api/_ascendmail.js');
const C1 = { id: 'c1', name: 'Acme Staffing', active: true, settings: { emails: true, cycle: { name: 'H1 2027', due: '2026-12-25' } } };
const C2 = { id: 'c2', name: 'Quiet Co', active: true, settings: { emails: false } };
const P = [
  { id: 'a', company_id: 'c1', email: 'ann@acme.test', name: 'Ann Admin', active: true, user_id: 'u1', email_reminders: true },
  { id: 'b', company_id: 'c1', email: 'bo@acme.test', name: 'Bo Done', active: true, user_id: 'u2', email_reminders: true },
  { id: 'c', company_id: 'c1', email: 'cy@acme.test', name: 'Cy Off', active: true, user_id: 'u3', email_reminders: false },
  { id: 'd', company_id: 'c1', email: 'di@acme.test', name: 'Di New', active: true, user_id: null, email_reminders: true },
  { id: 'e', company_id: 'c2', email: 'ed@quiet.test', name: 'Ed Quiet', active: true, user_id: 'u5', email_reminders: true },
];
const fri = new Date('2026-12-18T14:00:00Z');   // a Friday, seven days before the cycle is due
const wk = M.isoWeek(fri);
let pl = M.plan(fri, { companies: [C1, C2], people: P, checkins: [{ company_id: 'c1', person_id: 'b' }], taken: [], selfs: [{ company_id: 'c1', person_id: 'a', cycle: 'H1 2027' }], log: [] });
const key = x => x.person.id + ':' + x.kind;
ok(JSON.stringify(pl.map(key).sort()) === JSON.stringify(['a:checkin', 'b:review']), 'Friday, a week before the cycle is due: Ann gets the check-in reminder, Bo the review reminder, no one else (' + pl.map(key) + ')');
ok(!pl.some(x => x.person.id === 'c'), 'a person who turned reminders off gets none');
ok(!pl.some(x => x.person.id === 'd'), 'a person who has never signed in gets no reminder');
ok(!pl.some(x => x.company.id === 'c2'), 'a company whose admin left emails off gets none');
pl = M.plan(fri, { companies: [C1], people: P, checkins: [], taken: [], selfs: [], log: [{ company_id: 'c1', person_id: 'a', kind: 'checkin', period: wk }] });
ok(!pl.some(x => x.person.id === 'a' && x.kind === 'checkin'), 'a reminder already in the send log is not planned again');
const mon = new Date('2027-01-04T14:00:00Z');   // the first Monday of January
pl = M.plan(mon, { companies: [C1], people: P, checkins: [], taken: [{ company_id: 'c1', person_id: 'b' }], selfs: [], log: [] });
ok(JSON.stringify(pl.map(key).sort()) === JSON.stringify(['a:survey']), 'the first Monday: a survey reminder to those who have not answered (' + pl.map(key) + ')');
ok(M.plan(new Date('2027-01-11T14:00:00Z'), { companies: [C1], people: P }).length === 0, 'the second Monday sends nothing');
const L = M.layout('Title <x>', ['Line & one'], { label: 'Open', url: 'https://x.test/?a=1&b=2' });
ok(L.html.includes('Title &lt;x&gt;') && L.html.includes('Line &amp; one') && L.text.includes('Open: https://x.test/?a=1&b=2') && L.html.includes('#0D1526'), 'the layout escapes text, carries the DashRite band and a plain-text twin');

// The run and the invite against stand-ins
const LOG = []; const SENT = []; const CLOG = []; const POSTS = [];
const srv = http.createServer((req, res) => { let b = []; req.on('data', c => b.push(c)); req.on('end', () => {
  const u = new URL(req.url, 'http://x'); const body = b.length ? JSON.parse(Buffer.concat(b).toString()) : null; res.setHeader('content-type', 'application/json');
  if (u.pathname === '/emails') { SENT.push(body); res.end(JSON.stringify({ id: 'em' + SENT.length })); return; }
  if (u.pathname === '/teams') { POSTS.push(body); res.end('1'); return; }
  const t = u.pathname.replace('/rest/v1/', '');
  if (t === 'ascend_mail_log' && req.method === 'POST') { const r = body[0]; const k = [r.company_id, r.person_id, r.kind, r.period].join('|'); if (LOG.includes(k)) { res.end('[]'); return; } LOG.push(k); res.end(JSON.stringify([r])); return; }
  if (t === 'ascend_mail_log') { res.end('[]'); return; }
  if (t === 'ascend_channels') { res.end(JSON.stringify([{ company_id: 'c1', kind: 'teams', url: base + '/teams' }])); return; }
  if (t === 'ascend_channel_log' && req.method === 'POST') { const r = body[0]; const k = r.company_id + '|' + r.kind + '|' + r.period; if (CLOG.includes(k)) { res.end('[]'); return; } CLOG.push(k); res.end(JSON.stringify([r])); return; }
  if (t === 'ascend_companies') { res.end(JSON.stringify(u.searchParams.get('id') ? [C1] : [C1, C2])); return; }
  if (t === 'ascend_people') { if (u.searchParams.get('access') === 'eq.admin') { res.end(JSON.stringify(u.searchParams.get('user_id') === 'eq.u1' ? [{ id: 'a' }] : [])); return; } if (u.searchParams.get('id')) { res.end(JSON.stringify(P.filter(p => 'eq.' + p.id === u.searchParams.get('id')))); return; } res.end(JSON.stringify(P)); return; }
  if (t === 'ascend_items') { res.end(JSON.stringify(u.searchParams.get('kind') === 'eq.checkin' ? [{ company_id: 'c1', person_id: 'b' }] : [{ company_id: 'c1', person_id: 'a', cycle: 'H1 2027' }])); return; }
  res.end('[]');
}); });
await new Promise(r => srv.listen(0, r)); const base = 'http://127.0.0.1:' + srv.address().port;
process.env.SUPABASE_URL = base; process.env.SUPABASE_SERVICE_ROLE_KEY = 'svc'; process.env.RESEND_API_KEY = 'test-resend'; process.env.RESEND_BASE = base;
let t = await M.run(fri);
ok(t.channels === 1 && POSTS.length === 1 && /Acme Staffing/.test(JSON.stringify(POSTS[0])) && /1 of 4 check-ins are in/.test(JSON.stringify(POSTS[0])), 'Item 579: Friday posts one count-only line to the Teams channel (' + JSON.stringify(POSTS[0] || t).slice(0, 220) + ')');
ok(!/Bo Done|Ann Admin|Cy Off|Di New/.test(JSON.stringify(POSTS)), 'Item 579 PLANT: the channel post names no one');
ok(t.sent === 2 && SENT.length === 2, 'the Friday run sends two emails (' + JSON.stringify(t) + ')');
ok(SENT.every(s => s.from === 'Dash Ascend <ascend@mail.dashriteadvisory.com>' && s.reply_to === 'TEdick@dashriteadvisory.com'), 'from DashRite’s sending domain, replies to the Chair');
t = await M.run(fri); ok(t.channels === 0 && POSTS.length === 1, 'Item 579: the channel gets one post a week'); ok(t.sent === 0 && t.already === 2 && SENT.length === 2, 'PLANT: a second run the same day sends nothing more (' + JSON.stringify(t) + ')');
let r = await M.invite({ id: 'u2' }, 'c1', 'd'); ok(r.code === 403, 'PLANT: someone who is not the admin cannot send an invite');
r = await M.invite({ id: 'u1' }, 'c1', 'd'); ok(r.code === 200 && r.sent === true && SENT[SENT.length - 1].to[0] === 'di@acme.test' && /Dash Ascend at Acme Staffing/.test(SENT[SENT.length - 1].subject), 'the admin invites Di (' + JSON.stringify(r) + ')');
r = await M.invite({ id: 'u1' }, 'c1', 'd'); ok(r.code === 200 && r.sent === false, 'a second invite the same day is not sent');
delete process.env.RESEND_API_KEY; ok(M.mailReady() === false, 'with no Resend key, email reads not configured');
srv.close();
if (fails.length) { console.log('test_578 FAILED:\n- ' + fails.join('\n- ')); process.exit(1); } else console.log('test_578: all passed');
