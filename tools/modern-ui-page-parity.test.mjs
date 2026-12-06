import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import test from 'node:test';

import { buildPageParity } from './modern-ui-page-parity.mjs';

const root = resolve(fileURLToPath(new URL('../', import.meta.url)));

async function loadText(path) { return readFile(resolve(root, path), 'utf8'); }
async function loadJson(path) { return JSON.parse(await loadText(path)); }

test('navigation brand and account avatar follow the approved identity design', async () => {
  const layout = await loadText('oci-server/src/main/resources/static/modern-ui/src/layout.jsx');
  assert.match(layout, /function\s+PoolBrandMark\s*\(/);
  assert.match(layout, /function\s+getUserAvatarLabel\s*\(/);
  assert.match(layout, /function\s+UserAvatar\s*\(/);
  assert.match(layout, /userName\s*\|\|\s*(?:'用户'|tr\('layout\.1fd02a'\))/);
  assert.doesNotMatch(layout, />AD<\/div>/);
  assert.match(layout, /marginTop:\s*5/);
});

test('proxy management entries use distinct collapsed-sidebar icons', async () => {
  const layout = await loadText('oci-server/src/main/resources/static/modern-ui/src/layout.jsx');
  assert.match(layout, /\{ id:\s*'proxyKeyConfig',[^\n]+icon:\s*'key' \}/);
  assert.match(layout, /\{ id:\s*'cfManage',[^\n]+icon:\s*'cloud' \}/);
  assert.match(layout, /\{ id:\s*'eoManage',[^\n]+icon:\s*'network' \}/);
});

test('contract manifest has zero manual-review business requests', async () => {
  const manifest = await loadJson('docs/modern-ui-contract-manifest.json');
  const pageBaseline = manifest.contracts
    .filter(c => c.file.endsWith('/app.jsx') || c.file.includes('/page-')).length;
  assert.ok(manifest.modernRequestCount > 0, 'page-entry baseline must be non-empty');
  assert.equal(manifest.modernRequestCount, pageBaseline,
    'page-entry baseline must match the generated contracts');
  const manual = manifest.contracts.filter(c => c.status === 'manual-review');
  assert.deepEqual(manual.map(c => `${c.method} ${c.path}`), []);
});

test('computed page parity rows have zero manual-review status', async () => {
  const parity = await buildPageParity(root);
  assert.ok(parity.pageRows.length > 0, 'page parity rows must be non-empty');
  const unresolved = parity.pageRows.filter(row => row.status === 'manual-review');
  assert.deepEqual(unresolved.map(row => row.modernPageId), []);
});

test('tenant detail API import action opens the shared real import modal', async () => {
  const page = await loadText('oci-server/src/main/resources/static/modern-ui/src/page-tenant-detail.jsx');
  assert.match(page, /const\s+apiImport\s*=\s*useApiImportModal\(\);/);
  assert.match(page, /<Button[^>]*onClick=\{apiImport\}[^>]*>(?:API 导入|\{tr\('tenants\.action\.apiImport'\)\})<\/Button>/);
});

test('notification settings do not render generated or fixture credentials before backend load', async () => {
  const page = await loadText('oci-server/src/main/resources/static/modern-ui/src/page-tools.jsx');
  assert.doesNotMatch(page, /wht_\s*\+\s*Math\.random/);
  assert.doesNotMatch(page, /8123:AAExxx|开机提醒群|open\.feishu\.cn\/open-apis\/bot\/v2\/hook\/xxxx/);
});

test('memo page uses MemoController CRUD and no seeded notes', async () => {
  const page = await loadText('oci-server/src/main/resources/static/modern-ui/src/page-tools.jsx');
  assert.doesNotMatch(page, /const\s+MEMO_SEED\s*=\s*\[/);
  assert.match(page, /ociServices\.memo\.list\(\)/);
  assert.match(page, /ociServices\.memo\.(?:update|remove)\(/);
  assert.doesNotMatch(page, /setNotes\(MEMO_SEED\)/);
  const manifest = await loadJson('docs/modern-ui-contract-manifest.json');
  const memoContracts = manifest.contracts.filter(c => c.path.startsWith('/api/memos'));
  assert.deepEqual(memoContracts.map(c => c.method).sort(), ['DELETE', 'GET', 'POST', 'PUT']);
});

test('migration and MFA pages do not report mock business success', async () => {
  const tools = await loadText('oci-server/src/main/resources/static/modern-ui/src/page-tools.jsx');
  assert.doesNotMatch(tools, /数据快照：?14 租户|开始导入[^\n]*mock|mfa-vault-[^\n]*mock/);
  assert.doesNotMatch(tools, /const\s+MFA_SEED\s*=|setKeys\(MFA_SEED\)/);
  assert.match(tools, /ociServices\.migration\.exportEncrypted/);
});

test('AI chat uses real backend services instead of mock timeout responses', async () => {
  const page = await loadText('oci-server/src/main/resources/static/modern-ui/src/page-misc.jsx');
  assert.doesNotMatch(page, /这是一个 mock 响应|Mock 响应|setTimeout\(\(\)\s*=>\s*\{[\s\S]*messages\.push/);
  assert.match(page, /ociServices\.ai\.configs\(/);
});

test('migration export handler keeps async request outside modal configuration', async () => {
  const page = await loadText('oci-server/src/main/resources/static/modern-ui/src/page-tools.jsx');
  assert.doesNotMatch(page, /shell\.openModal\(\{\s*try\s*\{/);
  assert.match(page, /const\s+generateBackup\s*=\s*async\s*\(\)\s*=>\s*\{[\s\S]*ociServices\.migration\.exportEncrypted/);
});

test('proxy and token pages do not render fixture credentials or random business results', async () => {
  const proxy = await loadText('oci-server/src/main/resources/static/modern-ui/src/page-proxy.jsx');
  const actions = await loadText('oci-server/src/main/resources/static/modern-ui/src/misc-actions.jsx');
  assert.doesNotMatch(proxy, /PROXIES/);
  assert.doesNotMatch(proxy, /ocip_pat_1a2b3c/);
  assert.doesNotMatch(actions, /Math\.random\(\)/);
});

test('notification popovers use SystemMessageController instead of seeded history', async () => {
  const actions = await loadText('oci-server/src/main/resources/static/modern-ui/src/misc-actions.jsx');
  assert.doesNotMatch(actions, /NOTIF_HISTORY|grab-worker-3|traffic-alert|autonomous DB/i);
  assert.match(actions, /ociServices\.notify\.list/);
  assert.match(actions, /ociServices\.notify\.readAll/);
  assert.match(actions, /ociServices\.notify\.get/);
});

test('object storage lists bucket objects via real storage service endpoint', async () => {
  const page = await loadText('oci-server/src/main/resources/static/modern-ui/src/page-misc.jsx');
  assert.match(page, /ociServices\.storage\.objects\(/);
});
