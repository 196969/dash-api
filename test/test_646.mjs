// Item 646 · text alerts: the daily digest's answers, the message, once a day, the test text's checks. node test/test_646.mjs
process.env.SUPABASE_URL = 'https://x.supabase.co'; process.env.SUPABASE_SERVICE_ROLE_KEY = 'svc'; process.env.TWILIO_ACCOUNT_SID = 'AC1'; process.env.TWILIO_AUTH_TOKEN = 'tok'; process.env.TWILIO_FROM = '+18885550100';
const M = await import('../api/_sms.js');
let pass = 0, fail = 0; const check = (n, ok, got) => { ok ? pass++ : fail++; console.log((ok ? 'PASS  ' : 'FAIL  ') + n + (ok ? '' : '  (got: ' + JSON.stringify(got) + ')')); };
const T = '2026-12-21';
check('1 numbers: 786-972-1252 becomes +17869721252', M.e164('786-972-1252') === '+17869721252');
check('2 numbers: (786) 972 1252 and +1 786 972 1252 too', M.e164('(786) 972 1252') === '+17869721252' && M.e164('+1 786 972 1252') === '+17869721252');
check('3 numbers: a short number is refused', M.e164('972-1252') === null);
check('4 New York day: 03:30 UTC on 21 Dec is still 20 Dec', M.nyDay(new Date('2026-12-21T03:30:00Z')) === '2026-12-20');
const crm = [{ kind: 'task', data: { title: 'a', due: '2026-12-19' } }, { kind: 'task', data: { title: 'b', due: '2026-12-19', done: true } }, { kind: 'enrollment', data: { status: 'Active', next_due: '2026-12-21' } }, { kind: 'enrollment', data: { status: 'Replied', next_due: '2026-12-01' } }, { kind: 'deal', data: { stage: 'Qualified', next_date: '2026-12-30', close: '2026-12-10' } }, { kind: 'deal', data: { stage: 'Won', close: '2026-01-01' } }, { kind: 'deal', data: { stage: 'Lead in' } }];
let d = M.digest('crm', crm, T);
check('5 Raptor: one touch due, one overdue task, one deal with no or a late next step, one past its close date', JSON.stringify(d) === JSON.stringify(['1 touch due', '1 overdue task', '1 deal with no next step or a late one', '1 deal past its close date']), d);
const books = [{ kind: 'invoice', data: { status: 'Sent', due: '2026-12-01' } }, { kind: 'invoice', data: { status: 'Paid', due: '2026-12-01' } }, { kind: 'bill', data: { status: 'To pay', due: '2026-12-27' } }, { kind: 'bill', data: { status: 'To pay', due: '2027-01-15' } }, { kind: 'payrun', data: { paydate: '2026-12-23', approved: false } }, { kind: 'paychange', data: { status: 'For the owner' } }, { kind: 'setting', data: { key: 'books', lock_date: '2026-10-31' } }, { kind: 'statement', data: {} }];
d = M.digest('books', books, T);
check('6 Books: one overdue invoice, one bill within a week, payroll, a pay change, November to close', JSON.stringify(d) === JSON.stringify(['1 invoice overdue', '1 bill due within a week', '1 payroll to approve', '1 pay change waiting for you', '2026-11 to close']), d);
check('7 Books: November closed means nothing to close', !M.digest('books', books.map(i => i.kind === 'setting' ? { kind: 'setting', data: { key: 'books', lock_date: '2026-11-30' } } : i), T).some(x => /to close/.test(x)));
check('8 message: names the app, the company and the address, under 320 characters', /^Dash Raptor, DashRite Advisory LLC: 1 touch due\. raptor\.dashriteadvisory\.com$/.test(M.message('crm', 'DashRite Advisory LLC', ['1 touch due'])));
// the run
const db = { setting: [{ id: 's1', company: 'c1', product: 'crm', data: { key: 'pipeline', sms_to: '786-972-1252' }, version: 3 }, { id: 's2', company: 'c1', product: 'books', data: { key: 'books', sms_to: '7869721252', lock_date: '2026-11-30' }, version: 2 }, { id: 's3', company: 'c2', product: 'crm', data: { key: 'pipeline' }, version: 1 }] };
const sent = [], patched = [];
const R = async (path, o) => { if (o && o.method === 'PATCH') { patched.push([path, o.body]); return null; } if (path.startsWith('dash_items?kind=eq.setting')) return db.setting; if (path.startsWith('dash_companies')) return [{ name: 'DashRite Advisory LLC' }]; if (path.includes('product=eq.crm')) return crm; if (path.includes('product=eq.books')) return [{ kind: 'statement', data: {} }]; return []; };
let r = await M.run(new Date('2026-12-21T14:00:00Z'), { rest: R, send: async (to, body) => sent.push([to, body]) });
check('9 run: Raptor texts the Chair; Books has nothing waiting and stays quiet; no number, no text', r.texted === 1 && r.quiet === 1 && r.skipped === 1 && sent.length === 1 && sent[0][0] === '+17869721252', [r, sent]);
check('10 run: the day is recorded with the next version', patched.length === 1 && patched[0][0] === 'dash_items?id=eq.s1&version=eq.3' && patched[0][1].version === 4 && patched[0][1].data.sms_last === T);
db.setting[0].data.sms_last = T; sent.length = 0; r = await M.run(new Date('2026-12-21T16:00:00Z'), { rest: R, send: async (to, body) => sent.push([to, body]) });
check('11 run: never a second text the same day', sent.length === 0 && r.texted === 0);
db.setting[0].data.sms_on = false; db.setting[0].data.sms_last = '2026-12-20'; r = await M.run(new Date('2026-12-21T16:00:00Z'), { rest: R, send: async (to, body) => sent.push([to, body]) });
check('12 run: switched off, nothing is sent', sent.length === 0);
// the test text
const RM = role => async path => path.startsWith('dash_members') ? [{ role }] : [{ data: { sms_to: '786-972-1252' } }];
let t = await M.test({ email: 'TEdick@dashriteadvisory.com' }, 'c1', 'books', { rest: RM('owner'), send: async (to, b) => sent.push([to, b]) });
check('13 test text: the owner sends one to the number on Settings', t.code === 200 && sent[sent.length - 1][0] === '+17869721252' && /^Dash Books: a test text/.test(sent[sent.length - 1][1]));
t = await M.test({ email: 'mo@x.test' }, 'c1', 'books', { rest: RM('member'), send: async () => {} });
check('14 test text: a member cannot', t.code === 403);
// Twilio request shape
let req = null; await M.send('+17869721252', 'hi', async (url, o) => { req = [url, o]; return { ok: true }; });
check('15 Twilio: the account URL, basic sign-in and the three fields', req[0] === 'https://api.twilio.com/2010-04-01/Accounts/AC1/Messages.json' && req[1].headers.Authorization === 'Basic ' + Buffer.from('AC1:tok').toString('base64') && req[1].body === 'To=%2B17869721252&From=%2B18885550100&Body=hi');
console.log('----\npassed ' + pass + ', failed ' + fail); process.exit(fail ? 1 : 0);
