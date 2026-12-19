// Item 636 · a company marked No QuickBooks is never mirrored: node test/test_636.mjs
process.env.SUPABASE_URL = 'https://x.supabase.co'; process.env.SUPABASE_ANON_KEY = 'anon'; process.env.QBO_SEAL_KEY = process.env.QBO_SEAL_KEY || 'k'.repeat(64);
const { runMirror } = await import('../api/qbo/_mirror.js');
let pass = 0, fail = 0; const calls = [];
const check = (n, ok) => { ok ? pass++ : fail++; console.log((ok ? 'PASS  ' : 'FAIL  ') + n); };
const fake = allowed => async (url, o) => { calls.push(url); if (url.includes('rpc/dash_qbo_allowed')) return { ok: true, text: async () => JSON.stringify(allowed) }; return { ok: true, text: async () => '[]' }; };
const C = '11111111-1111-4111-8111-111111111111';
let r = await runMirror({ company: C, userToken: 't', fetchImpl: fake(false) });
check('1 a No QuickBooks company is refused', r.ok === false && r.noqbo === true);
check('2 nothing else is read for it', calls.length === 1);
calls.length = 0; r = await runMirror({ company: C, userToken: 't', fetchImpl: fake(true) });
check('3 an allowed company goes on to its connection', r.connect === true && calls.length === 2);
console.log('----\npassed ' + pass + ', failed ' + fail); process.exit(fail ? 1 : 0);
