import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import vm from 'node:vm';

const here = dirname(fileURLToPath(import.meta.url));
const servicesAuthPath = join(
  here,
  '..',
  '..',
  'src',
  'main',
  'resources',
  'static',
  'modern-ui',
  'src',
  'services-auth.js',
);

function createMemoryStorage() {
  const map = new Map();
  return {
    getItem: (k) => (map.has(k) ? map.get(k) : null),
    setItem: (k, v) => { map.set(k, String(v)); },
    removeItem: (k) => { map.delete(k); },
  };
}

function loadRememberMeta() {
  const storage = createMemoryStorage();
  const sandbox = {
    window: null,
    globalThis: null,
    localStorage: storage,
    ociApi: { request: () => Promise.resolve({}) },
    ociContracts: { id: (v) => String(v || '') },
    URLSearchParams,
    Object,
    JSON,
    Date,
  };
  sandbox.window = sandbox;
  sandbox.globalThis = sandbox;
  vm.runInNewContext(readFileSync(servicesAuthPath, 'utf8'), sandbox);
  return { meta: sandbox.ociRememberMeta, storage };
}

test('maskUsername masks standard, short, and empty usernames cleanly', () => {
  const { meta } = loadRememberMeta();
  assert.equal(meta.maskUsername('admin'), 'a***n');
  assert.equal(meta.maskUsername('root_user'), 'r***r');
  assert.equal(meta.maskUsername('ab'), 'a***');
  assert.equal(meta.maskUsername('x'), 'x***');
  assert.equal(meta.maskUsername(''), 'a***n');
  assert.equal(meta.maskUsername('   '), 'a***n');
});

test('save/read/updateUsername/clear handle 30-day remember metadata and expiry eviction', () => {
  const { meta, storage } = loadRememberMeta();
  const baseTime = 1_700_000_000_000;

  assert.equal(meta.read(storage, baseTime), null);
  assert.equal(meta.readPreference(storage), false);

  const saved = meta.save('admin', true, storage, baseTime);
  assert.equal(saved.enabled, true);
  assert.equal(saved.username, 'admin');
  assert.equal(saved.expiresAt, baseTime + meta.TTL_MS);
  assert.equal(meta.readPreference(storage), true);

  const loaded = meta.read(storage, baseTime + 1000);
  assert.equal(loaded.username, 'admin');

  const updated = meta.updateUsername('superadmin', storage, baseTime + 2000);
  assert.equal(updated.username, 'superadmin');
  assert.equal(meta.read(storage, baseTime + 3000).username, 'superadmin');

  // 超过 30 天自动淘汰并清理存储键
  assert.equal(meta.read(storage, baseTime + meta.TTL_MS + 1), null);
  assert.equal(storage.getItem(meta.STORAGE_KEY), null);

  // 取消勾选记住登录时清除免登记录并更新偏好为 false
  meta.save('admin', true, storage, baseTime);
  meta.save('admin', false, storage, baseTime + 10);
  assert.equal(meta.read(storage, baseTime + 20), null);
  assert.equal(meta.readPreference(storage), false);

  // 主动 clear 清除免登记录但保留用户偏好设置
  meta.save('admin', true, storage, baseTime);
  meta.clear(storage);
  assert.equal(meta.read(storage, baseTime + 10), null);
  assert.equal(meta.readPreference(storage), true);
});

async function restoreWithFailure(status) {
  const source = readFileSync(join(here, '../../src/main/resources/static/modern-ui/src/app.jsx'), 'utf8');
  const start = source.indexOf("    let active = true;", source.indexOf("const hadRememberedMeta") - 150);
  const end = source.indexOf("\n  }, []);", start);
  const storage = createMemoryStorage();
  let remembered = true;
  const states = [];
  const handlers = {};
  const sandbox = {
    window: {
      ociRememberMeta: { read: () => remembered ? {} : null, clear: () => { remembered = false; } },
      ociApi: { request: async () => { const e = new Error('failed'); e.status = status; throw e; } },
      sessionStorage: storage,
      addEventListener: (name, fn) => { handlers[name] = fn; },
      removeEventListener() {},
    },
    restoreCancelledRef: { current: false }, splashVersion: '1.1.73',
    setAuthState: state => states.push(state), setRememberMeta() {},
    setRestoreLatencyMs() {}, setRestorePhase() {},
    Date, Promise, setTimeout: fn => { fn(); },
  };
  vm.runInNewContext('(function(){' + source.slice(start, end) + '})()', sandbox);
  await new Promise(resolve => setImmediate(resolve));
  return { remembered, flash: storage.getItem('ocip-restore-expired-flash'),
    unavailable: storage.getItem('ocip-restore-unreachable-flash'), states };
}

test('restore connection failure preserves remember metadata and reports unavailable', async () => {
  const r = await restoreWithFailure(0);
  assert.equal(r.remembered, true);
  assert.equal(r.flash, null);
  assert.equal(r.unavailable, '1');
  assert.deepEqual(r.states, ['anonymous']);
});

test('restore HTTP 401 clears remembered metadata and reports expired', async () => {
  const r = await restoreWithFailure(401);
  assert.equal(r.remembered, false);
  assert.equal(r.flash, '1');
  assert.equal(r.unavailable, null);
});

async function revokedDuringPrewarm() {
  const source = readFileSync(join(here, '../../src/main/resources/static/modern-ui/src/app.jsx'), 'utf8');
  const start = source.indexOf('    let active = true;');
  const end = source.indexOf('\n  }, []);', start);
  const pending = [], timers = [], states = [], handlers = {};
  const storage = createMemoryStorage();
  let remembered = true;
  const window = {
    ociRememberMeta: { read: () => remembered ? {} : null, clear: () => { remembered = false; }, updateUsername() {} },
    ociApi: { request: path => path === '/api/userInfo'
      ? Promise.resolve({ success: true, code: 200 })
      : new Promise(resolve => pending.push(() => resolve({ success: true, data: {}, lines: [] }))) },
    sessionStorage: storage,
    addEventListener: (name, fn) => { handlers[name] = fn; }, removeEventListener() {},
  };
  const context = { window, restoreCancelledRef: { current: false }, splashVersion: '1.1.73',
    setAuthState: state => states.push(state), setRememberMeta() {}, setRestoreLatencyMs() {}, setRestorePhase() {},
    Date, Promise, setTimeout: fn => { timers.push(fn); } };
  vm.runInNewContext('(function(){' + source.slice(start, end) + '})()', context);
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(pending.length, 4, 'real restoration effect started all prewarm requests');
  handlers['ocip:unauthorized']();
  pending.forEach(resolve => resolve());
  await new Promise(resolve => setImmediate(resolve));
  timers.forEach(fn => fn());
  await new Promise(resolve => setImmediate(resolve));
  return { states, cache: window.__ocipMonitorPrewarm, remembered };
}

test('prewarm 401 never restores authentication after returning to login', async () => {
  const r = await revokedDuringPrewarm();
  assert.equal(r.remembered, false);
  assert.ok(r.states.includes('anonymous'));
  assert.ok(!r.states.includes('authenticated'));
});

test('late prewarm results cannot publish a revoked session snapshot', async () => {
  const r = await revokedDuringPrewarm();
  assert.ok(!r.cache);
});
