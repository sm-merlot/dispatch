#!/usr/bin/env node
// Tags every package whose current version has no tag yet, e.g. server-v0.1.0.
// Idempotent: run on every push to main, it only acts after a version PR merges.
// Reports each tag to changesets/action through the CHANGESETS_OUTPUT file it
// passes in (one JSON event per line). v2 reads only that, not the log, to set
// published/publishedPackages and create the GitHub releases.
//
// Before tagging, it checks that the full test suite (test.yml, started by
// hand: /release or /release-tests) passed on the version PR's final commit,
// or on main itself. PRs only run the suites their files touch, and the
// version PR gets no CI of its own, so this is where a release is held to the
// whole suite. Ported from D'habitude (itself from Stitches' create-tag.js).
//
// Env: GITHUB_REPOSITORY, RELEASE_GUARD_TOKEN (GITHUB_TOKEN is enough),
// GITHUB_API_URL (optional), RELEASE_GUARD_DRY_RUN=1 to log instead of acting.
const { execFileSync } = require('child_process');
const fs = require('fs');
const path = require('path');

const PACKAGES = {
  'board-server': { dir: 'server', prefix: 'server' },
  'agent-server': { dir: 'server/cmd/agent-server', prefix: 'agent-server' },
  'dispatch-app': { dir: 'app', prefix: 'app' },
};

const git = (root, ...args) => execFileSync('git', args, { cwd: root }).toString().trim();

/// Packages whose version has no tag yet. 0.0.0 means never released.
function pendingTags(root) {
  const existing = new Set(git(root, 'tag').split('\n'));
  const out = [];
  for (const [name, { dir, prefix }] of Object.entries(PACKAGES)) {
    const manifest = path.join(root, dir, 'package.json');
    if (!fs.existsSync(manifest)) continue;
    const { version } = JSON.parse(fs.readFileSync(manifest, 'utf8'));
    if (version === '0.0.0') continue;
    const tag = `${prefix}-v${version}`;
    if (existing.has(tag)) {
      console.log(`${tag} already exists`);
      continue;
    }
    out.push({ name, version, tag });
  }
  return out;
}

async function guard(root, env, pending) {
  const api = env.GITHUB_API_URL || 'https://api.github.com';
  const repo = env.GITHUB_REPOSITORY;
  const token = env.RELEASE_GUARD_TOKEN;
  if (!repo || !token) {
    throw new Error('GITHUB_REPOSITORY and RELEASE_GUARD_TOKEN must be set to check the release tests');
  }
  const gh = async (pathAndQuery, init = {}) => {
    const res = await fetch(`${api}${pathAndQuery}`, {
      ...init,
      headers: { authorization: `Bearer ${token}`, accept: 'application/vnd.github+json', ...(init.headers || {}) },
    });
    if (!res.ok) throw new Error(`${init.method || 'GET'} ${pathAndQuery}: ${res.status} ${await res.text()}`);
    return res.status === 204 ? null : res.json();
  };

  // The version PR merge that set these versions: "chore: version packages (#12)".
  const manifests = Object.values(PACKAGES).map((p) => `${p.dir}/package.json`).filter((f) => fs.existsSync(path.join(root, f)));
  const subject = git(root, 'log', '-1', '--format=%s', '--', ...manifests);
  const pr = /\(#(\d+)\)\s*$/.exec(subject)?.[1];
  const shas = [git(root, 'rev-parse', 'HEAD')];
  if (pr) shas.unshift((await gh(`/repos/${repo}/pulls/${pr}`)).head.sha);

  for (const sha of shas) {
    const { workflow_runs: runs } = await gh(
      `/repos/${repo}/actions/workflows/test.yml/runs?head_sha=${sha}&event=workflow_dispatch&status=success&per_page=5`);
    if (runs.length > 0) {
      console.log(`Full test run passed on ${sha.slice(0, 8)}: ${runs[0].html_url}`);
      return true;
    }
  }

  const tags = pending.map((p) => p.tag).join(', ');
  const message = [
    `**${tags} not released:** no passing full test run on this PR's last commit.`,
    '',
    'PRs only run the suites their files touch, so a release needs the whole suite once.',
    '',
    'To release: run **Tests** by hand on `main` (Actions → Tests → Run workflow), then re-run **Release** once it passes.',
  ].join('\n');
  // Comment once, on the push that merged the version PR. Later pushes run
  // this too while the tags are pending, and fail the same way, quietly.
  const headSubject = git(root, 'log', '-1', '--format=%s', 'HEAD');
  if (pr && headSubject === subject && env.RELEASE_GUARD_DRY_RUN !== '1') {
    await gh(`/repos/${repo}/issues/${pr}/comments`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ body: message }),
    });
  }
  console.error(message);
  return false;
}

async function main(root = path.resolve(__dirname, '..'), env = process.env) {
  const pending = pendingTags(root);
  if (pending.length === 0) return 0;
  if (!(await guard(root, env, pending))) return 1;
  for (const { name, version, tag } of pending) {
    if (env.RELEASE_GUARD_DRY_RUN === '1') {
      console.log(`Dry run: would create and push ${tag}`);
      continue;
    }
    git(root, 'tag', tag);
    git(root, 'push', 'origin', tag);
    console.log(`New tag: ${name}@${version}`);
    if (env.CHANGESETS_OUTPUT) {
      fs.appendFileSync(env.CHANGESETS_OUTPUT, `${JSON.stringify({ type: 'git-tag', tag, packageName: name })}\n`);
    }
  }
  return 0;
}

module.exports = { main, pendingTags };

if (require.main === module) {
  main().then((code) => process.exit(code), (e) => {
    console.error(e);
    process.exit(1);
  });
}
