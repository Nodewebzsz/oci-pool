import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';
import { pathToFileURL } from 'node:url';
import vm from 'node:vm';

/** 加载 esbuild，在无本地 node_modules 的隔离 git worktree 中回退至预设缓存目录 */
async function loadEsbuild() {
  try {
    return await import('esbuild');
  } catch (error) {
    if (error?.code !== 'ERR_MODULE_NOT_FOUND') throw error;
    const fallbackPath = process.env.ESBUILD_MODULE_PATH
      || '/tmp/oci-eval-esbuild/node_modules/esbuild/lib/main.js';
    return await import(pathToFileURL(fallbackPath).href);
  }
}

const { transform } = await loadEsbuild();

const uiRoot = new URL('../../src/main/resources/static/modern-ui/', import.meta.url);
const tenant = { id: '42', name: 'fixture', region: 'us-ashburn-1', cloudType: 1 };
const componentNames = [
  'Badge', 'Button', 'CopyButton', 'CustomDropdown', 'EmptyState', 'ErrorBanner', 'FormRow', 'Icon',
  'IconButton', 'KPICard', 'NumberInput', 'PageHead', 'PageHeader', 'Pill', 'RegionBadge', 'RowActionMenu',
  'SearchInput', 'Segmented', 'Spinner', 'StatusDot', 'TextInput', 'Toggle', 'Tooltip', 'StatCard',
];

async function fixture(source, responses = {}) {
  const requests = [];
  const fetch = async (path, options) => {
    const url = new URL(path, 'http://fixture.test');
    const method = options?.method || 'GET';
    const body = options?.body && typeof options.body === 'string' ? JSON.parse(options.body) : undefined;
    const entry = { path: url.pathname, query: url.searchParams, method, body };
    requests.push(entry);
    const response = responses[url.pathname];
    return new Response(JSON.stringify(typeof response === 'function' ? response(entry) : response ?? {}));
  };
  const shell = {
    showToast() {}, closeModal() {}, closeDrawer() {},
    openModal(view) { this.view = view; }, openDrawer(view) { this.view = view; },
    confirm: async () => true, openConfirm(view) { this.confirmation = view; },
  };
  const tr = key => key;
  const hooks = [];
  const effects = [];
  let cursor = 0, needsRender = false, tree;
  function useState(initial) {
    const i = cursor++;
    if (!(i in hooks)) hooks[i] = typeof initial === 'function' ? initial() : initial;
    return [hooks[i], value => {
      const next = typeof value === 'function' ? value(hooks[i]) : value;
      if (!Object.is(next, hooks[i])) {
        hooks[i] = next;
        needsRender = true;
      }
    }];
  }
  function useMemo(factory, deps) {
    const i = cursor++;
    const current = hooks[i];
    if (!current || !deps || deps.some((dep, j) => !Object.is(dep, current.deps[j]))) {
      hooks[i] = { deps, value: factory() };
    }
    return hooks[i].value;
  }
  const React = {
    createElement: (type, props, ...children) => ({ type, props: props || {}, children }),
    Fragment: 'fragment',
    useState, useMemo, useContext: () => ({ lang: 'zh' }),
    useRef: value => useMemo(() => ({ current: value }), []),
    useCallback: (fn, deps) => useMemo(() => fn, deps),
    useEffect: (effect, deps) => useMemo(() => {
      let cleanup;
      effects.push(() => { cleanup = effect(); });
      return () => cleanup?.();
    }, deps),
  };
  const context = vm.createContext({
    React, URLSearchParams, fetch, console, setTimeout, clearTimeout,
    useShell: () => shell, useT: () => ({ t: tr, lang: 'zh' }), tr,
    LangContext: {}, REGIONS: [], regionSimpleName: region => region,
    CustomEvent: class {}, dispatchEvent() {},
    getTenantLabel: t => t.name, getTenantDbId: t => t.id, getTenantName: t => t.name, getTenantRegion: t => t.region,
    maskedTenantLabel: (_shell, t) => t.name,
    document: { body: { style: {} }, addEventListener() {}, removeEventListener() {} },
    ociRouter: { read: () => ({ query: { tenantId: tenant.id } }) },
    addEventListener() {}, removeEventListener() {},
    ...Object.fromEntries(componentNames.map(name => [name, name])),
  });
  context.window = context;
  async function load(name, extension) {
    const built = process.env.OCI_CACHE_TEST_DIST === '1' && extension === 'jsx';
    const file = built ? `dist/src/${name}.js` : `src/${name}.${extension}`;
    const raw = await readFile(new URL(file, uiRoot), 'utf8');
    const code = !built && extension === 'jsx' ? (await transform(raw, { loader: 'jsx' })).code : raw;
    vm.runInContext(code, context, { filename: file });
  }
  await load('api', 'jsx');
  for (const name of ['contracts', 'services-tenant', 'services-instance', 'services-ai', 'services-network', 'services-block-storage', 'services-registry', 'services-storage']) {
    await load(name, 'js');
  }
  if (source === 'page-misc') await load('page-tools', 'jsx');
  await load(source, 'jsx');
  let render;
  async function renderPage(name, props = {}, ...args) {
    const component = vm.runInContext(name, context);
    render = () => component(props, ...args);
    needsRender = true;
    await settle();
  }
  async function settle() {
    for (let pass = 0; pass < 20; pass++) {
      if (needsRender && render) {
        cursor = 0;
        needsRender = false;
        tree = render();
        for (const effect of effects.splice(0)) effect();
      }
      await new Promise(resolve => setImmediate(resolve));
      if (!needsRender || !render) return;
    }
    assert.fail('Fixture did not settle');
  }
  function find(predicate, root = tree || [shell.view?.body, shell.view?.footer]) {
    const items = [root];
    while (items.length) {
      const node = items.shift();
      if (Array.isArray(node)) items.unshift(...node);
      else if (node && typeof node === 'object') {
        if (predicate(node)) return node;
        items.unshift(...node.children, node.props.actions);
      }
    }
    assert.fail('Expected control is missing');
  }
  async function act(predicate, event = {}, root) {
    const control = find(predicate, root);
    await control.props.onClick(event);
    await settle();
  }
  function open(name, ...args) {
    vm.runInContext(name, context)(...args);
    return settle();
  }
  function modal() {
    return [shell.view?.body, shell.view?.footer];
  }
  return { act, find, open, modal, renderPage, settle, requests, shell, context, reads: path => requests.filter(r => r.path === path) };
}

const button = (icon, label) => node => node.type === 'Button' && node.props.icon === icon
  && (!label || node.children.includes(label));
const assertQueryRefresh = (entry, expected) => {
  assert.ok(entry, 'Expected a request to be sent');
  assert.equal(entry.query.get('refresh'), expected ? 'true' : null, entry.path);
};

test('network and block storage toolbar refresh sends refresh only for the button click', async () => {
  for (const [source, page, endpoint] of [
    ['page-network', 'NetworkPage', '/api/oci/network/overview'],
    ['page-block-storage', 'BlockStoragePage', '/api/oci/block-storage/overview'],
  ]) {
    const ui = await fixture(source, { '/tenants/listParentTenants': [tenant], [endpoint]: { success: true, data: {} } });
    await ui.renderPage(page);
    assertQueryRefresh(ui.reads(endpoint)[0], false);
    await ui.act(button('refresh-cw'));
    assertQueryRefresh(ui.reads(endpoint)[1], true);
  }
});

test('cost toolbar refresh sends a JSON boolean while the date query stays ordinary', async () => {
  const endpoint = '/cost/query';
  const ui = await fixture('page-tenant-cost', { [endpoint]: { data: [] } });
  await ui.renderPage('TenantCostPage', { ctx: { tenantId: tenant.id } });
  assert.equal(ui.reads(endpoint)[0].body.refresh, undefined);
  await ui.act(button('refresh-cw'));
  assert.equal(ui.reads(endpoint)[1].body.refresh, true);
  await ui.act(button('search', '查询'));
  assert.equal(ui.reads(endpoint)[2].body.refresh, undefined);
});

test('system AI model service keeps the normal URL and sends a query flag for manual refresh', async () => {
  const endpoint = '/system/ai/modelsByTenant';
  const ui = await fixture('page-tools');
  await ui.context.ociServices.ai.modelsByTenant({ tenantId: tenant.id });
  await ui.context.ociServices.ai.modelsByTenant({ tenantId: tenant.id, refresh: true });
  assertQueryRefresh(ui.reads(endpoint)[0], false);
  assertQueryRefresh(ui.reads(endpoint)[1], true);
});

test('quota search and paging are ordinary reads and toolbar refresh refreshes both resources', async () => {
  const endpoint = '/tenants/quota';
  const summary = '/tenants/quota/always-free-summary';
  const ui = await fixture('page-tenant-quota', {
    [endpoint]: { items: [{ name: 'compute' }], page: 0, hasNextPage: true, region: tenant.region },
    [summary]: { status: 'ok' },
  });
  await ui.renderPage('TenantQuotaPage', { ctx: { tenantId: tenant.id } });
  await ui.act(button('search', '查询'));
  assertQueryRefresh(ui.reads(endpoint).at(-1), false);
  assertQueryRefresh(ui.reads(summary).at(-1), false);
  await ui.act(button('chevron-right', '下一页'));
  assert.equal(ui.reads(endpoint).at(-1).query.get('page'), '1');
  assertQueryRefresh(ui.reads(endpoint).at(-1), false);
  assert.equal(ui.reads(summary).length, 1);
  await ui.act(button('refresh-cw'));
  assertQueryRefresh(ui.reads(endpoint).at(-1), true);
  assertQueryRefresh(ui.reads(summary).at(-1), true);
});

test('opening quota loads the selected region’s first Compute page once', async () => {
  const endpoint = '/tenants/quota';
  const summary = '/tenants/quota/always-free-summary';
  const region = { id: '43', tenancyName: 'fixture region', region: tenant.region };
  const ui = await fixture('page-tenant-quota', {
    '/tenants/listRegions': [region],
    [endpoint]: { items: [{ name: 'compute' }], page: 0, region: region.region },
    [summary]: { status: 'ok' },
  });

  await ui.renderPage('TenantQuotaPage', { ctx: { tenantId: tenant.id } });

  assert.deepEqual(ui.reads(endpoint).map(({ query }) => Object.fromEntries(query)), [
    { tenantId: region.id, serviceName: 'compute', page: '0', pageSize: '20' },
  ]);
  assert.deepEqual(ui.reads(summary).map(({ query }) => Object.fromEntries(query)), [
    { tenantId: region.id },
  ]);
});

test('container registry overview refreshes the selected image list and image refresh targets only that list', async () => {
  const overview = '/api/oci/container-registry/overview';
  const images = '/api/oci/container-registry/images';
  const repo = { id: 'repo-1', displayName: 'fixture/repo', namespace: 'fixture' };
  const update = '/api/oci/container-registry/repository/update';
  const ui = await fixture('page-registry', {
    '/tenants/listParentTenants': [tenant],
    [overview]: { success: true, data: { repositories: [repo] } },
    [images]: { success: true, data: { items: [] } },
    [update]: { success: true },
  });
  await ui.renderPage('RegistryPage');
  assertQueryRefresh(ui.reads(overview).at(-1), false);
  assertQueryRefresh(ui.reads(images).at(-1), false);
  await ui.act(node => button('refresh-cw', 'common.refresh')(node) && node.props.size === 'sm');
  assertQueryRefresh(ui.reads(overview).at(-1), true);
  assertQueryRefresh(ui.reads(images).at(-1), true);
  assert.equal(ui.reads(images).at(-1).query.get('repositoryId'), repo.id);
  await ui.act(node => button('refresh-cw', 'common.refresh')(node) && node.props.size === 'xs');
  assert.equal(ui.reads(overview).length, 2);
  assertQueryRefresh(ui.reads(images)[2], true);
  await ui.act(button('globe', 'reg.makePublic'));
  assert.deepEqual(ui.reads(update)[0].body, { tenantId: tenant.id, repositoryId: repo.id, isPublic: true });
  assertQueryRefresh(ui.reads(overview)[2], false);
  assertQueryRefresh(ui.reads(images)[3], false);
});

test('object storage toolbar refresh forces a fresh bucket-list request', async () => {
  const endpoint = '/oci/storage/buckets';
  const remove = '/oci/storage/bucket/delete';
  const bucket = { name: 'fixture-bucket', namespace: 'fixture' };
  let deleted = false;
  const ui = await fixture('page-misc', {
    '/tenants/listParentTenants': [tenant],
    [endpoint]: () => ({ success: true, data: { items: deleted ? [] : [bucket] } }),
    [remove]: () => { deleted = true; return { success: true }; },
  });
  await ui.renderPage('ObjectPage');
  const tenantControl = ui.find(node => node.type === 'CustomDropdown' && node.children.flat().some(option => option?.props?.value === tenant.id));
  tenantControl.props.onChange(tenant.id);
  await ui.settle();
  assertQueryRefresh(ui.reads(endpoint)[0], false);
  await ui.act(button('refresh-cw'));
  assertQueryRefresh(ui.reads(endpoint)[1], true);
  await ui.act(node => node.type === 'button' && node.props.title === 'obj.deleteBucketBtn', { stopPropagation() {} });
  await ui.shell.confirmation.onConfirm();
  await ui.settle();
  assert.deepEqual(ui.reads(remove)[0].body, { tenantId: tenant.id, namespace: bucket.namespace, bucketName: bucket.name });
  assertQueryRefresh(ui.reads(endpoint)[2], false);
});

test('available AI model refresh sends a fresh model request from the settings modal', async () => {
  const endpoint = '/system/ai/modelsByTenant';
  const ui = await fixture('page-tools', {
    '/system/ai/tenants': [tenant],
    '/system/telegramAiConfigs': [],
    [endpoint]: [],
  });
  await ui.renderPage('AiConfigModalBody');
  assertQueryRefresh(ui.reads(endpoint)[0], false);
  await ui.act(button('refresh-cw', 'common.refresh'));
  assertQueryRefresh(ui.reads(endpoint)[1], true);
});

test('image refresh keeps tenant and shape type in the JSON request and adds refresh true', async () => {
  const endpoint = '/tenants/querySystemImages';
  const ui = await fixture('page-tenant-boot-create', {
    '/tenants/listRegions': [tenant],
    [endpoint]: { success: true, data: [] },
  });
  await ui.renderPage('TenantBootCreatePage', { ctx: { tenantId: tenant.id }, navigate() {} });
  const initial = ui.reads(endpoint)[0];
  assert.deepEqual(initial.body, { tenantId: tenant.id, shapeType: 'ARM' });
  await ui.act(button('refresh-cw', '刷新镜像'));
  assert.deepEqual(ui.reads(endpoint).at(-1).body, { ...initial.body, refresh: true });
});

test('VCN detail opens normally, refreshes explicitly and rereads normally after removing a subnet', async () => {
  const overview = '/api/oci/network/overview';
  const detail = '/api/oci/network/vcn-detail';
  const remove = '/api/oci/network/subnet/delete';
  const vcn = { id: 'vcn-1', compartmentId: 'comp-1', displayName: 'fixture VCN' };
  const subnet = { id: 'subnet-1', displayName: 'fixture subnet' };
  let deleted = false;
  const ui = await fixture('page-network', {
    '/tenants/listParentTenants': [tenant],
    [overview]: { success: true, data: { vcns: [vcn] } },
    [detail]: () => ({ success: true, data: { subnets: deleted ? [] : [subnet] } }),
    [remove]: () => { deleted = true; return { success: true }; },
  });
  await ui.renderPage('NetworkPage');
  await ui.act(button(undefined, 'net.manageBtn'));
  assertQueryRefresh(ui.reads(detail)[0], false);
  await ui.act(button('refresh-cw', 'net.refresh'));
  assertQueryRefresh(ui.reads(detail)[1], true);
  await ui.act(button(undefined, 'net.deleteBtn'));
  assert.deepEqual(ui.reads(remove)[0].body, { tenantId: tenant.id, subnetId: subnet.id });
  assertQueryRefresh(ui.reads(detail)[2], false);
});

test('block storage rereads its overview ordinarily after deleting a volume', async () => {
  const overview = '/api/oci/block-storage/overview';
  const remove = '/api/oci/block-storage/volume/delete';
  const volume = { id: 'vol-1', displayName: 'fixture volume' };
  let deleted = false;
  const ui = await fixture('page-block-storage', {
    '/tenants/listParentTenants': [tenant],
    [overview]: () => ({ success: true, data: { blockVolumes: deleted ? [] : [volume] } }),
    [remove]: () => { deleted = true; return { success: true }; },
  });
  await ui.renderPage('BlockStoragePage');
  await ui.act(button(undefined, 'bs.deleteBtn'));
  assert.deepEqual(ui.reads(remove)[0].body, { tenantId: tenant.id, volumeId: volume.id });
  assertQueryRefresh(ui.reads(overview)[1], false);
});

test('region subscription drawer reloads both lists normally after successful subscription', async () => {
  const subscribed = '/tenants/subscribed-regions-data';
  const unsubscribed = '/tenants/unsubscribed-regions';
  const subscribe = '/tenants/subscribe-regions';
  const key = 'us-phoenix-1';
  let accepted = false;
  const ui = await fixture('tenant-actions', {
    [subscribed]: () => accepted ? [{ regionKey: key, status: 'READY' }] : [],
    [unsubscribed]: () => accepted ? [] : [{ key }],
    [subscribe]: () => { accepted = true; return { success: true }; },
  });
  await ui.open('useRegionSubscribeModal()', tenant);
  assertQueryRefresh(ui.reads(subscribed)[0], false);
  assertQueryRefresh(ui.reads(unsubscribed)[0], false);
  await ui.act(node => node.type === 'Button' && node.children.includes('刷新'));
  assertQueryRefresh(ui.reads(subscribed)[1], true);
  assertQueryRefresh(ui.reads(unsubscribed)[1], true);
  await ui.act(node => node.type === 'button' && node.props.key === 'unsubscribed');
  await ui.act(node => node.type === 'button' && node.children.includes('+ 订阅'), { stopPropagation() {} });
  assert.deepEqual(ui.reads(subscribe)[0].body, { tenantId: tenant.id, regionKeys: [key] });
  assertQueryRefresh(ui.reads(subscribed)[2], false);
  assertQueryRefresh(ui.reads(unsubscribed)[2], false);
});

test('IAM users and password policy send refresh only for the corresponding buttons', async () => {
  const users = '/tenants/oracle-users';
  const policy = '/tenants/oracle-users/getPasspolicy';
  const save = '/tenants/oracle-users/password-policy';
  const ui = await fixture('tenant-actions', {
    [users]: [],
    [policy]: { success: true, data: [] },
    [save]: { success: true },
  });
  await ui.open('useUserManageModal()', tenant);
  assertQueryRefresh(ui.reads(users)[0], false);
  await ui.act(button('refresh-cw'));
  assertQueryRefresh(ui.reads(users)[1], true);
  await ui.act(button('key', 'tenant.e081de'));
  assert.deepEqual(ui.reads(policy)[0].body, { tenantId: tenant.id });
  await ui.act(button('refresh-cw', 'common.refresh'));
  assert.deepEqual(ui.reads(policy)[1].body, { tenantId: tenant.id, refresh: true });
  await ui.act(button('save', '保存策略'));
  assert.equal(ui.reads(save).length, 1);
  assert.deepEqual(ui.reads(policy)[2].body, { tenantId: tenant.id });
});

test('VNIC uses the dedicated manual refresh and reads normally after a successful create', async () => {
  const load = '/oci/vnic/loadData';
  const refresh = '/oci/vnic/refresh';
  const create = '/oci/vnic/create';
  const instance = { instanceId: 'instance-1', name: 'fixture instance', region: tenant.region, subnetId: 'subnet-1' };
  const result = { success: true, data: { vnicList: [] } };
  const ui = await fixture('instance-actions', { [load]: result, [refresh]: result, [create]: { success: true } });
  await ui.open('openNetworkManageModal', ui.shell, instance);
  assertQueryRefresh(ui.reads(load)[0], false);
  await ui.act(button('refresh-cw', 'inst.694fc5'));
  assert.equal(ui.reads(refresh)[0].query.get('instanceId'), instance.instanceId);
  await ui.act(button('plus', 'inst.22d3e8'));
  await ui.act(button('check', 'inst.d9ac92'));
  assert.equal(ui.reads(create).length, 1);
  assert.equal(ui.reads(refresh).length, 1);
  assertQueryRefresh(ui.reads(load)[1], false);
});
