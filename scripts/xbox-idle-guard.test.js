// SPDX-License-Identifier: AGPL-3.0-only
// Windows Xbox oynatıcısının (windows/xbox-bridge/player.html) boşta koruması (#1826): hangi anlarda kumanda dokunuşu
// gider. Ortak deneme dosyası core/Tests/CouchSubsCoreTests/Fixtures/xbox-idle-guard.json (Mac/iPhone
// XboxIdleGuardTests, Android XboxIdleGuardTest aynı dosyayı okur). node --test scripts/xbox-idle-guard.test.js
'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const root = path.join(__dirname, '..');
const html = fs.readFileSync(path.join(root, 'windows', 'xbox-bridge', 'player.html'), 'utf8');
const fixture = JSON.parse(fs.readFileSync(path.join(root, 'core', 'Tests', 'CouchSubsCoreTests', 'Fixtures', 'xbox-idle-guard.json'), 'utf8'));

function loadGuard() {
  const start = html.indexOf('// xbox-idle-guard başı');
  const end = html.indexOf('// xbox-idle-guard sonu');
  assert.ok(start >= 0 && end > start, 'player.html içinde xbox-idle-guard bloğu yok');
  const context = vm.createContext({});
  vm.runInContext(html.slice(start, end) + '\nthis.makeIdleGuard = makeIdleGuard;', context);
  return context.makeIdleGuard;
}

test('boşta koruması ortak deneme dosyasıyla aynı anlarda dokunuş gönderir', () => {
  const makeIdleGuard = loadGuard();
  assert.ok(fixture.cases.length > 0);
  for (const item of fixture.cases) {
    const guard = makeIdleGuard();
    const pulses = [];
    for (const event of item.events) {
      let pulse = false;
      if ('start' in event) guard.start(event.at);
      else if ('tick' in event) pulse = guard.tick(event.at);
      else if ('warning' in event) pulse = guard.warning(event.at, event.warning);
      else if ('focused' in event) pulse = guard.focus(event.focused, event.at);
      if (pulse) pulses.push(event.at);
    }
    assert.deepEqual(pulses, item.pulses, item.name);
  }
});
