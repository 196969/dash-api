// Item 661 · receipts, journal entries, exact accounts, income accounts and the year's totals, against an in-memory Dash and QuickBooks. No network.
process.env.TOKEN_KEY = 'k'.repeat(40); process.env.SUPABASE_URL = 'https://db.test'; process.env.SUPABASE_ANON_KEY = 'anon';
process.env.QBO_CLIENT_ID = 'id'; process.env.QBO_CLIENT_SECRET = 'secret'; process.env.QBO_ENV = 'sandbox';
const { seal, unseal, safeBack } = await import('../api/qbo/_lib.js');
const { runMirror, runTotals } = await import('../api/qbo/_mirror.js');
let pass = 0, fail = 0; const ok = (n, c) => { c ? pass++ : fail++; console.log((c ? 'PASS  ' : 'FAIL  ') + n); };
const C = '11111111-1111-1111-1111-111111111111';
const id = n => '00000000-0000-0000-0000-' + String(n).padStart(12, '0');

function world() {
  const items = []; const done = []; let blob = seal({ r: 'refresh-1', realm: '9341', at: 1 }); const seen = { tokens: [] };
  const qbo = { Customer: [], Vendor: [], Invoice: [], Payment: [], Bill: [], Item: [{ Id: '1', Name: 'Services', Type: 'Service' }], JournalEntry: [], Account: [{ Id: '7', Name: 'Meals', AcctNum: '6200', AccountType: 'Expense' }, { Id: '8', Name: 'Office & administrative', AcctNum: '6070', AccountType: 'Expense' }, { Id: '9', Name: 'AMEX Business ••1005', AcctNum: '2220', AccountType: 'Credit Card' }, { Id: '10', Name: 'Owner equity (book)', AcctNum: '3000', AccountType: 'Equity' }, { Id: '11', Name: 'Project fees', AcctNum: '4000', AccountType: 'Income' }], sent: [] };
  let next = 100;
  const resp = (status, j) => ({ ok: status < 300, status, headers: { get: () => 'tid-' + status }, json: async () => j, text: async () => JSON.stringify(j) });
  const fetchImpl = async (url, o = {}) => {
    const u = new URL(url); let body = null; try { body = o.body ? JSON.parse(o.body) : null; } catch (e) { body = null; }
    if (u.host === 'oauth.platform.intuit.com') { const p = new URLSearchParams(o.body); seen.tokens.push(p.get('refresh_token')); return resp(200, { access_token: 'acc', refresh_token: 'refresh-2' }); }
    if (u.host === 'db.test') {
      if (o.headers.Authorization !== 'Bearer user-token') return resp(401, { message: 'JWT' });
      const path = u.pathname.replace('/rest/v1/', '');
      if (path === 'rpc/books_qbo_conn_put') { blob = body.blob; return resp(200, true); }
      if (path === 'rpc/books_qbo_done') { done.push(body); const r = items.find(x => x.kind === 'qbomirror' && x.data.item === body.item); if (r) r.data = Object.assign({}, r.data, body.err ? { status: 'Refused', error: body.err } : { status: 'Mirrored', qbo_id: body.qbo_id, sync_token: body.sync_token }); return resp(200, true); }
      if (u.searchParams.get('kind') === 'eq.journal') return resp(200, items.filter(x => x.kind === 'journal' && 'eq.' + x.data.entry === u.searchParams.get('data->>entry')).map(x => ({ id: x.id, data: x.data })));
      const kind = u.searchParams.get('kind'); const idf = u.searchParams.get('id');
      if (kind === 'eq.qboconn') return resp(200, [{ id: 'conn', data: { blob } }]);
      if (kind === 'eq.qbomirror') return resp(200, items.filter(x => x.kind === 'qbomirror' && ['Waiting', 'Refused'].includes(x.data.status)).map(x => ({ id: x.id, data: x.data })));
      if (idf) { const want = idf.slice(4, -1).split(','); return resp(200, items.filter(x => want.includes(x.id)).map(x => ({ id: x.id, kind: x.kind, data: x.data }))); }
      return resp(400, { message: 'unexpected ' + path });
    }
    if (u.host === 'sandbox-quickbooks.api.intuit.com') {
      if (o.headers.Authorization !== 'Bearer acc') return resp(401, {});
      const p = u.pathname.split('/').slice(4).join('/');
      if (p === 'query') {
        const sql = u.searchParams.get('query'); const m = sql.match(/from (\w+)(?: where (\w+) = '((?:[^'\\]|\\.)*)')?/);
        const val = m[3] ? m[3].replace(/\\'/g, "'") : null; const list = qbo[m[1]].filter(x => !m[2] || String(x[m[2]]) === val);
        return resp(200, { QueryResponse: { [m[1]]: list } });
      }
      if (p === 'reports/ProfitAndLoss') return resp(200, { Rows: { Row: [{ group: 'Income', Summary: { ColData: [{ value: 'Total Income' }, { value: '100.10' }] } }, { group: 'Expenses', Rows: { Row: [] }, Summary: { ColData: [{ value: 'Total Expenses' }, { value: '5572.48' }] } }, { group: 'NetIncome', Summary: { ColData: [{ value: 'Net Income' }, { value: '-5472.38' }] } }] } });
      const ent = p.split('/')[0]; const E = ent === 'journalentry' ? 'JournalEntry' : ent.charAt(0).toUpperCase() + ent.slice(1);
      if (o.method === 'GET') return resp(200, { [E]: qbo[E].find(x => x.Id === p.split('/')[1]) });
      if (/send/.test(p)) { qbo.sent.push(p); return resp(200, {}); }
      if (E === 'Invoice' && !body.Id) { const r = Object.assign({ Id: String(next++), SyncToken: '0', Balance: body.Line[0].Amount }, body); qbo.Invoice.push(r); return resp(200, { Invoice: r }); }
      if (E === 'Payment') { const r = Object.assign({ Id: String(next++), SyncToken: '0' }, body); qbo.Payment.push(r); const inv = qbo.Invoice.find(x => x.Id === body.Line[0].LinkedTxn[0].TxnId); inv.Balance = Math.round((inv.Balance - body.TotalAmt) * 100) / 100; return resp(200, { Payment: r }); }
      if (body.Id) { const r = qbo[E].find(x => x.Id === body.Id); if (!r) return resp(400, { Fault: { Error: [{ Message: 'Object Not Found' }] } }); Object.assign(r, body, { SyncToken: String(Number(r.SyncToken) + 1) }); return resp(200, { [E]: r }); }
      if (E === 'Bill' && body.Line[0].Amount <= 0) return resp(400, { Fault: { Error: [{ Message: 'Amount must be positive' }] } });
      const r = Object.assign({ Id: String(next++), SyncToken: '0' }, body); qbo[E].push(r); return resp(200, { [E]: r });
    }
    return resp(404, {});
  };
  const add = (n, kind, data) => { items.push({ id: id(n), kind, data }); items.push({ id: 'q' + n, kind: 'qbomirror', data: { item: id(n), kind, copy: data, status: 'Waiting' } }); };
  return { items, done, qbo, fetchImpl, add, seen, getBlob: () => blob };
}
globalThis.fetch = (...a) => W.fetchImpl(...a);
const run = () => runMirror({ company: C, userToken: 'user-token', fetchImpl: W.fetchImpl });
const acct = (n, code, name) => W.items.push({ id: id(n), kind: 'account', data: { code, name } });
const accts = () => { acct(90, '6070', 'Office & administrative'); acct(91, '2220', 'Credit card payable — AMEX Business ••1005'); acct(92, '3000', 'Owner equity (book)'); acct(93, '4000', 'Project fees'); acct(94, '6999', 'Not in QuickBooks'); };
const err = n => (W.done.filter(d => d.item === id(n)).pop() || {}).err || '';
const side = (je, t) => je.Line.find(l => l.JournalEntryLineDetail.PostingType === t);
let W = world(); accts();
W.add(1, 'receipt', { date: '2027-01-05', vendor: 'FedEx', amount: '12.40', category: id(90), paidfrom: id(91) });
W.add(2, 'receipt', { date: '2027-01-06', vendor: 'Best Buy', amount: '-30', category: id(90), paidfrom: id(92) });
W.add(3, 'receipt', { date: '2027-01-06', vendor: 'No payer', amount: '5', category: id(90) });
W.add(4, 'receipt', { date: '2027-01-06', vendor: 'Wrong account', amount: '5', category: id(94), paidfrom: id(92) });
W.add(5, 'journal', { date: '2027-01-31', entry: 'JE-1', account: id(90), debit: '40', credit: '', memo: 'Accrual' });
W.add(6, 'journal', { date: '2027-01-31', entry: 'JE-1', account: id(92), debit: '', credit: '40', memo: 'Accrual' });
W.add(7, 'journal', { date: '2027-01-31', entry: 'JE-2', account: id(90), debit: '40', credit: '' });
W.add(8, 'bill', { supplier: id(80), ref: 'B-1', date: '2027-01-02', due: '2027-01-12', amount: '9', expense: id(94) });
W.add(9, 'bill', { supplier: id(80), ref: 'B-2', date: '2027-01-02', due: '2027-01-12', amount: '9' });
W.items.push({ id: id(80), kind: 'supplier', data: { name: 'Acme' } });
W.add(10, 'invoice', { no: 'INV-1', customer: 'Client', date: '2027-01-02', amount: '1500', status: 'Sent', income: id(93) });
W.add(11, 'receipt', { date: '2026-09-01', vendor: 'Old', amount: '3', category: id(90), paidfrom: id(92) }); W.items.find(x => x.id === 'q11').data.baseline = true;
W.add(12, 'journal', { date: '2026-09-01', entry: 'JE-OLD', account: id(90), debit: '3', credit: '' }); W.items.find(x => x.id === 'q12').data.baseline = true;
let out = await run(); const J = () => W.qbo.JournalEntry;
ok('1 the receipt becomes one entry: category debited, the card credited', (() => { const j = J().find(x => /FedEx/.test(x.PrivateNote)); return j && side(j, 'Debit').JournalEntryLineDetail.AccountRef.value === '8' && side(j, 'Credit').JournalEntryLineDetail.AccountRef.value === '9' && j.Line.every(l => l.Amount === 12.4) && j.TxnDate === '2027-01-05'; })());
ok('2 a refund turns the two sides round', (() => { const j = J().find(x => /Best Buy/.test(x.PrivateNote)); return side(j, 'Debit').JournalEntryLineDetail.AccountRef.value === '10' && side(j, 'Credit').JournalEntryLineDetail.AccountRef.value === '8' && j.Line[0].Amount === 30; })());
ok('3 a receipt with nothing under Paid from says so', /Choose what paid for it/.test(err(3)));
ok('4 a category QuickBooks does not have is refused by name, never guessed', /no account 6999 Not in QuickBooks/.test(err(4)));
ok('5 a journal entry goes over whole, once, for its two queued lines', J().filter(x => x.DocNumber === 'JE-1').length === 1 && J().find(x => x.DocNumber === 'JE-1').Line.length === 2 && !err(5) && !err(6));
ok('6 half an entry waits', /one line only/.test(err(7)) && !J().some(x => x.DocNumber === 'JE-2'));
ok('7 a bill whose account is not in QuickBooks is refused, not put in another account', /no account 6999/.test(err(8)) && W.qbo.Bill.length === 0);
ok('8 a bill with no account asks for one', /No expense account is chosen/.test(err(9)));
ok('9 the invoice posts to its own income account through a new item', (() => { const it = W.qbo.Item.find(x => x.IncomeAccountRef && x.IncomeAccountRef.value === '11'); return it && W.qbo.Invoice[0].Line[0].SalesItemLineDetail.ItemRef.value === it.Id; })());
ok('10 what was entered by hand before the link is never copied', /before the link/.test(err(11)) && /before the link/.test(err(12)) && !J().some(x => /Old|JE-OLD/.test(x.PrivateNote)));
ok('11 an account matches by number even when its name differs', J().some(j => side(j, 'Credit').JournalEntryLineDetail.AccountRef.value === '9'));
const n = J().length; W.items.find(x => x.id === 'q1').data = { ...W.items.find(x => x.id === 'q1').data, status: 'Waiting', copy: { ...W.items.find(x => x.id === 'q1').data.copy, amount: '13' } };
await run(); ok('12 a corrected receipt updates its entry, never a second one', J().length === n && J().find(x => /FedEx/.test(x.PrivateNote)).Line[0].Amount === 13);
const q5 = W.items.find(x => x.id === 'q5').data; q5.status = 'Waiting'; delete q5.qbo_id; await run(); ok('13 an entry QuickBooks already took is found by its number, not made twice', J().filter(x => x.DocNumber === 'JE-1').length === 1);
W = world(); accts(); W.qbo.JournalEntry.push({ Id: '77', SyncToken: '0', DocNumber: 'JE-9', PrivateNote: 'typed by hand', Line: [] });
W.add(1, 'journal', { date: '2027-01-31', entry: 'JE-9', account: id(90), debit: '4', credit: '' }); W.add(2, 'journal', { date: '2027-01-31', entry: 'JE-9', account: id(92), debit: '', credit: '4' });
await run(); ok('14 a hand-typed entry with the same number is never overwritten', /did not come from Dash Books/.test(err(1)) && W.qbo.JournalEntry[0].PrivateNote === 'typed by hand');
W = world(); accts(); W.add(1, 'journal', { date: '2027-01-31', entry: 'JE-7', account: id(90), debit: '4', credit: '' }); W.add(2, 'journal', { date: '2027-01-31', entry: 'JE-7', account: id(92), debit: '', credit: '3' });
await run(); ok('15 an entry that does not balance is refused with the amount', /out by \$1\.00/.test(err(1)));
const t = await runTotals({ company: C, userToken: 'user-token', year: '2026', fetchImpl: W.fetchImpl });
ok('16 the year’s totals are read from QuickBooks', t.ok && t.income === 100.1 && t.expenses === 5572.48 && t.net === -5472.38 && t.year === '2026');
console.log('----\npassed ' + pass + ', failed ' + fail); process.exit(fail ? 1 : 0);
