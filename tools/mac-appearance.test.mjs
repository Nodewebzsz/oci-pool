import assert from 'node:assert/strict';
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import test from 'node:test';

const ROOT = resolve(fileURLToPath(new URL('../', import.meta.url)));

test('Web 与 Mac 共享一致的双界面风格与 6 色强调色键集', () => {
  const webAppearance = readFileSync(
    resolve(ROOT, 'oci-server/src/main/resources/static/modern-ui/src/appearance.js'),
    'utf8',
  );
  const macStyle = readFileSync(
    resolve(ROOT, 'oci-pool-mac/OciPool/Supporting/AppDesignStyle.swift'),
    'utf8',
  );
  const macPrefs = readFileSync(
    resolve(ROOT, 'oci-pool-mac/OciPool/Supporting/AppearancePreferences.swift'),
    'utf8',
  );

  for (const style of ['claude', 'classic']) {
    assert.match(webAppearance, new RegExp(`['"]${style}['"]`), `Web 缺少界面风格 ${style}`);
    assert.match(macStyle, new RegExp(`case\\s+${style}\\b`), `Mac 缺少界面风格 ${style}`);
  }
  for (const accent of ['coral', 'green', 'cyan', 'violet', 'orange', 'blue']) {
    assert.match(webAppearance, new RegExp(`\\b${accent}:`), `Web 缺少强调色 ${accent}`);
  }
  assert.match(webAppearance, /claude:\s*'coral'/);
  assert.match(webAppearance, /classic:\s*'green'/);
  assert.match(macPrefs, /coral/);
  assert.match(macPrefs, /green/);
});

test('Mac 外观偏好迁移与图标规范通过 Swift 原生可执行验证', { skip: process.platform !== 'darwin' }, () => {
  const dir = mkdtempSync(join(tmpdir(), 'oci-mac-appearance-'));
  try {
    const bin = join(dir, 'verify-appearance');
    const i18nStub = join(dir, 'i18n-stub.swift');
    writeFileSync(i18nStub, 'func L(_ text: String) -> String { text }\n');
    const compile = spawnSync(
      'swiftc',
      [
        '-module-cache-path', join(dir, 'cache'),
        i18nStub,
        resolve(ROOT, 'oci-pool-mac/OciPool/Supporting/AppDesignStyle.swift'),
        resolve(ROOT, 'oci-pool-mac/OciPool/Supporting/AppearancePreferences.swift'),
        resolve(ROOT, 'oci-pool-mac/verify-appearance.swift'),
        '-o', bin,
      ],
      { encoding: 'utf8', timeout: 120000 },
    );
    assert.equal(compile.status, 0, `swiftc 编译 verify-appearance 失败:\n${compile.stderr}`);

    const run = spawnSync(bin, [], { encoding: 'utf8', timeout: 30000 });
    assert.equal(run.status, 0, `verify-appearance 执行失败:\n${run.stderr}`);
    assert.match(run.stdout, /Appearance checks passed/);

    const iconCheck = spawnSync(
      'swift',
      [
        '-module-cache-path', join(dir, 'cache'),
        resolve(ROOT, 'oci-pool-mac/verify-icon.swift'),
        resolve(ROOT, 'oci-pool-mac/OciPool/Assets.xcassets/AppIcon.appiconset/icon_1024.png'),
      ],
      { encoding: 'utf8', timeout: 120000 },
    );
    assert.equal(iconCheck.status, 0, `verify-icon.swift 校验失败:\n${iconCheck.stderr}\n${iconCheck.stdout}`);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});
