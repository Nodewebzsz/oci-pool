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

test('Web 与 Mac 表格保持表头固定、默认居中且禁止双轴滚动包裹表头', () => {
  const ui = read('oci-server/src/main/resources/static/modern-ui/src/ui.jsx');
  assert.match(ui, /position:\s*'sticky'/, 'Web Table 表头必须 sticky 置顶');
  assert.match(ui, /c\.align\s*\|\|\s*'center'/, 'Web Table 列默认必须居中对齐');

  const macFeatureFiles = walkFiles(resolve(ROOT, 'oci-pool-mac/OciPool/Features'), '.swift');
  for (const file of macFeatureFiles) {
    const content = readFileSync(file, 'utf8');
    assert.doesNotMatch(
      content,
      /ScrollView\s*\(\s*\[\s*\.horizontal\s*,\s*\.vertical/,
      `${relative(ROOT, file)} 不得使用单一双轴 ScrollView 包裹表头与数据`,
    );
  }
  const commonComponents = walkFiles(resolve(ROOT, 'oci-pool-mac/OciPool/Common/Components'), '.swift');
  const dataHeaderFile = commonComponents.find(f => readFileSync(f, 'utf8').includes('DataListColumnHeader'));
  assert.ok(dataHeaderFile, '缺少共享 DataListColumnHeader 组件');
  assert.match(
    readFileSync(dataHeaderFile, 'utf8'),
    /alignment:\s*Alignment\s*=\s*\.center|align:\s*Alignment\s*=\s*\.center/,
    'Mac 共享表头默认对齐必须为 .center',
  );

  // 第 1.3 节：核心数据列表单元格必须单行截断并带 .help(...) 悬停完整提示
  for (const rel of [
    'oci-pool-mac/OciPool/Features/Instances/InstancesView.swift',
    'oci-pool-mac/OciPool/Features/Boot/BootView.swift',
    'oci-pool-mac/OciPool/Features/Tenants/TenantsView.swift',
    'oci-pool-mac/OciPool/Features/Regions/RegionsView.swift',
    'oci-pool-mac/OciPool/Features/Cloudflare/CloudflareView.swift',
    'oci-pool-mac/OciPool/Features/EdgeOne/EdgeOneView.swift',
  ]) {
    const src = read(rel);
    assert.match(src, /\.lineLimit\(1\)/, `${rel} 表格单元格必须约束 .lineLimit(1) 单行显示`);
    assert.match(src, /\.truncationMode\(/, `${rel} 表格单元格必须配置 .truncationMode(...) 省略截断`);
    assert.match(src, /\.help\(/, `${rel} 表格单元格必须配置 .help(...) 悬停提示完整文本`);
  }
});

test('Mac 操作弹窗遵循 28x28 按钮、280 宽、MenuPulseDot、危险项强制红与 hover 防穿透', () => {
  const statusBadge = read('oci-pool-mac/OciPool/Common/Components/StatusBadge.swift');
  assert.match(statusBadge, /struct\s+MenuPulseDot\s*:\s*View/);
  assert.match(statusBadge, /var\s+size:\s*CGFloat\s*=\s*5/);

  for (const rel of [
    'oci-pool-mac/OciPool/Features/Boot/BootView.swift',
    'oci-pool-mac/OciPool/Features/Instances/InstancesView.swift',
    'oci-pool-mac/OciPool/Features/Tenants/TenantsView.swift',
  ]) {
    const src = read(rel);
    assert.match(src, /width:\s*28[^0-9][\s\S]{0,60}height:\s*28|CGSize\(width:\s*28,\s*height:\s*28\)/, `${rel} 操作按钮必须固定 28x28`);
    const widthMatch = src.match(/static\s+(?:let|var)\s+width:\s*CGFloat[\s\S]{0,60}:\s*(\d+)|static\s+let\s+width:\s*CGFloat\s*=\s*(\d+)/);
    const baseWidth = widthMatch ? Number(widthMatch[1] || widthMatch[2]) : NaN;
    assert.ok(baseWidth >= 280 && baseWidth <= 320, `${rel} 操作弹窗基准宽度应在 280~320 之间，实际 ${baseWidth}`);
    assert.match(src, /MenuPulseDot\(/, `${rel} 操作弹窗状态点必须复用 MenuPulseDot`);
    assert.match(src, /isPresented\s*\{\s*return\s*\}/, `${rel} 列表行 onHover 必须在弹窗打开时拦截穿透`);
    assert.match(src, /isDanger/, `${rel} 危险操作必须强制危险色语义`);

    // 第 2.2 / 2.4 / 2.8 节：操作弹窗布局常量、激活态按钮高亮与禁用小三角箭头
    for (const [name, re] of [
      ['vPad = 8', /static\s+let\s+vPad:\s*CGFloat\s*=\s*8\b/],
      ['titleH = 20', /static\s+let\s+titleH:\s*CGFloat\s*=\s*20\b/],
      ['gridGap = 1', /static\s+let\s+gridGap:\s*CGFloat\s*=\s*1\b/],
      ['rowH = 30', /static\s+let\s+rowH:\s*CGFloat\s*=\s*30\b/],
      ['cols = 2', /static\s+let\s+cols(?::\s*Int)?\s*=\s*2\b/],
      ['margin = 10', /static\s+let\s+margin:\s*CGFloat\s*=\s*10\b/],
      ['gap = 6', /static\s+let\s+gap:\s*CGFloat\s*=\s*6\b/],
    ]) {
      assert.match(src, re, `${rel} 操作弹窗布局常量必须对齐 ${name}`);
    }
    assert.match(src, /func\s+setButtonHighlight\s*\(/, `${rel} Presenter 必须实现 setButtonHighlight 激活态高亮与关闭复原`);
    assert.doesNotMatch(src, /\b(?:DiamondArrow|ArrowTriangle)\b/, `${rel} 禁止在操作弹窗中残留已废弃的小三角箭头`);
  }
});

test('Mac 列表空态具备 hasLoadedOnce 守卫且下拉菜单使用 NSPanel popUpMenu', () => {
  const selectMenu = read('oci-pool-mac/OciPool/Common/Components/SelectMenu.swift');
  assert.match(selectMenu, /NSPanel/, '下拉框必须使用独立 NSPanel 防裁剪与抖动');
  assert.match(selectMenu, /\.popUpMenu/, '下拉浮层窗口层级必须为 .popUpMenu');

  for (const rel of [
    'oci-pool-mac/OciPool/Features/Instances/InstancesViewModel.swift',
    'oci-pool-mac/OciPool/Features/Boot/BootViewModel.swift',
    'oci-pool-mac/OciPool/Features/Tenants/TenantsViewModel.swift',
  ]) {
    const src = read(rel);
    assert.match(src, /hasLoadedOnce/, `${rel} 必须维护 hasLoadedOnce 防止首屏幽灵空态闪现`);
  }
});

test('三端分页默认 20 且位于合法档位，审计日志强制使用游标分页禁用 PaginationBar', () => {
  const pageState = read('oci-pool-mac/OciPool/Common/Models/PageState.swift');
  assert.match(pageState, /var\s+size:\s*Int\s*=\s*20/);
  assert.match(pageState, /static\s+let\s+sizeOptions:\s*\[Int\]\s*=\s*\[10,\s*20,\s*50,\s*100\]/);

  const validSizes = new Set([10, 20, 50, 100]);
  for (const file of walkFiles(resolve(ROOT, 'oci-pool-mac/OciPool'), '.swift')) {
    const src = readFileSync(file, 'utf8');
    for (const match of src.matchAll(/PageState\s*\([^)]*size:\s*(\d+)/g)) {
      const sz = Number(match[1]);
      assert.ok(validSizes.has(sz), `${relative(ROOT, file)} 中 PageState size=${sz} 不在允许档位 [10,20,50,100]`);
      assert.notEqual(sz, 10, `${relative(ROOT, file)} 默认每页条数不得为 10`);
    }
  }

  for (const rel of [
    'oci-pool-win/src/OciStart/Features/Tenants/TenantsView.cs',
    'oci-pool-win/src/OciStart/Features/Instances/InstancesView.cs',
    'oci-pool-win/src/OciStart/Features/ProxyConfig/ProxyConfigView.cs',
    'oci-pool-win/src/OciStart/Features/Email/EmailView.cs',
  ]) {
    const src = read(rel);
    assert.doesNotMatch(src, /\b(?:PageSize|pageSize)\s*=\s*10\b|\["size"\]\s*=\s*"10"/, `${rel} 默认分页条数不得为 10`);
  }

  const macAudit = read('oci-pool-mac/OciPool/Features/Tenants/TenantAuditLogView.swift');
  assert.doesNotMatch(macAudit, /\bPaginationBar\s*\(/, 'Mac 审计日志为游标分页，禁止使用 PaginationBar');
  assert.match(macAudit, /loadNext|加载更多/, 'Mac 审计日志必须使用游标加载更多');

  const webAudit = read('oci-server/src/main/resources/static/modern-ui/src/page-tenant-audit.jsx');
  assert.doesNotMatch(webAudit, /<Pagination\b/, 'Web 审计日志为游标分页，禁止使用页码 Pagination 组件');

  // 第 4.1 节：Web 核心分页列表默认每页条数统一为 20
  for (const [rel, re] of [
    ['oci-server/src/main/resources/static/modern-ui/src/page-instances.jsx', /routeQuery\.size\s*\|\|\s*20\b/],
    ['oci-server/src/main/resources/static/modern-ui/src/page-grab.jsx', /routeQuery\.size\s*\|\|\s*20\b/],
    ['oci-server/src/main/resources/static/modern-ui/src/page-tenants.jsx', /initSize\s*=[\s\S]{0,180}:\s*20\b/],
    ['oci-server/src/main/resources/static/modern-ui/src/page-regions.jsx', /useStateR\(20\)/],
    ['oci-server/src/main/resources/static/modern-ui/src/page-tenant-quota.jsx', /useStateQuota\(20\)/],
    ['oci-server/src/main/resources/static/modern-ui/src/page-tenant-cost.jsx', /useStateCost\(20\)/],
  ]) {
    assert.match(read(rel), re, `${rel} 默认每页条数必须为 20`);
  }
});

test('主按钮禁用态具备可读对比度且 Web/Mac 输入框支持免失焦一键清空与密码双图标间距', () => {
  const ui = read('oci-server/src/main/resources/static/modern-ui/src/ui.jsx');
  const shell = read('oci-server/src/main/resources/static/modern-ui/src/shell.jsx');
  const toolsPage = read('oci-server/src/main/resources/static/modern-ui/src/page-tools.jsx');
  const macFields = read('oci-pool-mac/OciPool/Common/Components/FormFields.swift');

  assert.match(ui, /accent-soft/, 'Web 禁用主按钮应使用柔和强调底色方案 B 保证对比度');
  assert.match(ui, /SearchInput[\s\S]*?onMouseDown=\{[^}]*preventDefault/, 'SearchInput 清空按钮必须拦截 onMouseDown 防止失焦');
  assert.match(shell, /onMouseDown=\{[^}]*preventDefault/, 'shell 输入框清空按钮必须拦截 onMouseDown 防止失焦');
  assert.match(shell, /x-circle/, 'shell 输入框必须提供 x-circle 清空图标');
  assert.match(shell, /54px|paddingRight:\s*54/, '密码框必须为清空+眼睛双图标预留右侧间距');
  assert.match(toolsPage, /onMouseDown=\{[^}]*preventDefault/, 'ToolInput 清空按钮必须拦截 onMouseDown 防止失焦');
  assert.match(macFields, /xmark\.circle\.fill/, 'Mac AppTextField 必须提供一键清空图标');
});

test('第 5 章：配置卡片与 DNS 记录弹窗的必填项必须去空白校验并前置禁用操作按钮', () => {
  // Web：IP 质量运营商卡片、密钥配置卡片、CF/EO DNS 记录弹窗
  const webMisc = read('oci-server/src/main/resources/static/modern-ui/src/page-misc.jsx');
  assert.match(
    webMisc,
    /disabled=\{\s*!config\.host\.trim\(\)\s*\|\|\s*!config\.username\.trim\(\)\s*\}/,
    'Web SysIpQualityCarrierCard 必须根据 host/username 去空白校验禁用测试与保存按钮',
  );

  const webProxy = read('oci-server/src/main/resources/static/modern-ui/src/page-proxy.jsx');
  assert.match(webProxy, /const\s+hasCred\s*=\s*cf\.apiKey\.trim\(\)\s*&&\s*cf\.email\.trim\(\)/, 'Web Cloudflare 配置卡必须校验 apiKey/email 必填');
  assert.match(webProxy, /const\s+hasCred\s*=\s*eo\.secretId\.trim\(\)\s*&&\s*eo\.secretKey\.trim\(\)/, 'Web EdgeOne 配置卡必须校验 secretId/secretKey 必填');
  const dnsDisabledMatches = webProxy.match(/disabled=\{\s*!String\(s2\.name\s*\|\|\s*''\)\.trim\(\)\s*\|\|\s*!String\(s2\.content\s*\|\|\s*''\)\.trim\(\)\s*\}/g) || [];
  assert.ok(dnsDisabledMatches.length >= 2, 'Web CF 与 EO DNS 记录弹窗均须根据记录名与记录值去空白前置禁用提交按钮');

  // Mac：IP 质量卡片、密钥配置卡片、CF/EO DNS 与密钥弹窗
  const macIpQuality = read('oci-pool-mac/OciPool/Features/IpQuality/IpQualityView.swift');
  assert.match(macIpQuality, /serverIp\.trimmingCharacters\(in:\s*\.whitespacesAndNewlines\)\.isEmpty/, 'Mac IpQualityView 必须校验 serverIp 必填');
  assert.match(macIpQuality, /username\.trimmingCharacters\(in:\s*\.whitespacesAndNewlines\)\.isEmpty/, 'Mac IpQualityView 必须校验 username 必填');

  const macKeyConfig = read('oci-pool-mac/OciPool/Features/KeyConfig/KeyConfigView.swift');
  assert.match(macKeyConfig, /let\s+cfHasCred\b[\s\S]{0,220}trimmingCharacters\(in:\s*\.whitespacesAndNewlines\)/, 'Mac KeyConfigView Cloudflare 卡片必须去空白校验凭据');
  assert.match(macKeyConfig, /enabled:\s*cfHasCred/, 'Mac KeyConfigView Cloudflare 测试按钮必须绑定 enabled: cfHasCred');
  assert.match(macKeyConfig, /enabled:\s*cfCanSave/, 'Mac KeyConfigView Cloudflare 保存按钮必须绑定 enabled: cfCanSave');
  assert.match(macKeyConfig, /let\s+eoHasCred\b[\s\S]{0,220}trimmingCharacters\(in:\s*\.whitespacesAndNewlines\)/, 'Mac KeyConfigView EdgeOne 卡片必须去空白校验凭据');
  assert.match(macKeyConfig, /enabled:\s*eoHasCred/, 'Mac KeyConfigView EdgeOne 测试按钮必须绑定 enabled: eoHasCred');
  assert.match(macKeyConfig, /enabled:\s*eoCanSave/, 'Mac KeyConfigView EdgeOne 保存按钮必须绑定 enabled: eoCanSave');

  for (const rel of [
    'oci-pool-mac/OciPool/Features/Cloudflare/CloudflareSheets.swift',
    'oci-pool-mac/OciPool/Features/EdgeOne/EdgeOneSheets.swift',
  ]) {
    const src = read(rel);
    assert.match(src, /var\s+canSaveDns:\s*Bool[\s\S]{0,260}trimmingCharacters\(in:\s*\.whitespacesAndNewlines\)/, `${rel} DNS 弹窗必须对记录名/记录值去空白校验`);
    assert.match(src, /enabled:\s*canSaveDns/, `${rel} DNS 弹窗提交按钮必须绑定 enabled: canSaveDns`);
    assert.match(src, /enabled:\s*hasCred/, `${rel} 密钥配置弹窗测试按钮必须绑定 enabled: hasCred`);
    assert.match(src, /enabled:\s*canSaveConfig/, `${rel} 密钥配置弹窗保存按钮必须绑定 enabled: canSaveConfig`);
  }
});

test('Modern UI index.html 脚本映射、缓存版本与 dist 编译产物保持一致，且 UI 不硬编码版本号', () => {
  const html = read('oci-server/src/main/resources/static/modern-ui/index.html');
  const modernRoot = resolve(ROOT, 'oci-server/src/main/resources/static/modern-ui');
  const distRoot = resolve(modernRoot, 'dist');
  const scriptMatches = [...html.matchAll(/src="(?:\/modern-ui\/)?dist\/([^"?]+\.js)(?:\?v=(\d+))?"/g)];
  assert.ok(scriptMatches.length >= 20, 'index.html 应声明 Modern UI 编译脚本');

  for (const [, relJs, ver] of scriptMatches) {
    assert.ok(ver && Number(ver) >= 1, `dist/${relJs} 必须携带有效缓存版本号 ?v=N`);
    const jsxPath = resolve(modernRoot, relJs.replace(/\.js$/, '.jsx'));
    assert.ok(existsSync(jsxPath), `index.html 引用的 dist/${relJs} 缺少源文件 ${relJs.replace(/\.js$/, '.jsx')}`);
    if (existsSync(distRoot)) {
      assert.ok(existsSync(resolve(distRoot, relJs)), `dist/${relJs} 缺失，请先执行 npm --prefix oci-server/modern-ui-build run build`);
    }
  }

  const currentVersion = read('VERSION').trim();
  const escapedVersion = currentVersion.replace(/\./g, '\\.');
  const versionLiteralRe = new RegExp(`["'\`]v?${escapedVersion}["'\`]`);
  for (const dir of [
    resolve(ROOT, 'oci-server/src/main/resources/static/modern-ui/src'),
    resolve(ROOT, 'oci-pool-mac/OciPool/Features'),
    resolve(ROOT, 'oci-pool-ios/OciPoolIOS/Features'),
  ]) {
    for (const file of [...walkFiles(dir, '.jsx'), ...walkFiles(dir, '.swift')]) {
      const content = readFileSync(file, 'utf8');
      assert.doesNotMatch(
        content,
        versionLiteralRe,
        `${relative(ROOT, file)} 不得硬编码当前版本号 ${currentVersion}，必须读取运行时或 Bundle 版本`,
      );
    }
  }
});
