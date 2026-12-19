// Item 639 · the HOT Leads vault endpoint: only a GitHub OIDC token signed by GitHub, for the private repository's main branch, gets in.
import crypto from 'node:crypto';
import { verifyGithubOidc, vaultRows, VAULT_PATH } from '../api/hooks.js';
let pass = 0, fail = 0; const ck = (n, ok) => { ok ? pass++ : fail++; console.log((ok ? 'PASS  ' : 'FAIL  ') + n); };
const { publicKey, privateKey } = crypto.generateKeyPairSync('rsa', { modulusLength: 2048 });
const other = crypto.generateKeyPairSync('rsa', { modulusLength: 2048 });
const jwk = Object.assign(publicKey.export({ format: 'jwk' }), { kid: 'k1', alg: 'RS256' });
const keys = async () => [jwk];
const u = o => Buffer.from(JSON.stringify(o)).toString('base64url');
function sign(claims, key = privateKey, hdr = { alg: 'RS256', kid: 'k1' }) { const h = u(hdr), c = u(claims); const s = crypto.sign('RSA-SHA256', Buffer.from(h + '.' + c), key).toString('base64url'); return h + '.' + c + '.' + s; }
const now = Math.floor(Date.now() / 1000);
const good = { iss: 'https://token.actions.githubusercontent.com', aud: 'dash-api-hl-vault', repository: '196969/hotleads-private', ref: 'refs/heads/main', exp: now + 300, nbf: now - 5, sha: 'abc' };
const want = { aud: 'dash-api-hl-vault', repo: '196969/hotleads-private', ref: 'refs/heads/main' };
ck('1 a token GitHub signed for the private repository gets in', !!(await verifyGithubOidc(sign(good), want, keys)));
ck('2 a token signed by anyone else is refused', !(await verifyGithubOidc(sign(good, other.privateKey), want, keys)));
ck('3 the public repository is refused', !(await verifyGithubOidc(sign({ ...good, repository: '196969/hotleads-repo' }), want, keys)));
ck('4 another branch is refused', !(await verifyGithubOidc(sign({ ...good, ref: 'refs/heads/dev' }), want, keys)));
ck('5 another audience is refused', !(await verifyGithubOidc(sign({ ...good, aud: 'something-else' }), want, keys)));
ck('6 an expired token is refused', !(await verifyGithubOidc(sign({ ...good, exp: now - 10 }), want, keys)));
ck('7 an unsigned token is refused', !(await verifyGithubOidc(sign(good, privateKey, { alg: 'none', kid: 'k1' }).split('.').slice(0, 2).join('.') + '.', want, keys)));
ck('8 a token for an unknown key is refused', !(await verifyGithubOidc(sign(good, privateKey, { alg: 'RS256', kid: 'zz' }), want, keys)));
ck('9 a tampered claim is refused', !(await verifyGithubOidc((t => { const p = t.split('.'); p[1] = u({ ...good, repository: '196969/hotleads-private', aud: 'x' }); return p.join('.'); })(sign(good)), want, keys)));
const v = vaultRows([{ path: 'florida.html', body: '<tr>x</tr>' }, { path: 'r.docx', body: Buffer.from('PK').toString('base64'), enc: 'base64' }], 'c1');
ck('10 rows carry their own fingerprint and size', v.rows && v.rows[0].sha === crypto.createHash('sha256').update('<tr>x</tr>').digest('hex') && v.rows[1].bytes === 2);
ck('11 a path that climbs out is refused', !!vaultRows([{ path: '../etc', body: 'x' }]).error && !VAULT_PATH.test('a/b'));
console.log('test_639: ' + pass + ' passed, ' + fail + ' failed'); process.exit(fail ? 1 : 0);
