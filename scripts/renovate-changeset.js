#!/usr/bin/env node
// Renovate runs this after it updates a branch (postUpgradeTasks in
// renovate.json), with the updated files not yet committed:
//
//   node scripts/renovate-changeset.js <branch name>
//
// It writes a changeset, a patch for each package whose shipping code the
// update touched, so that the changeset check passes and the changelog says
// it. What ships matches .github/workflows/changeset-check.yml.
const { execFileSync } = require('child_process');
const fs = require('fs');
const path = require('path');

const APP = /^app\/(lib|packages|android|ios|macos|pubspec\.(yaml|lock)$)/;
const TEST = /^app\/packages\/[^/]+\/test\/|_test\.go$/;

function packagesFor(files) {
  const shipped = files.filter((f) => !TEST.test(f));
  const packages = [];
  if (shipped.some((f) => APP.test(f))) packages.push('dispatch-app');
  // Go's modules are shared by both servers.
  if (shipped.some((f) => /^server\/(cmd|internal)\/|^server\/go\.(mod|sum)$/.test(f))) packages.push('board-server', 'agent-server');
  return packages;
}

// "renovate/go-toolchain" -> "go-toolchain", "renovate/foo-2.x" -> "foo 2.x".
const describe = (branch) => branch.replace(/^renovate\//, '').replace(/-(v?\d+(\.\w+)*)$/, ' $1');

function changeset(branch, files) {
  const packages = packagesFor(files);
  if (packages.length === 0) return null;
  return `---\n${packages.map((p) => `"${p}": patch\n`).join('')}---\n\nDependency update: ${describe(branch)}.\n`;
}

if (require.main === module) {
  const branch = process.argv[2];
  if (!branch) throw new Error('usage: renovate-changeset.js <branch name>');
  const root = path.resolve(__dirname, '..');
  const changed = execFileSync('git', ['status', '--porcelain', '--untracked-files=all'], { cwd: root, encoding: 'utf8' })
    .split('\n').filter(Boolean).map((l) => l.slice(3).split(' -> ').pop());
  const body = changeset(branch, changed);
  if (body) fs.writeFileSync(path.join(root, '.changeset', `${branch.replace(/[^\w.-]+/g, '-')}.md`), body);
}

module.exports = { changeset };
