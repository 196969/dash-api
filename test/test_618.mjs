// Item 618 · the HOT Leads click: only DashRite addresses are followed; the count never blocks the reader. No network.
import { clickTarget, countClick } from '../api/hooks.js';
let pass = 0, fail = 0; const ok = (n, c) => { c ? pass++ : fail++; console.log((c ? 'PASS  ' : 'FAIL  ') + n); };
ok('1 the DashRite site is followed', clickTarget('https://dashriteadvisory.com/services?x=1') === 'https://dashriteadvisory.com/services?x=1');
ok('2 a DashRite subdomain is followed', clickTarget('https://portal.dashriteadvisory.com/book') === 'https://portal.dashriteadvisory.com/book');
ok('3 the HOT Leads pages are followed', clickTarget('https://196969.github.io/hotleads-repo/who-we-are-what-we-do.html') !== '');
ok('4 another site is refused', clickTarget('https://evil.example/x') === '');
ok('5 a look-alike host is refused', clickTarget('https://dashriteadvisory.com.evil.example/') === '' && clickTarget('https://notdashriteadvisory.com/') === '');
ok('6 plain http and javascript are refused', clickTarget('http://dashriteadvisory.com/') === '' && clickTarget('javascript:alert(1)') === '');
const calls = []; const rpc = async (p, o) => { calls.push(o.body.t); return true; };
ok('7 a good token is counted', await countClick('3F2504E0-4F89-11D3-9A0C-0305E82C3301', rpc) === true && calls[0] === '3f2504e0-4f89-11d3-9a0c-0305e82c3301');
ok('8 a malformed token is not sent', await countClick("x' or 1=1", rpc) === false && calls.length === 1);
ok('9 a failing database answers false, never throws', await countClick('3f2504e0-4f89-11d3-9a0c-0305e82c3301', async () => { throw new Error('down'); }) === false);
console.log('----\npassed ' + pass + ', failed ' + fail); process.exit(fail ? 1 : 0);
