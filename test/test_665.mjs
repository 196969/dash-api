// Item 665 · Dash Growth and Dash Legal: the daily counts, no names in a text, both addresses allowed. node test/test_665.mjs
const M = await import('../api/_sms.js'), S = await import('../api/_ss.js');
let pass = 0, fail = 0; const check = (n, ok, got) => { ok ? pass++ : fail++; console.log((ok ? 'PASS  ' : 'FAIL  ') + n + (ok ? '' : '  (got: ' + JSON.stringify(got) + ')')); };
const T = '2027-01-05', eq = (a, b) => JSON.stringify(a) === JSON.stringify(b), i = (kind, data) => ({ kind, data });
const g = [i('prospect', { name: 'Dana', email: 'd@x.test', seqstate: 'Running', nexttouch: '2027-01-04' }), i('prospect', { email: 'Stop@x.test', seqstate: 'Running', nexttouch: '2027-01-04' }), i('prospect', { seqstate: 'Running', nexttouch: '2027-01-04', consent: 'No' }), i('prospect', { seqstate: 'Paused', nexttouch: '2027-01-04' }), i('dnc', { email: 'stop@x.test' }), i('event', { followup: '2027-01-05' }), i('question', { q: 'Private words' }), i('lnote', { text: 'Private note' })];
let d = M.digest('growth', g, T); check('1 growth: one touch (not the two who asked to stop), one event, one question', eq(d, ['1 touch due', '1 event follow-up due', '1 buyer question to answer']), d);
const l = [i('contract', { party: 'Coastal', end: '2027-02-20', notice: 30, status: 'Signed' }), i('contract', { end: '2027-02-20', notice: 30, status: 'Ended' }), i('obligation', { due: '2027-01-01' }), i('compliance', { due: '2027-01-10' }), i('approval', { decision: 'Waiting' }), i('matter', { name: 'Private claim', next: '2027-01-09' }), i('lnote', { text: 'Private note' })];
d = M.digest('legal', l, T); check('2 legal: notice, overdue, filing, approval, dispute date', eq(d, ['1 contract with a notice date within 30 days', '1 obligation or filing overdue', '1 filing due within two weeks', '1 approval waiting', '1 dispute date within a week']), d);
check('3 no name, no party and no note is ever texted', !/Dana|Coastal|Private/.test(M.message('legal', 'X', d) + M.digest('growth', g, T).join()));
check('4 nothing waiting, nothing said', !M.digest('growth', [], T).length && !M.digest('legal', [], T).length);
check('5 each text names its own address', /growth\.dashriteadvisory\.com$/.test(M.message('growth', 'X', ['a'])) && /legal\.dashriteadvisory\.com$/.test(M.message('legal', 'X', ['a'])));
const o = S.origins(); check('6 the server answers both addresses', ['growth', 'legal'].every(x => o.includes('https://' + x + '.dashriteadvisory.com')), o);
console.log('passed ' + pass + ', failed ' + fail); process.exit(fail ? 1 : 0);
