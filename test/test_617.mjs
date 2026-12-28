// Item 617 · the Dash Books -> QuickBooks mirror, against an in-memory Dash and an in-memory QuickBooks. No network.
process.env.TOKEN_KEY = 'k'.repeat(40); process.env.SUPABASE_URL = 'https://db.test'; process.env.SUPABASE_ANON_KEY = 'anon';
process.env.QBO_CLIENT_ID = 'id'; process.env.QBO_CLIENT_SECRET = 'secret'; process.env.QBO_ENV = 'sandbox';
const { seal, unseal, safeBack } = await import('../api/qbo/_lib.js');
const { runMirror, money } = await import('../api/qbo/_mirror.js');
let pass = 0, fail = 0; const ok = (n, c) => { c ? pass++ : fail++; console.log((c ? 'PASS  ' : 'FAIL  ') + n); };
const C = '11111111-1111-1111-1111-111111111111';
const id = n => '00000000-0000-0000-0000-' + String(n).padStart(12, '0');

function world() {
  const items = []; const done = []; let blob = seal({ r: 'refresh-1', realm: '9341', at: 1 }); const seen = { tokens: [] };
  const qbo = { Customer: [], Vendor: [], Invoice: [], Payment: [], Bill: [], Item: [{ Id: '1', Name: 'Services', Type: 'Service' }], Account: [{ Id: '7', Name: 'Software', AccountType: 'Expense' }, { Id: '8', Name: 'Office', AccountType: 'Expense' }], sent: [] };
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
      const ent = p.split('/')[0]; const E = ent.charAt(0).toUpperCase() + ent.slice(1);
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
let W = world();
W.add(1, 'supplier', { name: 'Voila Norbert' });
W.add(2, 'invoice', { no: 'INV-1001', customer: "O'Brien & Sons", date: '2026-12-15', due: '2027-01-14', amount: '$4,500.00', status: 'Sent' });
W.add(3, 'payment', { invoice: id(2), date: '2026-12-20', amount: '2000', method: 'ACH' });
W.add(4, 'bill', { supplier: id(1), ref: 'NB-77', date: '2026-12-10', due: '2026-12-24', amount: '49', expense: id(9), market: 'Illinois', status: 'To pay' });
W.items.push({ id: id(9), kind: 'account', data: { name: 'Software' } });
W.add(5, 'bill', { supplier: id(1), ref: 'NB-78', date: '2026-12-11', due: '2026-12-25', amount: '0', expense: id(9), status: 'To pay' });
W.add(6, 'invoice', { no: 'INV-1002', customer: 'Acme Drill', date: '2026-12-15', amount: '1200', status: 'Paid' });

let out = await runMirror({ company: C, userToken: 'user-token', fetchImpl: W.fetchImpl });
ok('1 the run answers ok, in the sandbox environment', out.ok === true && out.environment === 'sandbox');
ok('2 five records mirrored and one refused', out.mirrored === 5 && out.refused === 1);
ok('3 the rotated QuickBooks connection is saved back, sealed', unseal(W.getBlob()).r === 'refresh-2' && unseal(W.getBlob()).realm === '9341');
ok('4 the supplier became one QuickBooks vendor', W.qbo.Vendor.length === 1 && W.qbo.Vendor[0].DisplayName === 'Voila Norbert');
ok('5 the invoice carries the customer, number, dates and amount', (() => { const i = W.qbo.Invoice.find(x => x.DocNumber === 'INV-1001'); return i && i.Line[0].Amount === 4500 && i.DueDate === '2027-01-14' && W.qbo.Customer.some(c => c.DisplayName === "O'Brien & Sons" && c.Id === i.CustomerRef.value); })());
ok('6 nothing is ever emailed to a customer', W.qbo.sent.length === 0 && W.qbo.Invoice.every(i => i.EmailStatus === 'NotSet'));
ok('7 the payment is linked to its invoice and leaves the right balance', W.qbo.Invoice.find(x => x.DocNumber === 'INV-1001').Balance === 2500);
ok('8 the bill uses the named expense account and carries its market', (() => { const b = W.qbo.Bill.find(x => x.DocNumber === 'NB-77'); return b && b.Line[0].AccountBasedExpenseLineDetail.AccountRef.value === '7' && /Illinois/.test(b.PrivateNote); })());
ok('9 a refusal keeps QuickBooks’ reason', W.done.some(d => d.item === id(5) && /Amount must be positive/.test(d.err)));
ok('10 an invoice marked Paid with no payment record is paid once in QuickBooks', W.qbo.Invoice.find(x => x.DocNumber === 'INV-1002').Balance === 0 && W.qbo.Payment.length === 2);
ok('11 suppliers are mirrored before the bills that name them', out.results[0].kind === 'supplier');
// a second run: only what changed goes again
W.items.find(x => x.id === 'q2').data = Object.assign({}, W.items.find(x => x.id === 'q2').data, { status: 'Waiting', copy: Object.assign({}, W.items.find(x => x.id === 'q2').data.copy, { due: '2027-01-30' }) });
const nInv = W.qbo.Invoice.length;
out = await runMirror({ company: C, userToken: 'user-token', fetchImpl: W.fetchImpl });
ok('12 a changed invoice is updated, never duplicated', W.qbo.Invoice.length === nInv && W.qbo.Invoice.find(x => x.DocNumber === 'INV-1001').DueDate === '2027-01-30');
ok('13 the refused bill is tried again and refused again, with its reason', out.refused === 1 && out.mirrored === 1);
ok('14 the second run used the rotated refresh token', W.seen.tokens[1] === 'refresh-2');
// an invoice already in QuickBooks under the same number is adopted, not made twice
W = world(); W.qbo.Invoice.push({ Id: '55', SyncToken: '3', DocNumber: 'INV-2000', Balance: 10, CustomerRef: { value: '1' } });
W.add(7, 'invoice', { no: 'INV-2000', customer: 'Acme', date: '2026-12-15', amount: '10', status: 'Sent' });
out = await runMirror({ company: C, userToken: 'user-token', fetchImpl: W.fetchImpl });
ok('15 an invoice already in QuickBooks is adopted, not made twice', W.qbo.Invoice.length === 1 && W.done[0].qbo_id === '55');
// no sign-in, no connection
W = world();
ok('16 another person’s sign-in is refused by Dash', await runMirror({ company: C, userToken: 'wrong', fetchImpl: W.fetchImpl }).then(() => false, e => /Dash 401/.test(e.message)));
ok('17 a malformed firm id is refused before any call', await runMirror({ company: "x' or 1=1", userToken: 'user-token', fetchImpl: W.fetchImpl }).then(() => false, e => /Name the firm/.test(e.message)));
const W2 = world(); const f2 = async (u, o) => (new URL(u).searchParams.get('kind') === 'eq.qboconn' ? { ok: true, status: 200, headers: { get: () => '' }, text: async () => '[]', json: async () => [] } : W2.fetchImpl(u, o));
out = await runMirror({ company: C, userToken: 'user-token', fetchImpl: f2 });
ok('18 with no connection the run asks to connect and touches nothing', out.ok === false && out.connect === true && W2.qbo.Invoice.length === 0);
ok('19 money reads $4,500.00 as 4500', money('$4,500.00') === 4500 && money('') === null);
ok('20 sign-in returns only to a Dash address', safeBack('https://196969.github.io/dash-app-/app-books.html?x=1') === 'https://196969.github.io/dash-app-/app-books.html' && safeBack('https://evil.example/x') === '' && safeBack('javascript:alert(1)') === '');
console.log('----\npassed ' + pass + ', failed ' + fail); process.exit(fail ? 1 : 0);
