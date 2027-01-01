// Item 578 · Dash Ascend email: the branded invite and the reminder run, sent through Resend from DashRite's own sending domain.
// Served by /api/notify (the Hobby plan allows twelve functions). Nothing here holds a secret in code: RESEND_API_KEY and the
// Supabase service key are read from Vercel. Every send is first claimed in ascend_mail_log (one row a person, kind and period),
// so however often the run is called, a person gets each reminder at most once.
import { env, rest } from './_ss.js';
import { pushTo } from './_ascendpush.js';

export const APP = () => env('ASCEND_APP_URL', 'https://ascend.dashriteadvisory.com/');
export const FROM = () => env('ASCEND_MAIL_FROM', 'Dash Ascend <ascend@mail.dashriteadvisory.com>');
export const REPLY = () => env('ASCEND_MAIL_REPLY', 'TEdick@dashriteadvisory.com');
export const mailReady = () => Boolean(env('RESEND_API_KEY') && env('SUPABASE_URL') && env('SUPABASE_SERVICE_ROLE_KEY'));

export function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c])); }

// One layout for every Dash Ascend email: DashRite navy band, one message, one button, a plain-text twin.
export function layout(title, lines, button, footer) {
  const body = lines.map(l => '<p style="margin:0 0 14px;font:15px/1.55 Arial,Helvetica,sans-serif;color:#1b2536">' + esc(l) + '</p>').join('');
  const html = '<!DOCTYPE html><html><body style="margin:0;background:#eef2f7;padding:24px 0">'
    + '<table role="presentation" width="100%" cellpadding="0" cellspacing="0"><tr><td align="center">'
    + '<table role="presentation" width="560" cellpadding="0" cellspacing="0" style="max-width:560px;width:100%;background:#ffffff;border-radius:10px;overflow:hidden">'
    + '<tr><td style="background:#0D1526;padding:20px 28px;border-bottom:4px solid #C6001A"><div style="font:600 20px Arial,Helvetica,sans-serif;color:#ffffff">Dash Ascend</div>'
    + '<div style="font:12px Arial,Helvetica,sans-serif;color:#A3B0C6;margin-top:2px">DashRite Advisory LLC · Built RITE!</div></td></tr>'
    + '<tr><td style="padding:26px 28px 8px"><h1 style="margin:0 0 14px;font:600 20px Arial,Helvetica,sans-serif;color:#0D1526">' + esc(title) + '</h1>' + body
    + (button ? '<p style="margin:20px 0 8px"><a href="' + esc(button.url) + '" style="display:inline-block;background:#18599A;color:#ffffff;text-decoration:none;font:600 15px Arial,Helvetica,sans-serif;padding:12px 22px;border-radius:8px">' + esc(button.label) + '</a></p>' : '')
    + '</td></tr><tr><td style="padding:14px 28px 24px;font:12px/1.5 Arial,Helvetica,sans-serif;color:#6b778c">' + esc(footer || 'Performance management installed by DashRite Advisory. Questions: TEdick@dashriteadvisory.com.') + '</td></tr>'
    + '</table></td></tr></table></body></html>';
  const text = title + '\n\n' + lines.join('\n\n') + (button ? '\n\n' + button.label + ': ' + button.url : '') + '\n\n' + (footer || 'Performance management installed by DashRite Advisory. Questions: TEdick@dashriteadvisory.com.');
  return { html, text };
}

export function isoWeek(d) { const t = new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate())); const day = t.getUTCDay() || 7; t.setUTCDate(t.getUTCDate() + 4 - day); const y = t.getUTCFullYear(); const w = Math.ceil(((t - Date.UTC(y, 0, 1)) / 86400000 + 1) / 7); return y + '-W' + String(w).padStart(2, '0'); }
const ymd = d => d.toISOString().slice(0, 10);

// The reminder plan for one day, as a pure function so its answers can be tested without sending anything.
//   Fridays: a check-in reminder to each signed-in person with no check-in this week.
//   The first Monday of a month: a survey reminder to each signed-in person who has not answered this month's round.
//   Seven days and one day before the admin's review cycle is due: a reminder to each person with no self review for it.
// Only companies whose admin switched emails on; only active people who have signed in once and kept their reminders on.
export function plan(now, data) {
  const out = []; const wk = isoWeek(now); const round = ymd(now).slice(0, 7); const day = now.getUTCDay();
  const sent = new Set((data.log || []).map(l => [l.company_id, l.person_id, l.kind, l.period].join('|')));
  const checkins = new Set((data.checkins || []).map(c => c.company_id + '|' + c.person_id));
  const taken = new Set((data.taken || []).map(t => t.company_id + '|' + t.person_id));
  const selfs = new Set((data.selfs || []).map(r => r.company_id + '|' + r.person_id + '|' + r.cycle));
  (data.companies || []).filter(c => c.active && c.settings && c.settings.emails === true).forEach(c => {
    const people = (data.people || []).filter(p => p.company_id === c.id && p.active && p.user_id && p.email_reminders !== false);
    const add = (p, kind, period, subject, title, lines) => { if (!sent.has([c.id, p.id, kind, period].join('|'))) out.push({ company: c, person: p, kind, period, subject, title, lines }); };
    if (day === 5) people.forEach(p => { if (!checkins.has(c.id + '|' + p.id)) add(p, 'checkin', wk, 'Your Dash Ascend check-in for this week', 'Five minutes for this week’s check-in', ['Your wins, your priorities for next week, anything in the way, and one piece of feedback. Your manager reads it before your one-on-one.']); });
    if (day === 1 && now.getUTCDate() <= 7) people.forEach(p => { if (!taken.has(c.id + '|' + p.id)) add(p, 'survey', round, 'This month’s team survey is open', 'This month’s team survey is open', ['Four questions, anonymous. Your answer is stored without your name, and results show only once five people have answered.']); });
    const cy = c.settings.cycle;
    if (cy && cy.name && cy.due) {
      const days = Math.round((Date.parse(cy.due + 'T00:00:00Z') - Date.parse(ymd(now) + 'T00:00:00Z')) / 86400000);
      if (days === 7 || days === 1) people.forEach(p => { if (!selfs.has(c.id + '|' + p.id + '|' + cy.name)) add(p, 'review', cy.name + '/' + days, 'Your self review for ' + cy.name + ' is due ' + (days === 1 ? 'tomorrow' : 'in a week'), 'Your self review for ' + cy.name, ['It is due on ' + cy.due + '. Rate yourself on Respect, Integrity, Teamwork and Excellence, with the evidence behind each rating.']); });
    }
  });
  return out;
}

export async function send(to, subject, mail) {
  const r = await fetch((env('RESEND_BASE', 'https://api.resend.com')) + '/emails', {
    method: 'POST', headers: { Authorization: 'Bearer ' + env('RESEND_API_KEY'), 'Content-Type': 'application/json' },
    body: JSON.stringify({ from: FROM(), to: [to], reply_to: REPLY(), subject, html: mail.html, text: mail.text }),
  });
  if (!r.ok) throw new Error('resend ' + r.status);
  const j = await r.json().catch(() => ({})); return j.id || 'sent';
}

// Claim the send first; only the caller that inserted the row sends. A failed send gives the claim back so a later run retries.
async function claim(company_id, person_id, kind, period) {
  const rows = await rest('ascend_mail_log?on_conflict=company_id,person_id,kind,period', { method: 'POST', headers: { Prefer: 'resolution=ignore-duplicates,return=representation' }, body: [{ company_id, person_id, kind, period }] });
  return Array.isArray(rows) && rows.length === 1;
}
async function unclaim(company_id, person_id, kind, period) {
  await rest('ascend_mail_log?company_id=eq.' + company_id + '&person_id=eq.' + person_id + '&kind=eq.' + kind + '&period=eq.' + encodeURIComponent(period), { method: 'DELETE' }).catch(() => {});
}
// Item 581 · each claimed reminder goes by email and to every phone the person turned notifications on for. If neither
// reaches them, the claim is given back so a later run retries.
async function deliver(item) {
  if (!(await claim(item.company.id, item.person.id, item.kind, item.period))) return 'already';
  let mailed = false, pushed = 0;
  if (env('RESEND_API_KEY')) { try { await send(item.person.email, item.subject, layout(item.title, ['Hi ' + String(item.person.name || '').split(' ')[0] + ','].concat(item.lines), { label: 'Open Dash Ascend', url: APP() }, 'You get this because ' + item.company.name + ' uses Dash Ascend. Turn reminders off in Dash Ascend under My profile.')); mailed = true; } catch (e) {} }
  try { pushed = await pushTo(item.person.id, { title: item.title, body: item.lines[0], url: APP(), tag: 'ascend-' + item.kind }); } catch (e) {}
  if (!mailed && !pushed) { await unclaim(item.company.id, item.person.id, item.kind, item.period); return 'failed'; }
  return 'sent';
}

// Item 579 · the Friday team-channel post: counts only, never a person's words or who missed. Once a company a week.
export function digest(now, company, people, checkins, ones) {
  const act = people.filter(p => p.company_id === company.id && p.active);
  const ids = new Set(act.map(p => p.id)); const wk = isoWeek(now);
  const ci = new Set(checkins.filter(c => c.company_id === company.id && ids.has(c.person_id)).map(c => c.person_id)).size;
  const held = new Set(ones.filter(o => o.company_id === company.id && ids.has(o.person_id)).map(o => o.person_id)).size;
  return 'Dash Ascend \u00b7 ' + company.name + ' \u00b7 week ' + wk.split('-W')[1] + ': ' + ci + ' of ' + act.length + ' check-ins are in, and ' + held + ' one-on-one' + (held === 1 ? '' : 's') + ' held. Check-ins close at the end of today. ' + APP();
}
function channelBody(kind, text) { return kind === 'teams' ? { type: 'message', attachments: [{ contentType: 'application/vnd.microsoft.card.adaptive', contentUrl: null, content: { $schema: 'http://adaptivecards.io/schemas/adaptive-card.json', type: 'AdaptiveCard', version: '1.4', body: [{ type: 'TextBlock', text, wrap: true }] } }] } : { text }; }
async function channelRun(now, companies, people, checkins) {
  if (now.getUTCDay() !== 5) return 0;
  const wk = isoWeek(now); let posted = 0;
  const chans = await rest('ascend_channels?select=company_id,kind,url');
  if (!chans || !chans.length) return 0;
  const ones = await rest('ascend_items?kind=eq.update&data->>type=eq.one-on-one&data->>week=eq.' + wk + '&select=company_id,person_id');
  for (const ch of chans) {
    const co = companies.find(c => c.id === ch.company_id); if (!co) continue;
    const got = await rest('ascend_channel_log?on_conflict=company_id,kind,period', { method: 'POST', headers: { Prefer: 'resolution=ignore-duplicates,return=representation' }, body: [{ company_id: co.id, kind: ch.kind, period: wk }] });
    if (!Array.isArray(got) || got.length !== 1) continue;
    try { const r = await fetch(ch.url, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(channelBody(ch.kind, digest(now, co, people, checkins, ones))) }); if (!r.ok) throw new Error('refused'); posted++; }
    catch (e) { await rest('ascend_channel_log?company_id=eq.' + co.id + '&kind=eq.' + ch.kind + '&period=eq.' + wk, { method: 'DELETE' }).catch(() => {}); }
  }
  return posted;
}

export async function run(now) {
  const wk = isoWeek(now); const round = ymd(now).slice(0, 7); const since = new Date(now.getTime() - 40 * 86400000).toISOString();
  const [companies, people, checkins, taken, selfs, log] = await Promise.all([
    rest('ascend_companies?active=eq.true&select=id,name,active,settings'),
    rest('ascend_people?active=eq.true&select=id,company_id,email,name,active,user_id,email_reminders'),
    rest('ascend_items?kind=eq.checkin&data->>week=eq.' + wk + '&select=company_id,person_id'),
    rest('ascend_survey_taken?round=eq.' + round + '&select=company_id,person_id'),
    rest('ascend_items?kind=eq.review&data->>type=eq.self&select=company_id,person_id,cycle:data->>cycle'),
    rest('ascend_mail_log?sent_at=gte.' + encodeURIComponent(since) + '&select=company_id,person_id,kind,period'),
  ]);
  const items = plan(now, { companies, people, checkins, taken, selfs, log });
  const tally = { planned: items.length, sent: 0, already: 0, failed: 0 };
  for (const it of items) tally[await deliver(it)]++;
  if (!env('RESEND_API_KEY')) tally.mail = 'not_configured';
  tally.channels = await channelRun(now, companies, people, checkins).catch(() => 0);
  return tally;
}

// The admin's invite: the caller must be an active admin of that company; the person must be active in it. Once a person a day.
export async function invite(user, companyId, personId) {
  const me = await rest('ascend_people?company_id=eq.' + companyId + '&user_id=eq.' + user.id + '&active=eq.true&access=in.(owner,admin)&select=id');
  if (!me || !me.length) return { code: 403, error: 'Only the company admin sends invites' };
  const [co] = await rest('ascend_companies?id=eq.' + companyId + '&select=id,name,active');
  const [p] = await rest('ascend_people?id=eq.' + personId + '&company_id=eq.' + companyId + '&active=eq.true&select=id,email,name');
  if (!co || !co.active || !p) return { code: 404, error: 'That person is not active in this company' };
  const period = ymd(new Date());
  if (!(await claim(co.id, p.id, 'invite', period))) return { code: 200, sent: false, why: 'Already invited today' };
  try {
    await send(p.email, 'You are invited to Dash Ascend at ' + co.name, layout('Welcome to Dash Ascend', ['Hi ' + String(p.name || '').split(' ')[0] + ',', co.name + ' uses Dash Ascend for weekly check-ins, goals, recognition and reviews. Sign in with this email address: ' + p.email + '.', 'There is no password. Each time, Dash Ascend emails you a one-time sign-in link.'], { label: 'Open Dash Ascend', url: APP() }));
    return { code: 200, sent: true };
  } catch (e) { await unclaim(co.id, p.id, 'invite', period); return { code: 502, error: 'The email service did not accept the invite' }; }
}
