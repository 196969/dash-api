// Item 585 · Dash Core on the server: no prices leave the server, every family address is allowed, entitlement words. node test/test_585.mjs
let n = 0, bad = 0; const ok = (c, m) => { n++; if (!c) { bad++; console.log('FAIL ' + m); } };
const mkres = () => { const o = { code: 0, json: null, h: {} }; o.res = { setHeader: (k, v) => { o.h[k] = v; }, status: c => { o.code = c; return { json: j => { o.json = j; }, end: () => {} }; }, end: () => {} }; return o; };
const ss = await import('../api/_ss.js');
const pc = await import('../api/public-config.js');
let o = mkres(); await pc.default({ method: 'GET', headers: { origin: 'https://crm.dashriteadvisory.com' } }, o.res);
const txt = JSON.stringify(o.json || {});
ok(o.code === 200, 'public-config answers');
ok(ss.origins().includes('https://raptor.dashriteadvisory.com') && ss.PRODUCTS.crm.origin === 'https://raptor.dashriteadvisory.com', 'Item 642: Dash Raptor lives at raptor.dashriteadvisory.com and is an allowed origin');
ok(!/monthly|price|\$\d/i.test(txt), 'public-config carries no price (' + txt.slice(0, 120) + ')');
ok(['crm', 'growth', 'ascend', 'books', 'legal', 'portal', 'learn'].every(k => o.json.products[k] && o.json.products[k].trial === true), 'the seven sellable products each offer the trial');
ok(o.json.products.mentor && o.json.products.mentor.invitationOnly === true && o.json.products.mentor.trial === false, 'Dash Mentorship is invitation only');
ok(o.json.trialDays === 14, 'the trial is 14 days');
ok(!['command', 'projects', 'people', 'acquisitions', 'connectors', 'essentials', 'professional', 'rite'].some(k => k in o.json.products), 'the retired standalones and bundles are gone (growth is the Dash Growth product since Item 596)');
const org = ss.origins();
ok(['crm', 'growth', 'ascend', 'books', 'legal', 'portal', 'learn', 'mentor'].every(s => org.includes('https://' + s + '.dashriteadvisory.com')), 'every family address is an allowed origin');
ok(ss.safeReturn('https://books.dashriteadvisory.com/#home') && !ss.safeReturn('https://evil.example/'), 'return addresses stay inside the family');
const rows = [{ company: 'a', product: 'crm', status: 'trial', trial_ends: '2026-12-20' }, { company: 'a', product: 'books', status: 'trial', trial_ends: '2026-12-01' }, { company: 'b', product: 'legal', status: 'active' }, { company: 'b', product: 'portal', status: 'lapsed' }];
ok(JSON.stringify(ss.entitlementsFrom(rows, '2026-12-13')) === '["a:crm","b:legal"]', 'a live trial and an active product open; an ended trial and a lapsed one do not');
ok(ss.coreStatus('active') === 'active' && ss.coreStatus('trialing') === 'active' && ss.coreStatus('past_due') === 'lapsed' && ss.coreStatus('unpaid') === 'lapsed' && ss.coreStatus('canceled') === 'cancelled' && ss.coreStatus('active', true) === 'cancelled', 'Stripe statuses map to Dash Core words');
const billing = await import('../api/billing.js');
o = mkres(); await billing.default({ method: 'POST', headers: { origin: 'https://crm.dashriteadvisory.com' }, query: { op: 'checkout' }, body: '{"product":"crm","tier":"growth","company":"x"}', [Symbol.asyncIterator]: async function* () {} }, o.res);
ok(o.code === 503 && o.json.what === 'billing', 'checkout reads not_configured until Stripe is set');
// plant: a price leaking into public-config must be caught by the price check above
const leak = JSON.stringify({ products: { crm: { monthly: 15 } } }); ok(/monthly|price|\$\d/i.test(leak), 'control: a planted price is caught by the same check');
console.log(bad ? 'test_585: ' + bad + ' of ' + n + ' FAILED' : 'test_585: all ' + n + ' passed'); process.exit(bad ? 1 : 0);
