// node --test scripts/create-tags.test.js
const { test } = require('node:test');
const assert = require('node:assert');
const { execFileSync, spawn } = require('child_process');
const fs = require('fs');
const http = require('http');
const os = require('os');
const path = require('path');

const SCRIPT = path.join(__dirname, 'create-tags.js');

/// A throwaway repo with a bare origin, at the state after a version PR merge.
function repo({ server = '0.1.0', app = '0.0.0', subject = 'chore: version packages (#7)', extraCommit = false } = {}) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'tags-'));
  const origin = `${dir}/origin.git`;
  const work = `${dir}/work`;
  const git = (...a) => execFileSync('git', a, { cwd: work, stdio: 'pipe' }).toString().trim();
  execFileSync('git', ['init', '-q', '--bare', origin]);
  fs.mkdirSync(`${work}/server`, { recursive: true });
  fs.mkdirSync(`${work}/app`, { recursive: true });
  execFileSync('git', ['init', '-q', '-b', 'main'], { cwd: work });
  git('config', 'user.email', 't@t');
  git('config', 'user.name', 't');
  git('remote', 'add', 'origin', origin);
  fs.writeFileSync(`${work}/README.md`, 'x\n');
  git('add', '.');
  git('commit', '-qm', 'start');
  fs.writeFileSync(`${work}/server/package.json`, JSON.stringify({ name: 'board-server', version: server }));
  fs.writeFileSync(`${work}/app/package.json`, JSON.stringify({ name: 'dispatch-app', version: app }));
  git('add', '.');
  git('commit', '-qm', subject);
  if (extraCommit) {
    fs.writeFileSync(`${work}/README.md`, 'y\n');
    git('commit', '-qam', 'later unrelated merge (#9)');
  }
  return { work, origin, git, head: git('rev-parse', 'HEAD') };
}

/// Fake GitHub API: PR 7's head sha, which shas have passing full runs, and
/// what was posted.
async function fakeApi({ prHead = 'prsha', passed = [] } = {}) {
  const calls = [];
  const srv = http.createServer((req, res) => {
    let body = '';
    req.on('data', (c) => (body += c));
    req.on('end', () => {
      calls.push({ method: req.method, url: req.url, body, auth: req.headers.authorization });
      res.setHeader('content-type', 'application/json');
      if (req.url === '/repos/o/r/pulls/7') return res.end(JSON.stringify({ head: { sha: prHead } }));
      const m = /\/actions\/workflows\/test\.yml\/runs\?head_sha=(\w+)&event=workflow_dispatch&status=success/.exec(req.url);
      if (m) {
        const runs = passed.includes(m[1]) ? [{ html_url: `https://run/${m[1]}` }] : [];
        return res.end(JSON.stringify({ workflow_runs: runs }));
      }
      if (req.method === 'POST' && req.url === '/repos/o/r/issues/7/comments') {
        res.statusCode = 201;
        return res.end('{}');
      }
      res.statusCode = 404;
      res.end('{}');
    });
  });
  await new Promise((r) => srv.listen(0, '127.0.0.1', r));
  return { url: `http://127.0.0.1:${srv.address().port}`, calls, close: () => srv.close() };
}

// Async on purpose: the fake API runs in this process, so a blocking spawn
// would leave it unable to answer the child.
function run(work, api, extra = {}) {
  // Copy the script into the repo so it resolves the repo as its root.
  fs.mkdirSync(`${work}/scripts`, { recursive: true });
  fs.copyFileSync(SCRIPT, `${work}/scripts/create-tags.js`);
  const env = { PATH: process.env.PATH, GITHUB_REPOSITORY: 'o/r', RELEASE_GUARD_TOKEN: 'tok', ...extra };
  if (api) env.GITHUB_API_URL = api.url;
  return new Promise((resolve, reject) => {
    const child = spawn('node', ['scripts/create-tags.js'], { cwd: work, env });
    let out = '', err = '';
    child.stdout.on('data', (d) => (out += d));
    child.stderr.on('data', (d) => (err += d));
    const timer = setTimeout(() => { child.kill(); reject(new Error(`timed out\n${out}\n${err}`)); }, 20_000);
    child.on('close', (code) => { clearTimeout(timer); resolve({ code, out, err }); });
  });
}

const remoteTags = (origin) => execFileSync('git', ['tag'], { cwd: origin }).toString().trim().split('\n').filter(Boolean);

test('nothing pending: no API calls, success', async () => {
  const r = repo({ server: '0.0.0' });
  const api = await fakeApi();
  try {
    const out = await run(r.work, api);
    assert.strictEqual(out.code, 0, out.err);
    assert.strictEqual(api.calls.length, 0);
  } finally { api.close(); }
});

test('passing full run on the version PR: tags pushed, New tag lines printed', async () => {
  const r = repo({ server: '0.1.0', app: '0.1.0' });
  const api = await fakeApi({ passed: ['prsha'] });
  try {
    const out = await run(r.work, api);
    assert.strictEqual(out.code, 0, out.err);
    assert.match(out.out, /New tag: board-server@0\.1\.0/);
    assert.match(out.out, /New tag: dispatch-app@0\.1\.0/);
    assert.deepStrictEqual(remoteTags(r.origin).sort(), ['app-v0.1.0', 'server-v0.1.0']);
    assert.ok(api.calls.every((c) => c.auth === 'Bearer tok'));
    // Second run: already tagged, nothing to do.
    const again = await run(r.work, api);
    assert.strictEqual(again.code, 0);
    assert.doesNotMatch(again.out, /New tag/);
  } finally { api.close(); }
});

test('tags are reported to changesets/action through CHANGESETS_OUTPUT', async () => {
  const r = repo({ server: '0.1.0', app: '0.1.0' });
  const api = await fakeApi({ passed: ['prsha'] });
  const output = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'cs-out-')), 'out.ndjson');
  try {
    const out = await run(r.work, api, { CHANGESETS_OUTPUT: output });
    assert.strictEqual(out.code, 0, out.err);
    const events = fs.readFileSync(output, 'utf8').trim().split('\n').map((l) => JSON.parse(l));
    assert.deepStrictEqual(events.sort((a, b) => a.tag.localeCompare(b.tag)), [
      { type: 'git-tag', tag: 'app-v0.1.0', packageName: 'dispatch-app' },
      { type: 'git-tag', tag: 'server-v0.1.0', packageName: 'board-server' },
    ]);
  } finally { api.close(); }
});

test('dry run reports nothing to changesets/action', async () => {
  const r = repo();
  const api = await fakeApi({ passed: ['prsha'] });
  const output = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'cs-out-')), 'out.ndjson');
  try {
    const out = await run(r.work, api, { CHANGESETS_OUTPUT: output, RELEASE_GUARD_DRY_RUN: '1' });
    assert.strictEqual(out.code, 0, out.err);
    assert.ok(!fs.existsSync(output));
  } finally { api.close(); }
});

test('passing full run on main only also releases', async () => {
  const r = repo();
  const api = await fakeApi({ passed: [r.head] });
  try {
    const out = await run(r.work, api);
    assert.strictEqual(out.code, 0, out.err);
    assert.deepStrictEqual(remoteTags(r.origin), ['server-v0.1.0']);
  } finally { api.close(); }
});

test('no passing full run: refuses, comments once on the version PR', async () => {
  const r = repo();
  const api = await fakeApi();
  try {
    const out = await run(r.work, api);
    assert.strictEqual(out.code, 1);
    assert.match(out.err, /server-v0\.1\.0 not released/);
    assert.deepStrictEqual(remoteTags(r.origin), []);
    const comments = api.calls.filter((c) => c.method === 'POST');
    assert.strictEqual(comments.length, 1);
    assert.match(JSON.parse(comments[0].body).body, /run \*\*Tests\*\* by hand/);
  } finally { api.close(); }
});

test('later pushes while still pending fail quietly (no second comment)', async () => {
  const r = repo({ extraCommit: true });
  const api = await fakeApi();
  try {
    const out = await run(r.work, api);
    assert.strictEqual(out.code, 1);
    assert.strictEqual(api.calls.filter((c) => c.method === 'POST').length, 0);
  } finally { api.close(); }
});

test('dry run: checks but neither tags nor comments', async () => {
  const r = repo();
  const ok = await fakeApi({ passed: ['prsha'] });
  try {
    const out = await run(r.work, ok, { RELEASE_GUARD_DRY_RUN: '1' });
    assert.strictEqual(out.code, 0, out.err);
    assert.match(out.out, /Dry run: would create and push server-v0\.1\.0/);
    assert.deepStrictEqual(remoteTags(r.origin), []);
  } finally { ok.close(); }
  const bad = await fakeApi();
  try {
    const out = await run(r.work, bad, { RELEASE_GUARD_DRY_RUN: '1' });
    assert.strictEqual(out.code, 1);
    assert.strictEqual(bad.calls.filter((c) => c.method === 'POST').length, 0);
  } finally { bad.close(); }
});

test('missing token is an error, not a silent release', async () => {
  const r = repo();
  const out = await run(r.work, null, { RELEASE_GUARD_TOKEN: '' });
  assert.strictEqual(out.code, 1);
  assert.match(out.err, /RELEASE_GUARD_TOKEN must be set/);
  assert.deepStrictEqual(remoteTags(r.origin), []);
});

test('a merge without a PR number checks main only', async () => {
  const r = repo({ subject: 'bump by hand' });
  const api = await fakeApi({ passed: [r.head] });
  try {
    const out = await run(r.work, api);
    assert.strictEqual(out.code, 0, out.err);
    assert.ok(!api.calls.some((c) => c.url.includes('/pulls/')));
  } finally { api.close(); }
});
