import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import test from 'node:test';

const ROOT = resolve(fileURLToPath(new URL('../', import.meta.url)));

function read(relPath) {
  return readFileSync(resolve(ROOT, relPath), 'utf8');
}

// ---------------------------------------------------------------------------
// 跨端设计规范（原 UI_APPEARANCE.md / DESIGN-claude-light.md /
// DESIGN-classic-dark.md / MODERN_UI.md / UI_STANDARD.md §3.2 & §5.1.4）
// ---------------------------------------------------------------------------

test('双界面风格令牌矩阵完整对齐：Claude 暖羊皮纸 / 暖深色 与 Classic 冷岩灰 / 活力绿', () => {
  const indexHtml = read('oci-server/src/main/resources/static/modern-ui/index.html');
  const classicCss = read('oci-server/src/main/resources/static/modern-ui/styles/classic.css');
  const macTheme = read('oci-pool-mac/OciPool/Supporting/AppTheme.swift');

  // Web Claude Light 核心色板
  for (const [token, hex] of [
    ['--bg-0', '#f5f0e8'],
    ['--bg-1', '#faf9f5'],
    ['--bg-3', '#efe9de'],
    ['--border', '#e6dfd8'],
    ['--fg-0', '#141413'],
    ['--accent', '#cc785c'],
    ['--accent-active', '#a9583e'],
    ['--success', '#4f9a63'],
  ]) {
    assert.match(
      indexHtml,
      new RegExp(`${token}:\\s*${hex}\\b`, 'i'),
      `index.html 缺少 Claude Light 核心设计令牌 ${token}: ${hex}`,
    );
  }

  // Web Claude Dark 核心色板
  for (const [token, hex] of [
    ['--bg-0', '#181715'],
    ['--bg-1', '#1f1e1b'],
    ['--border', '#34312c'],
    ['--fg-0', '#faf9f5'],
    ['--success', '#5db872'],
  ]) {
    assert.match(
      indexHtml,
      new RegExp(`${token}:\\s*${hex}\\b`, 'i'),
      `index.html 缺少 Claude Dark 核心设计令牌 ${token}: ${hex}`,
    );
  }

  // Web Classic 风格冷色阶梯 + 经典导航激活指示条与呼吸圆点
  assert.match(classicCss, /\[data-design="classic"\]/, 'classic.css 必须声明 [data-design="classic"]');
  assert.match(classicCss, /\[data-design="classic"\]\[data-theme="light"\]/, 'classic.css 必须声明经典浅色覆盖令牌');
  assert.match(classicCss, /--bg-0:\s*oklch\(/, 'classic.css 必须使用 oklch 冷岩灰背景阶梯');
  assert.match(classicCss, /\.sidebar-item-active::before[\s\S]{0,200}width:\s*3px/, '经典侧栏激活项必须保留 3px 强调色左竖条');
  assert.match(classicCss, /\.sidebar-item-active::after[\s\S]{0,220}width:\s*6px[\s\S]{0,140}pulse-dot/, '经典侧栏激活项必须保留 6px 呼吸脉冲圆点');

  // Mac AppTheme.swift 必须完整对齐 Claude & Classic 双套色板与 6 色强调色深浅自适应对比度
  for (const hex of ['f5f0e8', 'faf9f5', '181715', '1f1e1b', 'cc785c', 'a9583e', '060a0d', '0d1216', 'f8fafd', '35c177']) {
    assert.match(macTheme, new RegExp(`"${hex}"`, 'i'), `AppTheme.swift 缺少跨端对齐色值 #${hex}`);
  }
  assert.match(macTheme, /func\s+resolvedColor\s*\(\s*_\s+dark:\s*Bool\s*\)/, 'Mac AccentPreset 必须区分深浅色 resolvedColor 保障浅底对比度');
  for (const lightDarkenedHex of ['007035', '007079', '6e4199', '933e00', '0061a0']) {
    assert.match(macTheme, new RegExp(`"${lightDarkenedHex}"`, 'i'), `Mac 浅色强调色缺少高对比度加深色 #${lightDarkenedHex}`);
  }
});

test('Claude 成功状态色独立于用户强调色，且 Web 首屏先于 React 注入外观偏好防闪回', () => {
  const indexHtml = read('oci-server/src/main/resources/static/modern-ui/index.html');
  const appearanceJs = read('oci-server/src/main/resources/static/modern-ui/src/appearance.js');
  const macTheme = read('oci-pool-mac/OciPool/Supporting/AppTheme.swift');

  // 成功色语义独立：Claude 下 success 不绑定到 --accent / sidebarActive
  assert.match(indexHtml, /--success:\s*#4f9a63;/i, 'Claude 浅色成功色必须固定独立绿色 #4f9a63');
  assert.match(indexHtml, /--success:\s*#5db872;/i, 'Claude 深色成功色必须固定独立绿色 #5db872');
  assert.match(
    macTheme,
    /static\s+var\s+success:\s*Color\s*\{\s*semantic\(light:\s*"4f9a63",\s*dark:\s*"5db872",\s*classic:\s*"35c177"\)\s*\}/,
    'Mac AppTheme.success 必须与用户强调色解耦，避免切换强调色污染运行中/成功徽章',
  );

  // 首屏防闪回：appearance.js 必须在业务 JSX bundle 之前同步加载，偏好键保持 ocip-tweaks-v2
  const appearanceIdx = indexHtml.indexOf('/modern-ui/src/appearance.js');
  const appJsIdx = indexHtml.indexOf('/modern-ui/dist/src/app.js');
  assert.ok(appearanceIdx > 0 && appJsIdx > appearanceIdx, 'appearance.js 必须在 app.js 之前加载以防首屏风格闪回');
  assert.match(appearanceJs, /ocip-tweaks-v2/, 'Web 偏好持久化键必须兼容 ocip-tweaks-v2');
  assert.match(appearanceJs, /data-design/, 'appearance.js 必须设置 data-design 属性');
  assert.match(appearanceJs, /data-theme/, 'appearance.js 必须设置 data-theme 属性');
});

test('跨端字体排版阶梯与等宽数字 tabular-nums 规范', () => {
  const indexHtml = read('oci-server/src/main/resources/static/modern-ui/index.html');
  const macTypography = read('oci-pool-mac/OciPool/Supporting/AppTypography.swift');

  assert.match(indexHtml, /--font-sans:/, 'index.html 必须定义 --font-sans 字体变量');
  assert.match(indexHtml, /--font-mono:/, 'index.html 必须定义 --font-mono 等宽字体变量');
  assert.match(indexHtml, /\.mono\s*\{[^}]*tabular-nums/, '.mono 类必须开启 tabular-nums 防止数字跳动');
  assert.match(indexHtml, /\.num\s*\{[^}]*tabular-nums/, '.num 类必须开启 tabular-nums 对齐统计数字');

  for (const prop of ['pageTitle', 'breadcrumbParent', 'breadcrumbSeparator', 'breadcrumbTitle', 'loginTitle', 'heroTitle']) {
    assert.match(
      macTypography,
      new RegExp(`static\\s+var\\s+${prop}:\\s*Font\\s*\\{\\s*AppTheme\\.isClaude`),
      `AppTypography.${prop} 必须按 Claude / Classic 区分排版字号与字重`,
    );
  }
});

test('品牌标志分层语义、登录拓扑减弱动态效果与跨端无障碍合规', () => {
  const indexHtml = read('oci-server/src/main/resources/static/modern-ui/index.html');
  const classicCss = read('oci-server/src/main/resources/static/modern-ui/styles/classic.css');
  const pageAuth = read('oci-server/src/main/resources/static/modern-ui/src/page-auth.jsx');
  const appJsx = read('oci-server/src/main/resources/static/modern-ui/src/app.jsx');
  const macTheme = read('oci-pool-mac/OciPool/Supporting/AppTheme.swift');
  const brandMark = read('oci-pool-mac/OciPool/Common/Components/BrandMarkView.swift');
  const brandGeo = read('oci-pool-mac/OciPool/Supporting/BrandGeometry.swift');
  const loginHero = read('oci-pool-mac/OciPool/Features/Login/LoginHeroView.swift');

  // 品牌标志分层令牌（底色 / 边框 / 云朵 / 资源层）
  for (const token of ['--brand-bg', '--brand-border', '--brand-cloud', '--brand-resource']) {
    assert.match(indexHtml, new RegExp(`${token}:`), `index.html 缺少品牌令牌 ${token}`);
    assert.match(classicCss, new RegExp(`${token}:`), `classic.css 缺少品牌令牌 ${token}`);
  }
  for (const fn of ['brandBackground', 'brandBorder', 'brandCloud', 'brandResource']) {
    assert.match(macTheme, new RegExp(`static\\s+func\\s+${fn}\\(`), `AppTheme.swift 缺少品牌函数 ${fn}`);
    assert.match(brandMark, new RegExp(`AppTheme\\.${fn}\\(`), `BrandMarkView 必须通过 AppTheme.${fn} 读取语义配色`);
  }
  assert.match(brandGeo, /static\s+func\s+cloud\(/, 'BrandGeometry 必须共享云朵路径');
  assert.match(brandGeo, /static\s+func\s+resource\(/, 'BrandGeometry 必须共享核心资源菱形路径');

  // 尊重系统「减弱动态效果」
  assert.match(pageAuth, /prefers-reduced-motion:\s*reduce/, 'Web 登录页拓扑动效必须检测 prefers-reduced-motion');
  assert.match(appJsx, /@media\s*\(prefers-reduced-motion:\s*reduce\)/, 'Web 全局样式必须声明 prefers-reduced-motion 降级规则');
  assert.match(loginHero, /accessibilityReduceMotion/, 'Mac 登录拓扑 LoginHeroView 必须尊重 accessibilityReduceMotion');
});

test('实心按钮禁用态必须执行方案 B（软底 + 同色系深字 + 细边框）且禁止对实心白字按钮粗暴施加 opacity: 0.5', () => {
  // Web ui.jsx Button
  const ui = read('oci-server/src/main/resources/static/modern-ui/src/ui.jsx');
  const btnMatch = ui.match(/function\s+Button\s*\([^)]*\)\s*\{[\s\S]*?\n\}/);
  assert.ok(btnMatch, 'ui.jsx 必须定义共享 Button 组件');
  const btnSrc = btnMatch[0];
  assert.match(btnSrc, /solidColor/, 'Web Button 必须识别实心色变体（primary/danger/orange/cyan/info）');
  assert.match(btnSrc, /disabledSolidStyle/, 'Web Button 必须单独处理实心按钮禁用态（方案 B）');
  assert.match(btnSrc, /color-mix\(in srgb,\s*\$\{solidColor\}\s*16%,\s*transparent\)/, 'Web 实心按钮禁用态背景必须采用 16% 柔和强调色软底');
  assert.match(btnSrc, /color-mix\(in srgb,\s*\$\{solidColor\}\s*75%,\s*transparent\)/, 'Web 实心按钮禁用态文字必须反转为高对比同色系文字（严禁半透明白字）');
  assert.match(btnSrc, /disabled\s*&&\s*!disabledSolidStyle\s*\?\s*0\.5\s*:\s*1/, 'Web 实心按钮禁用态必须保持 opacity: 1，严禁叠加 0.5 全局透明');

  // Mac PrimaryButton.swift AppButton
  const macBtn = read('oci-pool-mac/OciPool/Common/Components/PrimaryButton.swift');
  assert.match(macBtn, /if\s+!enabled\s+&&\s+!isLoading/, 'Mac AppButton 必须单独分支处理禁用态（方案 B）');
  assert.match(macBtn, /AppTheme\.sidebarActive\.opacity\(dark\s*\?\s*0\.20\s*:\s*0\.12\)/, 'Mac 主按钮禁用态背景必须使用 0.20 / 0.12 柔和强调色软底');
  assert.match(macBtn, /AppTheme\.sidebarActive\.opacity\(dark\s*\?\s*0\.65\s*:\s*0\.75\)/, 'Mac 主按钮禁用态文字必须反转为强调色（严禁白色）');
  assert.match(macBtn, /AppTheme\.sidebarActive\.opacity\(dark\s*\?\s*0\.35\s*:\s*0\.25\)/, 'Mac 主按钮禁用态必须保留 0.35 / 0.25 主题色细边框');
});

test('下拉浮层脱离文档流、具备三层立体明暗层级与最大高度约束（§3.1 ~ §3.3）', () => {
  // Mac SelectMenu
  const selectMenu = read('oci-pool-mac/OciPool/Common/Components/SelectMenu.swift');
  assert.match(selectMenu, /NSPanel/, 'Mac 下拉必须使用独立 NSPanel 浮层防裁剪与高度抖动');
  assert.match(selectMenu, /panel\.level\s*=\s*\.popUpMenu/, 'Mac 下拉 NSPanel 层级必须为 .popUpMenu');
  assert.match(selectMenu, /var\s+maxPanelHeight:\s*CGFloat\s*=\s*240/, 'Mac 下拉浮层默认最大高度必须约束在 240');
  assert.match(selectMenu, /\.shadow\([\s\S]{0,80}radius:\s*14,\s*y:\s*6\)/, 'Mac 下拉浮层必须提供 radius: 14, y: 6 立体投影');
  assert.match(selectMenu, /private\s+var\s+panelBg:\s*Color/, 'Mac 下拉浮层必须区分双风格明暗背景层');

  // Web CustomDropdown
  const ui = read('oci-server/src/main/resources/static/modern-ui/src/ui.jsx');
  const ddStart = ui.indexOf('function CustomDropdown');
  assert.ok(ddStart > 0, 'ui.jsx 必须定义共享 CustomDropdown');
  const ddSrc = ui.slice(ddStart, ddStart + 12000);
  assert.match(ddSrc, /ReactDOM\.createPortal\(/, 'Web CustomDropdown 必须使用 createPortal 脱离父容器裁切');
  assert.match(ddSrc, /position:\s*'fixed'/, 'Web CustomDropdown 浮层必须使用 fixed 定位防抖动');
  assert.match(ddSrc, /maxHeight:/, 'Web CustomDropdown 必须约束下拉列表最大高度');
});

test('Mac 共享脚手架与新增资源页面全面使用语义令牌，禁止硬编码脱离深浅色的纯白背景', () => {
  for (const rel of [
    'oci-pool-mac/OciPool/Common/Components/PageScaffold.swift',
    'oci-pool-mac/OciPool/Features/BlockStorage/BlockStorageView.swift',
    'oci-pool-mac/OciPool/Features/Network/NetworkView.swift',
    'oci-pool-mac/OciPool/Features/Registry/RegistryView.swift',
  ]) {
    const src = read(rel);
    assert.match(src, /AppTheme\./, `${rel} 必须使用 AppTheme 语义色令牌`);
    assert.doesNotMatch(
      src,
      /\.background\(\s*Color\.white\s*\)/,
      `${rel} 不得硬编码 .background(Color.white) 破坏深色模式与 Claude 暖底视觉`,
    );
  }
});
