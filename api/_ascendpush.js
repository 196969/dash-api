// Item 581 · Dash Ascend phone notifications (Web Push), served by /api/notify (the Hobby plan allows twelve functions).
// The signing key pair (VAPID) is made by this server on first use and kept in ascend_push_keys, which no browser can read:
// nobody pastes or sees the private half. Devices are kept in ascend_push_subs, written only here after checking the signed-in
// person. A notification carries a title, one line and the address to open; never a check-in, review or survey answer.
import * as webpush from 'web-push';
import { env, rest } from './_ss.js';

export const APP = () => env('ASCEND_APP_URL', 'https://ascend.dashriteadvisory.com/');
const SUBJECT = () => env('ASCEND_PUSH_SUBJECT', 'mailto:TEdick@dashriteadvisory.com');
const B64 = /^[A-Za-z0-9_-]+={0,2}$/;
let cached = null;

export async function keys() {
  if (cached) return cached;
  let rows = await rest('ascend_push_keys?id=eq.1&select=public_key,private_key');
  if (!rows || !rows.length) {
    const k = webpush.generateVAPIDKeys();
    // Two first calls at once: only one insert wins; both then read the same row.
    await rest('ascend_push_keys?on_conflict=id', { method: 'POST', headers: { Prefer: 'resolution=ignore-duplicates,return=minimal' }, body: [{ id: 1, public_key: k.publicKey, private_key: k.privateKey }] });
    rows = await rest('ascend_push_keys?id=eq.1&select=public_key,private_key');
  }
  cached = { publicKey: rows[0].public_key, privateKey: rows[0].private_key };
  return cached;
}
export async function publicKey() { return (await keys()).publicKey; }

async function personOf(user, companyId) {
  const r = await rest('ascend_people?company_id=eq.' + companyId + '&user_id=eq.' + user.id + '&active=eq.true&select=id,name');
  return r && r[0];
}

// The shape a browser's PushSubscription.toJSON() gives: { endpoint, keys: { p256dh, auth } }.
export function validSub(s) {
  if (!s || typeof s !== 'object') return false;
  const e = String(s.endpoint || ''), k = s.keys || {};
  return /^https:\/\/[^\s]{10,1000}$/.test(e) && B64.test(String(k.p256dh || '')) && String(k.p256dh).length <= 200 && B64.test(String(k.auth || '')) && String(k.auth).length <= 60;
}

export async function subscribe(user, companyId, sub, label) {
  if (!validSub(sub)) return { code: 400, error: 'bad_subscription' };
  const p = await personOf(user, companyId); if (!p) return { code: 403, error: 'not_in_company' };
  await rest('ascend_push_subs?on_conflict=endpoint', { method: 'POST', headers: { Prefer: 'resolution=merge-duplicates,return=minimal' },
    body: [{ endpoint: sub.endpoint, company_id: companyId, person_id: p.id, p256dh: sub.keys.p256dh, auth: sub.keys.auth, label: label ? String(label).slice(0, 80) : null }] });
  return { code: 200, on: true, devices: await count(p.id) };
}

// Removes a device only if it belongs to the signed-in person.
export async function unsubscribe(user, endpoint) {
  const rows = await rest('ascend_push_subs?endpoint=eq.' + encodeURIComponent(String(endpoint || '')) + '&select=endpoint,person_id');
  if (!rows || !rows.length) return { code: 200, on: false };
  const mine = await rest('ascend_people?id=eq.' + rows[0].person_id + '&user_id=eq.' + user.id + '&select=id');
  if (!mine || !mine.length) return { code: 403, error: 'not_yours' };
  await rest('ascend_push_subs?endpoint=eq.' + encodeURIComponent(endpoint), { method: 'DELETE' });
  return { code: 200, on: false };
}

async function count(personId) { const r = await rest('ascend_push_subs?person_id=eq.' + personId + '&select=endpoint'); return (r || []).length; }

// Sends to every device a person turned on. A device the push service says is gone (404 or 410) is removed.
export async function pushTo(personId, msg) {
  const subs = await rest('ascend_push_subs?person_id=eq.' + personId + '&select=endpoint,p256dh,auth');
  if (!subs || !subs.length) return 0;
  const k = await keys(); let sent = 0;
  const body = JSON.stringify({ title: String(msg.title || 'Dash Ascend').slice(0, 80), body: String(msg.body || '').slice(0, 200), url: msg.url || APP(), tag: msg.tag || 'ascend' });
  for (const s of subs) {
    try {
      await webpush.sendNotification({ endpoint: s.endpoint, keys: { p256dh: s.p256dh, auth: s.auth } }, body, { vapidDetails: { subject: SUBJECT(), publicKey: k.publicKey, privateKey: k.privateKey }, TTL: 86400, urgency: 'normal' });
      sent++;
      await rest('ascend_push_subs?endpoint=eq.' + encodeURIComponent(s.endpoint), { method: 'PATCH', body: { last_ok: new Date().toISOString() } }).catch(() => {});
    } catch (e) {
      if (e && (e.statusCode === 404 || e.statusCode === 410)) await rest('ascend_push_subs?endpoint=eq.' + encodeURIComponent(s.endpoint), { method: 'DELETE' }).catch(() => {});
    }
  }
  return sent;
}

export async function status(user, companyId) {
  const p = await personOf(user, companyId); if (!p) return { code: 403, error: 'not_in_company' };
  return { code: 200, devices: await count(p.id) };
}

export async function test(user, companyId) {
  const p = await personOf(user, companyId); if (!p) return { code: 403, error: 'not_in_company' };
  const sent = await pushTo(p.id, { title: 'Dash Ascend', body: 'Notifications are on. This is how your check-in, survey and review reminders will arrive.', url: APP(), tag: 'ascend-test' });
  return { code: 200, sent };
}
