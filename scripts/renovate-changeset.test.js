const { test } = require('node:test');
const assert = require('node:assert');
const { changeset } = require('./renovate-changeset.js');

test('an update of what ships gets a changeset for each package', () => {
  assert.strictEqual(changeset('renovate/foo-2.x', ['app/pubspec.lock']), '---\n"dispatch-app": patch\n---\n\nDependency update: foo 2.x.\n');
  assert.match(changeset('renovate/go-dependencies', ['server/go.mod', 'server/go.sum']), /^---\n"board-server": patch\n"agent-server": patch\n---\n/);
});

test('an update of anything else gets none', () => {
  assert.strictEqual(changeset('renovate/actions', ['.github/workflows/app.yml', 'package-lock.json', 'server/internal/x_test.go']), null);
});
