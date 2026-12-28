// Item 617 (15 Dec 2026, the Chair's ruling): Dash Books is the books of record and QuickBooks Online is its mirror.
// One way only: Books -> QuickBooks. The mirror runs when a signed-in owner, admin or manager presses "Mirror to QuickBooks"
// in Dash Books; it reads the firm's queue (books kind qbomirror) and the firm's sealed QuickBooks connection with that
// person's own sign-in, so row-level security decides what it may see. Nothing here emails a customer, pays a bill or
// moves money: invoices are created without sending, and a payment is recorded only where Books already holds it.
import { env, seal, unseal, tokenRequest, API_BASE } from './_lib.js';

// Item 661 (the Chair, 28 Dec 2026): receipts and journal entries are carried too, and an account is matched exactly or refused, never guessed.
const KINDS = ['supplier', 'invoice', 'payment', 'bill', 'receipt', 'journal'];   // suppliers first, payments after their invoices
export const MAX_PER_RUN = 25;

export function money(v) {
  const n = parseFloat(String(v == null ? '' : v).replace(/[^0-9.\-]/g, ''));
  return Number.isFinite(n) ? Math.round(n * 100) / 100 : null;
}
const day = v => (/^\d{4}-\d{2}-\d{2}$/.test(String(v || '')) ? String(v) : undefined);
const q = s => String(s).replace(/\\/g, '\\\\').replace(/'/g, "\\'");

// PostgREST with the signed-in person's own token: their row-level security applies.
export function userRest(token, fetchImpl) {
  const base = env('SUPABASE_URL', '').replace(/\/$/, '');
  return async (path, opts = {}) => {
    const r = await fetchImpl(base + '/rest/v1/' + path, {
      method: opts.method || 'GET',
      headers: { apikey: env('SUPABASE_ANON_KEY'), Authorization: 'Bearer ' + token, 'Content-Type': 'application/json' },
      body: opts.body ? JSON.stringify(opts.body) : undefined,
    });
    const text = await r.text();
    if (!r.ok) throw new Error('Dash ' + r.status + ' ' + text.slice(0, 200));
    return text ? JSON.parse(text) : null;
  };
}

// QuickBooks calls, with Intuit's own refusal reason kept
export function qboClient(realm, access, fetchImpl, tids) {
  const call = async (method, path, body) => {
    const r = await fetchImpl(`${API_BASE}/v3/company/${realm}/${path}${path.includes('?') ? '&' : '?'}minorversion=75`, {
      method, headers: { Authorization: 'Bearer ' + access, Accept: 'application/json', 'Content-Type': 'application/json' },
      body: body ? JSON.stringify(body) : undefined,
    });
    const tid = (r.headers && r.headers.get && r.headers.get('intuit_tid')) || '';
    tids.push({ call: method + ' ' + path.split('?')[0], status: r.status, intuit_tid: tid });
    const j = await r.json().catch(() => null);
    if (!r.ok) {
      const f = (j && j.Fault && Array.isArray(j.Fault.Error) && j.Fault.Error[0]) || {};
      const g = (j && j.fault && Array.isArray(j.fault.error) && j.fault.error[0]) || {};   // Intuit's gateway answers in lower case
      const why = [f.Message || g.message, f.Detail || g.detail, f.code || g.code].filter(Boolean).join(' | ').slice(0, 300);
      throw new Error('QuickBooks refused (' + r.status + '): ' + (why || 'no reason given') + (r.status === 401 || r.status === 403 ? '. Connect QuickBooks again on the QuickBooks mirror screen, choosing DashRite Advisory LLC' : ''));
    }
    return j;
  };
  const query = async sql => { const j = await call('GET', 'query?query=' + encodeURIComponent(sql)); const qr = (j && j.QueryResponse) || {}; const k = Object.keys(qr).find(x => Array.isArray(qr[x])); return k ? qr[k] : []; };
  return { call, query };
}

async function findOrMakeCustomer(qb, name) {
  const hit = await qb.query(`select * from Customer where DisplayName = '${q(name)}'`);
  if (hit[0]) return hit[0];
  return (await qb.call('POST', 'customer', { DisplayName: name })).Customer;
}
async function findOrMakeVendor(qb, name) {
  const hit = await qb.query(`select * from Vendor where DisplayName = '${q(name)}'`);
  if (hit[0]) return hit[0];
  return (await qb.call('POST', 'vendor', { DisplayName: name })).Vendor;
}
const low = v => String(v == null ? '' : v).trim().toLowerCase();
// The Dash Books account in QuickBooks: by number first, then by exact name. No match is a refusal that names the account.
export async function accountOf(qb, acct, cache, what) {
  if (!acct || !(acct.code || acct.name)) throw new Error('No ' + what + ' is chosen in Dash Books; choose one there and it goes through');
  if (!cache.accounts) cache.accounts = await qb.query('select * from Account maxresults 1000');
  const code = String(acct.code || '').trim();
  const hit = (code && cache.accounts.find(x => String(x.AcctNum || '').trim() === code)) || cache.accounts.find(x => acct.name && low(x.Name) === low(acct.name));
  if (!hit) throw new Error('QuickBooks has no account ' + [code, acct.name].filter(Boolean).join(' ') + '; add it there with the same number, then mirror again');
  return hit;
}
async function serviceItem(qb, cache) {
  if (cache.item) return cache.item;
  const named = await qb.query(`select * from Item where Name = 'Services'`);
  const any = named[0] || (await qb.query(`select * from Item where Type = 'Service' maxresults 1`))[0];
  if (!any) throw new Error('QuickBooks has no Service item to put on an invoice line; add one named "Services"');
  return (cache.item = any);
}
// An invoice with an income account set in Dash Books posts to that same account: QuickBooks reaches an income account through an item.
async function incomeItem(qb, acct, cache) {
  const a = await accountOf(qb, acct, cache, 'income account'); cache.items = cache.items || {};
  if (cache.items[a.Id]) return cache.items[a.Id];
  const all = await qb.query('select * from Item maxresults 1000');
  let it = all.find(x => x.Type === 'Service' && x.IncomeAccountRef && String(x.IncomeAccountRef.value) === String(a.Id));
  if (!it) {
    const nm = String(a.Name).replace(/[:\t\n]/g, ' ').slice(0, 90);
    it = (await qb.call('POST', 'item', { Name: all.some(x => low(x.Name) === low(nm)) ? nm + ' (Dash)' : nm, Type: 'Service', IncomeAccountRef: { value: a.Id } })).Item;
  }
  return (cache.items[a.Id] = it);
}
// One balanced journal entry, found by its number first so a second run never makes a second one
async function putEntry(qb, rec, no, date, lines, note) {
  const amt = lines.reduce((t, l) => t + (l.debit ? Math.round(l.amount * 100) : -Math.round(l.amount * 100)), 0);
  if (amt) throw new Error('Entry ' + no + ' does not balance yet: out by $' + Math.abs(amt / 100).toFixed(2));
  const body = { DocNumber: no, TxnDate: day(date), PrivateNote: note,
    Line: lines.map(l => ({ Amount: l.amount, DetailType: 'JournalEntryLineDetail', Description: String(l.memo || '').slice(0, 4000) || undefined,
      JournalEntryLineDetail: { PostingType: l.debit ? 'Debit' : 'Credit', AccountRef: { value: l.account.Id } } })) };
  const old = rec.qbo_id ? (await qb.call('GET', 'journalentry/' + rec.qbo_id)).JournalEntry : (await qb.query(`select * from JournalEntry where DocNumber = '${q(no)}'`))[0];
  const same = old && /Mirrored from Dash Books/.test(String(old.PrivateNote || ''));
  if (old && !rec.qbo_id && !same) throw new Error('QuickBooks already has a journal entry numbered ' + no + ' that did not come from Dash Books; renumber one of them');
  const je = (await qb.call('POST', 'journalentry', old ? Object.assign({ Id: old.Id, SyncToken: old.SyncToken }, body) : body)).JournalEntry;
  return { qbo_id: je.Id, sync_token: je.SyncToken, note: '' };
}

// One queue record -> QuickBooks. Returns { qbo_id, sync_token, note }.
export async function mirrorOne(qb, rec, ctx, cache) {
  const d = rec.copy || {};
  if (rec.baseline) throw new Error('Entered in QuickBooks by hand before the link of 28 December 2026: make this change there by hand too');
  if (rec.kind === 'supplier') {
    const name = String(d.name || '').trim(); if (!name) throw new Error('The supplier has no name');
    if (rec.qbo_id) { const v = (await qb.call('POST', 'vendor', { Id: rec.qbo_id, SyncToken: rec.sync_token || '0', sparse: true, DisplayName: name })).Vendor; return { qbo_id: v.Id, sync_token: v.SyncToken }; }
    const v = await findOrMakeVendor(qb, name); return { qbo_id: v.Id, sync_token: v.SyncToken };
  }
  if (rec.kind === 'invoice') {
    const name = String(d.customer || '').trim(); const amt = money(d.amount);
    if (!name) throw new Error('The invoice has no customer'); if (amt == null) throw new Error('The invoice has no amount');
    const item = d.income ? await incomeItem(qb, ctx.income, cache) : await serviceItem(qb, cache); const cust = await findOrMakeCustomer(qb, name);
    const body = {
      CustomerRef: { value: cust.Id }, DocNumber: String(d.no || '').slice(0, 21) || undefined, TxnDate: day(d.date), DueDate: day(d.due),
      Line: [{ Amount: amt, DetailType: 'SalesItemLineDetail', Description: String(d.description || d.memo || ('Dash Books invoice ' + (d.no || ''))).slice(0, 4000),
               SalesItemLineDetail: { ItemRef: { value: item.Id }, Qty: 1, UnitPrice: amt } }],
      PrivateNote: 'Mirrored from Dash Books (books of record).', EmailStatus: 'NotSet',
    };
    let inv;
    if (rec.qbo_id) inv = (await qb.call('POST', 'invoice', Object.assign({ Id: rec.qbo_id, SyncToken: rec.sync_token || '0', sparse: true }, body))).Invoice;
    else {
      const same = d.no ? await qb.query(`select * from Invoice where DocNumber = '${q(String(d.no).slice(0, 21))}'`) : [];
      inv = same[0] || (await qb.call('POST', 'invoice', body)).Invoice;
    }
    let note = d.income ? '' : 'no income account is set in Dash Books: posted to the Services item';
    // Marked Paid in Books with no payment record: the mirror records the remaining balance as received, once.
    if (d.status === 'Paid' && !ctx.hasPayment && Number(inv.Balance) > 0) {
      await qb.call('POST', 'payment', { CustomerRef: { value: cust.Id }, TotalAmt: Number(inv.Balance), TxnDate: day(d.paid) || day(d.date),
        Line: [{ Amount: Number(inv.Balance), LinkedTxn: [{ TxnId: inv.Id, TxnType: 'Invoice' }] }], PrivateNote: 'Dash Books: invoice marked Paid' });
      inv = (await qb.call('GET', 'invoice/' + inv.Id)).Invoice; note = (note ? note + '; ' : '') + 'balance recorded as paid';
    }
    if (d.status === 'Void') note = (note ? note + '; ' : '') + 'void in Books: void it in QuickBooks by hand (the mirror never voids)';
    return { qbo_id: inv.Id, sync_token: inv.SyncToken, note };
  }
  if (rec.kind === 'payment') {
    if (rec.qbo_id) return { qbo_id: rec.qbo_id, sync_token: rec.sync_token, note: 'already mirrored; a changed payment is corrected in QuickBooks by hand' };
    const inv = ctx.invoice; const amt = money(d.amount);
    if (!inv || !inv.no) throw new Error('The payment names no invoice'); if (amt == null) throw new Error('The payment has no amount');
    const found = (await qb.query(`select * from Invoice where DocNumber = '${q(String(inv.no).slice(0, 21))}'`))[0];
    if (!found) throw new Error('Invoice ' + inv.no + ' is not in QuickBooks yet; mirror the invoice first');
    if (Number(found.Balance) <= 0) return { qbo_id: found.Id, sync_token: found.SyncToken, note: 'invoice already paid in QuickBooks; nothing added' };
    const pay = Math.min(amt, Number(found.Balance));
    const p = (await qb.call('POST', 'payment', { CustomerRef: found.CustomerRef, TotalAmt: pay, TxnDate: day(d.date),
      Line: [{ Amount: pay, LinkedTxn: [{ TxnId: found.Id, TxnType: 'Invoice' }] }], PrivateNote: 'Mirrored from Dash Books' + (d.method ? ' (' + d.method + ')' : '') })).Payment;
    return { qbo_id: p.Id, sync_token: p.SyncToken, note: pay < amt ? 'capped at the open balance' : '' };
  }
  if (rec.kind === 'bill') {
    const sup = String((ctx.supplier && ctx.supplier.name) || d.vendor || '').trim(); const amt = money(d.amount);
    if (!sup) throw new Error('The bill names no supplier'); if (amt == null) throw new Error('The bill has no amount');
    const acct = await accountOf(qb, ctx.account, cache, 'expense account'); const v = await findOrMakeVendor(qb, sup);
    const body = { VendorRef: { value: v.Id }, DocNumber: String(d.ref || '').slice(0, 21) || undefined, TxnDate: day(d.date), DueDate: day(d.due),
      Line: [{ Amount: amt, DetailType: 'AccountBasedExpenseLineDetail', Description: (d.market ? 'Market: ' + d.market + '. ' : '') + 'Dash Books bill ' + (d.ref || ''),
               AccountBasedExpenseLineDetail: { AccountRef: { value: acct.Id } } }],
      PrivateNote: 'Mirrored from Dash Books' + (d.market ? ' · market ' + d.market : '') };
    const b = rec.qbo_id ? (await qb.call('POST', 'bill', Object.assign({ Id: rec.qbo_id, SyncToken: rec.sync_token || '0', sparse: true }, body))).Bill
                         : (await qb.call('POST', 'bill', body)).Bill;
    return { qbo_id: b.Id, sync_token: b.SyncToken, note: d.status === 'Paid' ? 'paid in Books: record the bill payment in QuickBooks (the mirror never pays)' : '' };
  }
  if (rec.kind === 'receipt') {
    const amt = money(d.amount); if (!amt) throw new Error('The receipt has no amount');
    if (!d.paidfrom) throw new Error('Choose what paid for it (Paid from) on the receipt, and it goes through');
    const cat = await accountOf(qb, ctx.category, cache, 'category'), from = await accountOf(qb, ctx.paidfrom, cache, 'Paid from account');
    const memo = String(d.vendor || 'Receipt') + (amt < 0 ? ' (refund)' : '');
    return putEntry(qb, rec, 'R-' + String(rec.item || '').replace(/-/g, '').slice(-18), d.date,
      [{ account: cat, amount: Math.abs(amt), debit: amt > 0, memo }, { account: from, amount: Math.abs(amt), debit: amt < 0, memo }], 'Mirrored from Dash Books: receipt, ' + memo);
  }
  if (rec.kind === 'journal') {
    const no = String(d.entry || '').trim(); if (!no) throw new Error('The journal line has no entry number');
    cache.entries = cache.entries || {}; if (cache.entries[no]) return cache.entries[no];
    const own = ctx.entry || []; const lines = [];
    for (const l of own) { const db = money(l.debit) || 0, cr = money(l.credit) || 0; if (!db && !cr) continue; lines.push({ account: await accountOf(qb, l.__account, cache, 'account on a line of entry ' + no), amount: db || cr, debit: !!db, memo: l.memo }); }
    if (lines.length < 2) throw new Error('Entry ' + no + ' has one line only so far');
    return (cache.entries[no] = await putEntry(qb, rec, no.slice(0, 21), (own[0] || d).date, lines, 'Mirrored from Dash Books: journal entry ' + no));
  }
  throw new Error('Not a kind the mirror carries: ' + rec.kind);
}

// Opens the firm's own sealed QuickBooks connection with that person's sign-in. Returns { qb, db } or { stop } with the reason.
async function openFirm({ company, userToken, fetchImpl, tids }) {
  const db = userRest(userToken, fetchImpl);
  if (!/^[0-9a-f-]{36}$/.test(String(company || ''))) throw new Error('Name the firm');
  // Item 636 (the Chair, 19 Dec 2026): a company marked No QuickBooks (Dash Publishing LLC) is never mirrored. Asked before anything is read.
  let allowed = true; try { allowed = await db('rpc/dash_qbo_allowed', { method: 'POST', body: { c: company } }); } catch (e) { if (!/dash_qbo_allowed|PGRST202|404/.test(String(e.message))) throw e; }
  if (allowed === false) return { stop: { ok: false, error: 'No QuickBooks for this company: its Dash Books is its only books.', noqbo: true, tids } };
  const conn = (await db(`dash_items?select=id,data&company=eq.${company}&product=eq.books&kind=eq.qboconn&limit=1`))[0];
  if (!conn || !conn.data || !conn.data.blob) return { stop: { ok: false, error: 'QuickBooks is not connected for the mirror yet', connect: true, tids } };
  const s = unseal(conn.data.blob);
  const t = await tokenRequest({ grant_type: 'refresh_token', refresh_token: s.r });
  const newBlob = seal({ r: t.refresh_token || s.r, realm: s.realm, at: Date.now() });
  await db('rpc/books_qbo_conn_put', { method: 'POST', body: { c: company, blob: newBlob, realm: s.realm } });   // saved first: Intuit has rotated it
  return { db, qb: qboClient(s.realm, t.access_token, fetchImpl, tids) };
}

// Item 661 · what QuickBooks itself shows for one calendar year, accrual, read only: Dash Brain and Dash Books set it beside the Dash figures.
export async function runTotals({ company, userToken, year, fetchImpl = fetch }) {
  const tids = []; const y = /^20\d\d$/.test(String(year || '')) ? String(year) : String(new Date().getFullYear());
  const o = await openFirm({ company, userToken, fetchImpl, tids }); if (o.stop) return o.stop;
  const rep = await o.qb.call('GET', `reports/ProfitAndLoss?start_date=${y}-01-01&end_date=${y}-12-31&accounting_method=Accrual`);
  const out = { income: 0, expenses: 0, net: 0 };
  const walk = rows => (rows || []).forEach(row => { if (row.Rows) walk(row.Rows.Row); if (row.Summary && row.group) { const c = row.Summary.ColData || [], v = money((c[c.length - 1] || {}).value) || 0;
    if (row.group === 'Income' || row.group === 'OtherIncome') out.income += v; if (['Expenses', 'OtherExpenses', 'COGS'].includes(row.group)) out.expenses += v; if (row.group === 'NetIncome') out.net = v; } });
  walk(rep && rep.Rows && rep.Rows.Row); out.income = money(out.income); out.expenses = money(out.expenses);
  return { ok: true, environment: env('QBO_ENV', 'sandbox'), year: y, at: new Date().toISOString(), ...out, tids };
}

// The whole run for one firm. deps lets the tests replace fetch and the clock.
export async function runMirror({ company, userToken, fetchImpl = fetch }) {
  const tids = []; const o = await openFirm({ company, userToken, fetchImpl, tids }); if (o.stop) return o.stop;
  const { db, qb } = o;
  const queue = await db(`dash_items?select=id,data&company=eq.${company}&product=eq.books&kind=eq.qbomirror&data->>status=in.(Waiting,Refused)&order=created_at.asc&limit=200`);
  const recs = queue.map(r => r.data).filter(r => KINDS.includes(r.kind)).sort((a, b) => KINDS.indexOf(a.kind) - KINDS.indexOf(b.kind)).slice(0, MAX_PER_RUN);
  const ids = new Set(); recs.forEach(r => { const c = r.copy || {}; ['invoice', 'supplier', 'expense', 'income', 'category', 'paidfrom'].forEach(k => { if (/^[0-9a-f-]{36}$/.test(String(c[k] || ''))) ids.add(c[k]); }); });
  const refs = {};
  if (ids.size) (await db(`dash_items?select=id,kind,data&company=eq.${company}&id=in.(${[...ids].join(',')})`)).forEach(r => { refs[r.id] = r.data || {}; });
  // a journal entry goes over whole: every line of it, with its account, whichever line was queued
  const entries = {}; const nos = [...new Set(recs.filter(r => r.kind === 'journal' && !r.baseline).map(r => String((r.copy || {}).entry || '').trim()).filter(Boolean))];
  for (const no of nos) entries[no] = (await db(`dash_items?select=id,data&company=eq.${company}&product=eq.books&kind=eq.journal&data->>entry=eq.${encodeURIComponent(no)}&limit=500`)).map(r => r.data || {});
  const accIds = [...new Set(Object.values(entries).flat().map(l => l.account).filter(x => /^[0-9a-f-]{36}$/.test(String(x || '')) && !refs[x]))];
  if (accIds.length) (await db(`dash_items?select=id,kind,data&company=eq.${company}&id=in.(${accIds.join(',')})`)).forEach(r => { refs[r.id] = r.data || {}; });
  Object.values(entries).flat().forEach(l => { l.__account = refs[l.account]; });
  const paidBy = new Set(queue.map(r => r.data).filter(r => r.kind === 'payment').map(r => (r.copy || {}).invoice));
  const cache = {}; const done = [];
  for (const rec of recs) {
    const c = rec.copy || {};
    const ctx = { invoice: refs[c.invoice], supplier: refs[c.supplier], account: refs[c.expense], income: refs[c.income], category: refs[c.category], paidfrom: refs[c.paidfrom], entry: entries[String(c.entry || '').trim()], hasPayment: paidBy.has(rec.item) };
    try {
      const r = await mirrorOne(qb, rec, ctx, cache);
      await db('rpc/books_qbo_done', { method: 'POST', body: { c: company, item: rec.item, qbo_id: String(r.qbo_id), sync_token: String(r.sync_token == null ? '' : r.sync_token), err: null } });
      done.push({ item: rec.item, kind: rec.kind, ok: true, qbo_id: r.qbo_id, note: r.note || '' });
    } catch (e) {
      await db('rpc/books_qbo_done', { method: 'POST', body: { c: company, item: rec.item, qbo_id: null, sync_token: null, err: e.message } });
      done.push({ item: rec.item, kind: rec.kind, ok: false, error: e.message });
    }
  }
  return { ok: true, environment: env('QBO_ENV', 'sandbox'), mirrored: done.filter(x => x.ok).length, refused: done.filter(x => !x.ok).length,
           left: Math.max(0, queue.length - recs.length), results: done, tids };
}
