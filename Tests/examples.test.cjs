const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

function run(name, input) {
  const pkg = JSON.parse(fs.readFileSync(path.join(__dirname, '..', 'examples', name + '.exteraplugin.json'), 'utf8'));
  assert.equal(pkg.apiVersion, 1);
  assert.deepEqual(pkg.permissions, ['messages.transformOutgoingText']);
  const context = vm.createContext({ input });
  return vm.runInContext(`"use strict"; (${pkg.source})(input)`, context, { timeout: 100 });
}
test('uppercase preserves Unicode text', () => assert.equal(run('uppercase', 'Привет 🌍'), 'ПРИВЕТ 🌍'));
test('guard cancels marked drafts and passes regular messages', () => {
  assert.equal(run('guard', '[DRAFT] hello'), null);
  assert.equal(run('guard', 'hello'), 'hello');
});
test('trim cancels whitespace-only input', () => {
  assert.equal(run('trim', '  hi\n'), 'hi');
  assert.equal(run('trim', '\t\n'), null);
});
