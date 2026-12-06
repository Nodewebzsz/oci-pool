import assert from 'node:assert/strict';
import { existsSync, readdirSync, readFileSync } from 'node:fs';
import { join, relative, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import test from 'node:test';

const ROOT = resolve(fileURLToPath(new URL('../', import.meta.url)));

function read(relPath) {
  return readFileSync(resolve(ROOT, relPath), 'utf8');
}

function walkFiles(dir, ext, out = []) {
  if (!existsSync(dir)) return out;
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    const full = join(dir, entry.name);
    if (entry.isDirectory()) {
      walkFiles(full, ext, out);
    } else if (entry.name.endsWith(ext)) {
      out.push(full);
    }
  }
  return out;
}

// ---------------------------------------------------------------------------
// 加载态六条铁律（原 UI_STANDARD.md §1.8）+ 筛选联动与单选项自动即查（§1.9）
// ---------------------------------------------------------------------------

test('铁律 1：表头骨架永久置顶常驻，Web 禁止加载态卸载 Table，Mac 表头独立于数据滚动区与空态分支', () => {
  // Web 端 Table 必须保持 sticky <thead> 常驻，并将 loading 分支收敛在 <tbody> 内
  const ui = read('oci-server/src/main/resources/static/modern-ui/src/ui.jsx');
  const tableMatch = ui.match(/function\s+Table\s*\([^)]*\)\s*\{[\s\S]*?\n\}/);
  assert.ok(tableMatch, 'ui.jsx 必须定义共享 Table 组件');
  const tableSrc = tableMatch[0];
  assert.match(tableSrc, /<thead>/, 'Web Table 必须无条件渲染 <thead> 骨架');
  assert.match(tableSrc, /position:\s*'sticky'/, 'Web Table 表头必须 sticky 置顶');
  assert.match(tableSrc, /top:\s*0/, 'Web Table sticky 表头必须 top: 0');
  assert.match(tableSrc, /zIndex:\s*1/, 'Web Table sticky 表头必须声明 zIndex');
  const theadIdx = tableSrc.indexOf('<thead>');
  const tbodyIdx = tableSrc.indexOf('<tbody');
  const loadingInBodyIdx = tableSrc.indexOf('loading && safeRows.length === 0');
  assert.ok(
    theadIdx !== -1 && tbodyIdx > theadIdx && loadingInBodyIdx > tbodyIdx,
    'Web Table 的 loading 状态必须位于 <tbody> 内部，绝不能卸载或替换 <thead>',
  );

  // 扫描全部 Web 源码：禁止出现 {loading ? ... : <Table ...>} 这类加载时卸载整张表格的反模式
  const webSrcFiles = walkFiles(resolve(ROOT, 'oci-server/src/main/resources/static/modern-ui/src'), '.jsx');
  for (const file of webSrcFiles) {
    const src = readFileSync(file, 'utf8');
    assert.doesNotMatch(
      src,
      /\{\s*loading\s*\?[^}\n]{0,260}:\s*<Table\b/,
      `${relative(ROOT, file)} 不得在 loading 时卸载 <Table>，应传入 loading 属性保持表头常驻`,
    );
  }

  // Mac 端核心数据列表：表头行必须独立渲染在垂直 ScrollView 之前，不得随数据滚动或被空态卸载
  for (const rel of [
    'oci-pool-mac/OciPool/Features/Instances/InstancesView.swift',
    'oci-pool-mac/OciPool/Features/Boot/BootView.swift',
    'oci-pool-mac/OciPool/Features/Tenants/TenantsView.swift',
    'oci-pool-mac/OciPool/Features/Tenants/TenantAuditLogView.swift',
    'oci-pool-mac/OciPool/Features/Tenants/TenantQuotaView.swift',
  ]) {
    const src = read(rel);
    assert.match(src, /headerRow\s*\(/, `${rel} 必须使用独立 headerRow 保持表头骨架置顶常驻`);
    assert.doesNotMatch(
      src,
      /ScrollView\s*\{[\s\S]{0,160}headerRow\s*\(/,
      `${rel} 的 headerRow 严禁放入垂直 ScrollView 内随数据滚动消失`,
    );
  }
  const regionsSrc = read('oci-pool-mac/OciPool/Features/Regions/RegionsView.swift');
  const regionsHeaderIdx = regionsSrc.indexOf('col("状态", 96)');
  const regionsScrollIdx = regionsSrc.indexOf('ScrollView(.vertical');
  assert.ok(
    regionsHeaderIdx > 0 && regionsScrollIdx > regionsHeaderIdx,
    'RegionsView.swift 表头行必须位于垂直 ScrollView 外部顶部保持常驻',
  );
});

test('铁律 2：Loading 范围严格收敛在表体内部，Mac 全部数据列表页禁用外层全局 .appLoading 遮罩', () => {
  const macListViews = [
    'oci-pool-mac/OciPool/Features/Instances/InstancesView.swift',
    'oci-pool-mac/OciPool/Features/Boot/BootView.swift',
    'oci-pool-mac/OciPool/Features/Tenants/TenantsView.swift',
    'oci-pool-mac/OciPool/Features/Regions/RegionsView.swift',
    'oci-pool-mac/OciPool/Features/Storage/StorageView.swift',
    'oci-pool-mac/OciPool/Features/Email/EmailView.swift',
    'oci-pool-mac/OciPool/Features/ProxyConfig/ProxyConfigView.swift',
    'oci-pool-mac/OciPool/Features/Cloudflare/CloudflareView.swift',
    'oci-pool-mac/OciPool/Features/EdgeOne/EdgeOneView.swift',
    'oci-pool-mac/OciPool/Features/BlockStorage/BlockStorageView.swift',
    'oci-pool-mac/OciPool/Features/Network/NetworkView.swift',
    'oci-pool-mac/OciPool/Features/Registry/RegistryView.swift',
    'oci-pool-mac/OciPool/Features/Tenants/TenantAuditLogView.swift',
    'oci-pool-mac/OciPool/Features/Tenants/TenantQuotaView.swift',
    'oci-pool-mac/OciPool/Features/Tenants/TenantCostView.swift',
  ];

  for (const rel of macListViews) {
    const src = read(rel);
    assert.doesNotMatch(
      src,
      /\.appLoading\s*\(/,
      `${rel} 属于数据列表/资源工作台，严禁在外层挂载 .appLoading(...) 全局大蒙层遮挡筛选条与 KPI 卡片`,
    );
  }
});

test('铁律 3：旧数据与 Loading 严禁混杂，重查与切换筛选立即清空旧行并进入纯净 Loading', () => {
  // Web 端核心列表在加载与切换主体时必须同步清空旧数据
  const webInstances = read('oci-server/src/main/resources/static/modern-ui/src/page-instances.jsx');
  assert.match(webInstances, /setInstances\(\[\]\)/, 'Web 实例页在刷新/切租户时必须立即 setInstances([]) 清空旧行');
  assert.match(webInstances, /setLoading\(true\)/, 'Web 实例页在重查时必须同步置 loading=true');

  const webGrab = read('oci-server/src/main/resources/static/modern-ui/src/page-grab.jsx');
  assert.match(webGrab, /setTasks\(\[\]\)/, 'Web 开机任务页在刷新/切租户时必须立即 setTasks([]) 清空旧行');
  assert.match(webGrab, /setLoading\(true\)/, 'Web 开机任务页在重查时必须同步置 loading=true');

  // Mac 端核心列表 ViewModel 重查/切筛选时必须清空 rows 并置 isLoading = true
  for (const rel of [
    'oci-pool-mac/OciPool/Features/Instances/InstancesViewModel.swift',
    'oci-pool-mac/OciPool/Features/Boot/BootViewModel.swift',
    'oci-pool-mac/OciPool/Features/Tenants/TenantsViewModel.swift',
  ]) {
    const src = read(rel);
    assert.match(src, /rows\s*=\s*\[\]/, `${rel} 重查或切筛选时必须立即清空 rows = []`);
    assert.match(src, /isLoading\s*=\s*true/, `${rel} 清空旧行时必须同步置 isLoading = true`);
  }
});

test('铁律 4：双端全部核心数据列表必须具备 hasLoadedOnce 状态机守卫，杜绝首屏幽灵空态闪现', () => {
  // Mac 端 9 个核心列表页：ViewModel 维护 hasLoadedOnce，View 在空态分支前以 (!model.hasLoadedOnce || ...) 守卫
  const macPairs = [
    ['oci-pool-mac/OciPool/Features/Instances/InstancesViewModel.swift', 'oci-pool-mac/OciPool/Features/Instances/InstancesView.swift'],
    ['oci-pool-mac/OciPool/Features/Boot/BootViewModel.swift', 'oci-pool-mac/OciPool/Features/Boot/BootView.swift'],
    ['oci-pool-mac/OciPool/Features/Tenants/TenantsViewModel.swift', 'oci-pool-mac/OciPool/Features/Tenants/TenantsView.swift'],
    ['oci-pool-mac/OciPool/Features/Regions/RegionsViewModel.swift', 'oci-pool-mac/OciPool/Features/Regions/RegionsView.swift'],
    ['oci-pool-mac/OciPool/Features/Storage/StorageViewModel.swift', 'oci-pool-mac/OciPool/Features/Storage/StorageView.swift'],
    ['oci-pool-mac/OciPool/Features/Email/EmailViewModel.swift', 'oci-pool-mac/OciPool/Features/Email/EmailView.swift'],
    ['oci-pool-mac/OciPool/Features/ProxyConfig/ProxyConfigViewModel.swift', 'oci-pool-mac/OciPool/Features/ProxyConfig/ProxyConfigView.swift'],
    ['oci-pool-mac/OciPool/Features/Cloudflare/CloudflareViewModel.swift', 'oci-pool-mac/OciPool/Features/Cloudflare/CloudflareView.swift'],
    ['oci-pool-mac/OciPool/Features/EdgeOne/EdgeOneViewModel.swift', 'oci-pool-mac/OciPool/Features/EdgeOne/EdgeOneView.swift'],
  ];

  for (const [vmRel, viewRel] of macPairs) {
    const vmSrc = read(vmRel);
    const viewSrc = read(viewRel);
    assert.match(vmSrc, /var\s+hasLoadedOnce\s*=\s*false/, `${vmRel} 必须声明 hasLoadedOnce = false`);
    assert.match(vmSrc, /hasLoadedOnce\s*=\s*true/, `${vmRel} 首次真实请求完成后必须将 hasLoadedOnce 置 true`);
    assert.match(viewSrc, /!model\.hasLoadedOnce/, `${viewRel} 必须在展示空态前通过 !model.hasLoadedOnce 守卫`);
  }

  // Web 端核心列表页：声明 hasLoadedOnce 并在 <Table loading={!hasLoadedOnce || loading} /> 守卫空态
  for (const rel of [
    'oci-server/src/main/resources/static/modern-ui/src/page-instances.jsx',
    'oci-server/src/main/resources/static/modern-ui/src/page-grab.jsx',
    'oci-server/src/main/resources/static/modern-ui/src/page-tenants.jsx',
    'oci-server/src/main/resources/static/modern-ui/src/page-regions.jsx',
  ]) {
    const src = read(rel);
    assert.match(src, /hasLoadedOnce/, `${rel} 必须维护 hasLoadedOnce 防止首帧闪现空态`);
    assert.match(src, /loading=\{\s*!hasLoadedOnce\s*\|\|\s*loading\s*\}/, `${rel} 必须向 <Table> 传入 loading={!hasLoadedOnce || loading}`);
  }
});

test('铁律 5 & §1.9：父租户切换即刻进入 Loading 并清错，单区域自动选中即查，清空时重置全量', () => {
  // Mac 端 InstancesViewModel / BootViewModel 的 onParentChanged
  for (const rel of [
    'oci-pool-mac/OciPool/Features/Instances/InstancesViewModel.swift',
    'oci-pool-mac/OciPool/Features/Boot/BootViewModel.swift',
  ]) {
    const src = read(rel);
    const fnMatch = src.match(/func\s+onParentChanged\s*\([^)]*\)\s*\{[\s\S]*?\n    \}/);
    assert.ok(fnMatch, `${rel} 必须实现 onParentChanged 级联筛选方法`);
    const fnBody = fnMatch[0];
    const listRegionsIdx = fnBody.indexOf('listRegions');
    assert.ok(listRegionsIdx > 0, `${rel} onParentChanged 必须异步拉取 listRegions`);
    const beforeAsync = fnBody.slice(0, listRegionsIdx);
    assert.match(beforeAsync, /errorText\s*=\s*nil/, `${rel} onParentChanged 入口必须立即清空 errorText = nil`);
    assert.match(beforeAsync, /rows\s*=\s*\[\]/, `${rel} onParentChanged 异步拉取前必须同步清空 rows = []`);
    assert.match(beforeAsync, /isLoading\s*=\s*true/, `${rel} onParentChanged 异步拉取前必须同步置 isLoading = true`);
    assert.match(fnBody, /regions\.count\s*==\s*1/, `${rel} 必须判断单区域 regions.count == 1`);
    assert.match(
      fnBody,
      /regions\.count\s*==\s*1[\s\S]{0,200}(?:applyFilter\s*\(\)|await\s+reload\s*\(\))/,
      `${rel} 仅 1 个区域时自动选中后必须立即触发筛选查询（applyFilter 或 reload）`,
    );
    assert.match(fnBody, /selectedParentId\.isEmpty[\s\S]{0,200}reload\s*\(/, `${rel} 清空父租户时必须自动重置并触发 reload()`);
  }

  // Web 端 page-instances.jsx / page-grab.jsx 级联筛选与单区域自动触发查询
  for (const [rel, clearCall] of [
    ['oci-server/src/main/resources/static/modern-ui/src/page-instances.jsx', /setInstances\(\[\]\)/],
    ['oci-server/src/main/resources/static/modern-ui/src/page-grab.jsx', /setTasks\(\[\]\)/],
  ]) {
    const src = read(rel);
    const effectIdx = src.indexOf('listRegions({ parentId: tenantFilter })');
    assert.ok(effectIdx > 0, `${rel} 必须通过 listRegions({ parentId: tenantFilter }) 加载子区域`);
    const windowBefore = src.slice(Math.max(0, effectIdx - 700), effectIdx);
    assert.match(windowBefore, clearCall, `${rel} 切换父租户拉取区域前必须立即清空旧数据行`);
    assert.match(windowBefore, /setLoading\(true\)/, `${rel} 切换父租户拉取区域前必须同步置 loading=true`);
    const windowAfter = src.slice(effectIdx, effectIdx + 1200);
    assert.match(windowAfter, /options\.length\s*===\s*1/, `${rel} 必须处理单区域 options.length === 1 自动选中并联动查询`);
  }
});

test('铁律 6：错误横幅生命周期闭环，Web 与 Mac 统一使用可关闭共享横幅并在重查入口清错', () => {
  // 共享组件定义契约
  const ui = read('oci-server/src/main/resources/static/modern-ui/src/ui.jsx');
  assert.match(ui, /function\s+ErrorBanner\s*\(\{\s*message,\s*onRetry,\s*retryLabel,\s*onClose,\s*closeLabel\s*\}\)/, 'ui.jsx 必须定义共享 ErrorBanner 组件');
  assert.match(ui, /role="alert"[\s\S]{0,600}onClose\s*&&[\s\S]{0,400}<Icon\s+name="x"/, 'ErrorBanner 必须包含 role="alert" 与可点击关闭图标');
  assert.match(ui, /Object\.assign\(window,[\s\S]*?ErrorBanner/, 'ErrorBanner 必须挂载到 window 供全部页面复用');

  const scaffold = read('oci-pool-mac/OciPool/Common/Components/PageScaffold.swift');
  assert.match(scaffold, /struct\s+AppErrorBanner\s*:\s*View/, 'PageScaffold.swift 必须定义共享 AppErrorBanner 组件');
  assert.match(scaffold, /let\s+onClose:\s*\(\)\s*->\s*Void/, 'AppErrorBanner 必须强制要求调用方提供 onClose 关闭回调');
  assert.match(scaffold, /Image\(systemName:\s*"xmark"\)/, 'AppErrorBanner 必须渲染 xmark 关闭按钮');

  // Mac 13 个列表/资源/配置页必须统一接入 AppErrorBanner，对应 ViewModel 提供 clearError() 并在加载前清错
  const macErrorPages = [
    ['oci-pool-mac/OciPool/Features/Boot/BootView.swift', 'oci-pool-mac/OciPool/Features/Boot/BootViewModel.swift'],
    ['oci-pool-mac/OciPool/Features/Instances/InstancesView.swift', 'oci-pool-mac/OciPool/Features/Instances/InstancesViewModel.swift'],
    ['oci-pool-mac/OciPool/Features/Tenants/TenantsView.swift', 'oci-pool-mac/OciPool/Features/Tenants/TenantsViewModel.swift'],
    ['oci-pool-mac/OciPool/Features/Regions/RegionsView.swift', 'oci-pool-mac/OciPool/Features/Regions/RegionsViewModel.swift'],
    ['oci-pool-mac/OciPool/Features/Email/EmailView.swift', 'oci-pool-mac/OciPool/Features/Email/EmailViewModel.swift'],
    ['oci-pool-mac/OciPool/Features/Storage/StorageView.swift', 'oci-pool-mac/OciPool/Features/Storage/StorageViewModel.swift'],
    ['oci-pool-mac/OciPool/Features/ProxyConfig/ProxyConfigView.swift', 'oci-pool-mac/OciPool/Features/ProxyConfig/ProxyConfigViewModel.swift'],
    ['oci-pool-mac/OciPool/Features/Cloudflare/CloudflareView.swift', 'oci-pool-mac/OciPool/Features/Cloudflare/CloudflareViewModel.swift'],
    ['oci-pool-mac/OciPool/Features/EdgeOne/EdgeOneView.swift', 'oci-pool-mac/OciPool/Features/EdgeOne/EdgeOneViewModel.swift'],
    ['oci-pool-mac/OciPool/Features/BlockStorage/BlockStorageView.swift', 'oci-pool-mac/OciPool/Features/BlockStorage/BlockStorageViewModel.swift'],
    ['oci-pool-mac/OciPool/Features/Network/NetworkView.swift', 'oci-pool-mac/OciPool/Features/Network/NetworkViewModel.swift'],
    ['oci-pool-mac/OciPool/Features/Registry/RegistryView.swift', 'oci-pool-mac/OciPool/Features/Registry/RegistryViewModel.swift'],
    ['oci-pool-mac/OciPool/Features/KeyConfig/KeyConfigView.swift', 'oci-pool-mac/OciPool/Features/KeyConfig/KeyConfigViewModel.swift'],
  ];

  for (const [viewRel, vmRel] of macErrorPages) {
    const viewSrc = read(viewRel);
    const vmSrc = read(vmRel);
    assert.match(viewSrc, /AppErrorBanner\s*\(/, `${viewRel} 必须使用共享 AppErrorBanner 渲染加载错误`);
    assert.match(viewSrc, /onClose:\s*\{\s*model\.clearError\(\)\s*\}/, `${viewRel} 必须将关闭按钮绑定到 model.clearError()`);
    assert.match(vmSrc, /func\s+clearError\s*\(\)/, `${vmRel} 必须暴露 clearError() 方法`);
    assert.match(vmSrc, /errorText\s*=\s*nil/, `${vmRel} 必须在加载或切换入口清空 errorText = nil`);
  }

  // Web 13 个核心与资源页面必须统一使用 <ErrorBanner ... onClose={...} />
  const webErrorPages = [
    'oci-server/src/main/resources/static/modern-ui/src/page-instances.jsx',
    'oci-server/src/main/resources/static/modern-ui/src/page-grab.jsx',
    'oci-server/src/main/resources/static/modern-ui/src/page-tenants.jsx',
    'oci-server/src/main/resources/static/modern-ui/src/page-regions.jsx',
    'oci-server/src/main/resources/static/modern-ui/src/page-block-storage.jsx',
    'oci-server/src/main/resources/static/modern-ui/src/page-network.jsx',
    'oci-server/src/main/resources/static/modern-ui/src/page-registry.jsx',
    'oci-server/src/main/resources/static/modern-ui/src/page-tenant-grab.jsx',
    'oci-server/src/main/resources/static/modern-ui/src/page-tenant-detail.jsx',
    'oci-server/src/main/resources/static/modern-ui/src/page-tenant-resources.jsx',
    'oci-server/src/main/resources/static/modern-ui/src/page-monitor.jsx',
    'oci-server/src/main/resources/static/modern-ui/src/page-logs.jsx',
    'oci-server/src/main/resources/static/modern-ui/src/page-proxy.jsx',
  ];

  for (const rel of webErrorPages) {
    const src = read(rel);
    assert.match(src, /<ErrorBanner\b[\s\S]{0,220}onClose=/, `${rel} 必须使用共享 <ErrorBanner ... onClose={...} /> 展示可关闭错误横幅`);
  }
});
