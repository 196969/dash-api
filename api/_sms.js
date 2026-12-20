// Item 646 · Text alerts (the Chair's ruling, 20 Dec 2026: "they can be notified by a text message to my phone number"). Once a day,
// with the Dash Ascend run, each Dash Raptor and Dash Books company that has a number on Settings gets one short text: what needs it
// today. Nothing is texted when nothing is waiting, and never more than once a day a product. Sent through Twilio; the account id, the
// token and the sending number are read from Vercel (TWILIO_ACCOUNT_SID, TWILIO_AUTH_TOKEN, TWILIO_FROM) and never returned or logged.
import { env, rest } from './_ss.js';

export const smsReady = () => Boolean(env('TWILIO_ACCOUNT_SID') && env('TWILIO_AUTH_TOKEN') && env('TWILIO_FROM') && env('SUPABASE_URL') && env('SUPABASE_SERVICE_ROLE_KEY'));
export const HOME = { crm: ['Dash Raptor', 'raptor.dashriteadvisory.com'], books: ['Dash Books', 'books.dashriteadvisory.com'] };

// A US number written any common way becomes +1XXXXXXXXXX; anything else is refused.
export function e164(v) { const d = String(v || '').replace(/[^\d+]/g, ''); if (/^\+1\d{10}$/.test(d)) return d; const n = d.replace(/\D/g, ''); if (n.length === 10) return '+1' + n; if (n.length === 11 && n[0] === '1') return '+' + n; return null; }
// The day in New York, as YYYY-MM-DD.
export function nyDay(now) { const p = new Intl.DateTimeFormat('en-CA', { timeZone: 'America/New_York', year: 'numeric', month: '2-digit', day: '2-digit' }).format(now); return p; }
const addDays = (d, n) => { const x = new Date(d + 'T12:00:00Z'); x.setUTCDate(x.getUTCDate() + n); return x.toISOString().slice(0, 10); };
const yes = v => v === true || v === 'true' || v === 'Yes';
const plural = (n, one, many) => n + ' ' + (n === 1 ? one : (many || one + 's'));

// What needs the company today, as plain counts, from its records. A pure function so the answers can be tested.
export function digest(product, items, today, setting) {
  const of = k => items.filter(i => i.kind === k).map(i => i.data || {});
  const parts = [];
  if (product === 'crm') {
    const tasks = of('task').filter(t => !yes(t.done) && t.due && t.due < today).length;
    const touches = of('enrollment').filter(e => (e.status || 'Active') === 'Active' && e.next_due && e.next_due <= today).length;
    const open = of('deal').filter(d => d.stage !== 'Won' && d.stage !== 'Lost');
    const late = open.filter(d => !d.next_date || d.next_date < today).length;
    const closePast = open.filter(d => d.close && d.close < today).length;
    if (touches) parts.push(plural(touches, 'touch', 'touches') + ' due');
    if (tasks) parts.push(plural(tasks, 'overdue task'));
    if (late) parts.push(plural(late, 'deal') + ' with no next step or a late one');
    if (closePast) parts.push(plural(closePast, 'deal') + ' past its close date');
  } else if (product === 'books') {
    const overdue = of('invoice').filter(i => i.status === 'Sent' && i.due && i.due < today).length;
    const bills = of('bill').filter(b => b.status === 'To pay' && b.due && b.due <= addDays(today, 7)).length;
    const pay = of('payrun').filter(r => !yes(r.approved) && r.paydate && r.paydate <= addDays(today, 3)).length;
    const changes = of('paychange').filter(x => x.status === 'For the owner').length;
    const set = setting || of('setting').filter(s => s.key === 'books')[0] || {};
    const lastMonthEnd = addDays(today.slice(0, 7) + '-01', -1);
    const toClose = +today.slice(8, 10) >= 10 && (!set.lock_date || set.lock_date < lastMonthEnd) && items.some(i => i.kind === 'statement' || i.kind === 'journal');
    if (overdue) parts.push(plural(overdue, 'invoice') + ' overdue');
    if (bills) parts.push(plural(bills, 'bill') + ' due within a week');
    if (pay) parts.push(plural(pay, 'payroll') + ' to approve');
    if (changes) parts.push(plural(changes, 'pay change') + ' waiting for you');
    if (toClose) parts.push(lastMonthEnd.slice(0, 7) + ' to close');
  }
  return parts;
}
export function message(product, company, parts) {
  const [name, host] = HOME[product];
  return (name + ', ' + company + ': ' + parts.join('; ') + '. ' + host).slice(0, 320);
}

// One text through Twilio.
export async function send(to, body, fetchImpl = fetch) {
  const sid = String(env('TWILIO_ACCOUNT_SID') || '').trim(), tok = String(env('TWILIO_AUTH_TOKEN') || '').trim();
  const auth = Buffer.from(sid + ':' + tok).toString('base64');
  const r = await fetchImpl('https://api.twilio.com/2010-04-01/Accounts/' + encodeURIComponent(sid) + '/Messages.json', {
    method: 'POST', headers: { Authorization: 'Basic ' + auth, 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ To: to, From: String(env('TWILIO_FROM') || '').replace(/[^+0-9]/g, ''), Body: body }).toString() });
  if (!r.ok) {   // Twilio's own code and words, never the keys
    let j = {}; try { j = await r.json(); } catch (e) {}
    const why = 'twilio ' + r.status + (j.code ? ' ' + j.code : '') + (j.message ? ': ' + String(j.message).slice(0, 160) : '');
    console.error('sms send refused', why); const err = new Error(why); err.twilio = why; throw err;
  }
  return true;
}

// The daily run. Safe to call any number of times: each product's setting records the day it last texted.
export async function run(now, deps = {}) {
  const R = deps.rest || rest, S = deps.send || send, today = nyDay(now);
  const out = { texted: 0, quiet: 0, skipped: 0 };
  const settings = await R('dash_items?kind=eq.setting&product=in.(crm,books)&select=id,company,product,data,version');
  for (const s of settings || []) {
    const d = s.data || {}, to = e164(d.sms_to);
    if (!to || d.sms_on === false || d.sms_last === today) { out.skipped++; continue; }
    const items = await R('dash_items?company=eq.' + s.company + '&product=eq.' + s.product + '&select=kind,data');
    const parts = digest(s.product, items || [], today, s.product === 'books' ? d : null);
    if (!parts.length) { out.quiet++; continue; }
    const co = await R('dash_companies?id=eq.' + s.company + '&select=name');
    await S(to, message(s.product, (co && co[0] && co[0].name) || 'your company', parts));
    await R('dash_items?id=eq.' + s.id + '&version=eq.' + s.version, { method: 'PATCH', body: { data: Object.assign({}, d, { sms_last: today }), version: s.version + 1 }, headers: { Prefer: 'return=minimal' } });
    out.texted++;
  }
  return out;
}

// A test text, for an owner or admin of the company, to the number on its setting.
export async function test(user, company, product, deps = {}) {
  const R = deps.rest || rest, S = deps.send || send;
  if (!HOME[product]) return { code: 400, error: 'bad_product' };
  const m = await R('dash_members?company=eq.' + company + '&email=eq.' + encodeURIComponent(String(user.email || '').toLowerCase()) + '&active=eq.true&select=role');
  if (!m || !m[0] || ['owner', 'admin'].indexOf(m[0].role) === -1) return { code: 403, error: 'owner_or_admin_only' };
  const s = await R('dash_items?company=eq.' + company + '&product=eq.' + product + '&kind=eq.setting&select=data');
  const to = e164(((s || []).map(x => x.data || {}).filter(x => x.sms_to)[0] || {}).sms_to);
  if (!to) return { code: 400, error: 'no_number' };
  await S(to, HOME[product][0] + ': a test text. Text alerts are on for this number. ' + HOME[product][1]);
  return { code: 200, sent: true };
}
