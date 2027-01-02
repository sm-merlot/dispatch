const test = require('node:test');
const assert = require('node:assert');
const crypto = require('crypto');
const { whatToTest, token, release } = require('./testflight.js');

const LOG = `# dispatch-app

## 0.2.0

### Minor Changes

- 6f770b4: Chats are faster. On Android, they are faster still. So are groups.
- e3bf881: Dispatch for Windows.

### Patch Changes

- 0a1b2c3: Fixes.

## 0.1.0

- abcdef1: Old.
`;

test('says what is new, but not of other systems', () => {
  const words = whatToTest(LOG, '0.2.0');
  assert.match(words, /^New:\n- Chats are faster\.\n- Fixes\.\n\nPlease try/);
  assert.doesNotMatch(words, /Old|Windows|Android|6f770b4/);
  assert.match(whatToTest(LOG, '9.9.9'), /^Please try/);
  assert.ok(whatToTest(`## 1.0.0\n${'- A long line of words.\n'.repeat(500)}`, '1.0.0').length <= 4000);
});

test('says also what was new in versions they never got', () => {
  const log = `${['0.10.0', '0.9.1', '0.9.0', '0.8.0'].map((v) => `## ${v}\n\n- 6f770b4: Made in ${v}.\n`).join('\n')}`;
  const of = (...a) => [...whatToTest(log, ...a).matchAll(/Made in (\S+)\./g)].map((m) => m[1]);
  assert.deepEqual(of('0.10.0', '0.8.0'), ['0.10.0', '0.9.1', '0.9.0']);
  assert.deepEqual(of('0.9.1', '0.9.0'), ['0.9.1']);
  assert.deepEqual(of('0.9.1'), ['0.9.1']);
});

test('the token is signed as Apple wants it', () => {
  const { privateKey, publicKey } = crypto.generateKeyPairSync('ec', { namedCurve: 'P-256' });
  const [head, body, signature] = token({ APPLE_API_KEY_ID: 'K', APPLE_API_ISSUER_ID: 'I', APPLE_API_KEY_P8: privateKey.export({ type: 'pkcs8', format: 'pem' }) }).split('.');
  assert.ok(crypto.verify('sha256', Buffer.from(`${head}.${body}`), { key: publicKey, dsaEncoding: 'ieee-p1363' }, Buffer.from(signature, 'base64url')));
  assert.equal(JSON.parse(Buffer.from(head, 'base64url')).kid, 'K');
});

function apple({ ready = 1, known = ready, text = null, reviewed = false } = {}) {
  let asked = 0;
  const did = [];
  const ask = async (method, what, body) => {
    if (method !== 'GET') { did.push([method, what, body.data.attributes?.whatsNew]); return {}; }
    if (what.startsWith('/apps?')) return { data: [{ id: 'app' }] };
    if (what.startsWith('/betaGroups?')) return { data: [{ id: 'g', attributes: { name: 'Friends' } }] };
    if (what.startsWith('/builds?')) {
      return {
        data: ++asked < ready ? [] : [{ id: 'b', attributes: { version: '7', processingState: 'VALID' } }],
        included: asked < known ? undefined : [{ attributes: { externalBuildState: 'READY_FOR_BETA_SUBMISSION' } }],
      };
    }
    if (what.startsWith('/builds/b/')) return { data: [{ id: 't', attributes: { whatsNew: text } }] };
    return { data: reviewed ? [{ attributes: { betaReviewState: 'APPROVED' } }] : [] };
  };
  return { ask, did };
}
const run = (a, more) => release({ ask: a.ask, version: '0.2.0', words: 'New', wait: async () => {}, log: () => {}, tries: 5, ...more });

test('waits for both builds, then gives them out', async () => {
  // It is valid before the testers can have it.
  const a = apple({ ready: 2, known: 4 });
  const seen = [];
  await run(a, { log: (l) => seen.push(l) });
  assert.match(seen[0], /READY_FOR_BETA_SUBMISSION/);
  const once = [['PATCH', '/betaBuildLocalizations/t', 'New'], ['POST', '/betaGroups/g/relationships/builds', undefined], ['POST', '/betaAppReviewSubmissions', undefined]];
  assert.deepEqual(a.did, [...once, ...once]);
});

test('leaves alone what is done, and a dry run does nothing', async () => {
  const done = apple({ text: 'By hand', reviewed: true });
  await run(done);
  assert.deepEqual(done.did.map((d) => d[1]), Array(2).fill('/betaGroups/g/relationships/builds'));
  const dry = apple();
  await run(dry, { dry: true });
  assert.deepEqual(dry.did, []);
  await assert.rejects(run(apple({ ready: 99 })), /in time/);
  await assert.rejects(run(apple({ known: 99 })), /in time/);
});
