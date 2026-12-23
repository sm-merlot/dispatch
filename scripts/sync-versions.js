#!/usr/bin/env node
// Runs after `changeset version`. Copies each package's version into the
// files its own toolchain reads. The server needs nothing: CI passes the
// version in at build time.
const fs = require('fs');
const path = require('path');

const root = path.resolve(__dirname, '..');

const app = path.join(root, 'app');
const pubspecPath = path.join(app, 'pubspec.yaml');
if (fs.existsSync(pubspecPath)) {
  const { version } = require(path.join(app, 'package.json'));
  const pubspec = fs.readFileSync(pubspecPath, 'utf8');
  // No build number: CI passes --build-number per build, as in Stitches.
  fs.writeFileSync(pubspecPath, pubspec.replace(/^version:.*$/m, `version: ${version}`));
  console.log(`app/pubspec.yaml updated to ${version}`);
}
