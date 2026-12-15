// Item 613 · the HOT Leads open image: the token check and the call, without a network.
import { countOpen } from '../api/hooks.js';
let pass = 0, fail = 0; const ok = (n, c) => { c ? pass++ : fail++; console.log((c ? 'PASS  ' : 'FAIL  ') + n); };
const calls = []; const rpc = async (path, o) => { calls.push([path, o.body.t]); return true; };
ok('1 a good token is counted', await countOpen('3F2504E0-4F89-11D3-9A0C-0305E82C3301.gif', rpc) === true && calls[0][1] === '3f2504e0-4f89-11d3-9a0c-0305e82c3301');
ok('2 a malformed token is not sent', await countOpen("x' or 1=1", rpc) === false && calls.length === 1);
ok('3 an empty token is not sent', await countOpen('', rpc) === false && calls.length === 1);
ok('4 a failing database answers false, never throws', await countOpen('3f2504e0-4f89-11d3-9a0c-0305e82c3301', async () => { throw new Error('down'); }) === false);
console.log('----\npassed ' + pass + ', failed ' + fail); process.exit(fail ? 1 : 0);
