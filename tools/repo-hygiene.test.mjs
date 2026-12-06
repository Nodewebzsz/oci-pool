import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import test from 'node:test';

const ROOT = resolve(fileURLToPath(new URL('../', import.meta.url)));

test('仓库已追踪文件不含敏感私钥、环境配置、构建产物或系统垃圾文件', () => {
  const res = spawnSync('git', ['ls-files'], { cwd: ROOT, encoding: 'utf8' });
  assert.equal(res.status, 0, res.stderr);
  const files = res.stdout.split('\n').filter(Boolean);

  const forbiddenPatterns = [
    /(?:^|\/)\.DS_Store$/,
    /(?:^|\/)gitleaks\.sarif$/,
    /\.(?:pem|key|p12|jks)$/,
    /(?:^|\/)\.env(?:\..+)?$/,
    /(?:^|\/)node_modules\//,
    /(?:^|\/)target\//,
  ];
  const violations = files.filter(f => {
    if (f.endsWith('.env.example')) return false;
    return forbiddenPatterns.some(re => re.test(f));
  });
  assert.deepEqual(violations, [], `存在禁止入库的文件: ${violations.join(', ')}`);
});

test('面向人类的公开文档相对链接有效且不含本机私有绝对路径', () => {
  const publicDocs = [
    'README.md',
    'README.en.md',
    'CONTRIBUTING.md',
    'Contributing.en.md',
    'docs/public-deployment-upgrade.md',
  ];
  for (const doc of publicDocs) {
    const abs = resolve(ROOT, doc);
    assert.ok(existsSync(abs), `缺少公开文档 ${doc}`);
    const text = readFileSync(abs, 'utf8');
    assert.doesNotMatch(text, /file:\/\/\/Users\/|\/Users\/[A-Za-z0-9._-]+\//, `${doc} 不得包含本机绝对路径`);

    for (const match of text.matchAll(/\]\((\.[^)#\s]+\.md)(?:#[^)]*)?\)/g)) {
      const target = resolve(dirname(abs), match[1]);
      assert.ok(existsSync(target), `${doc} 存在失效相对链接: ${match[1]}`);
    }
  }
});

test('VERSION 与三端版本配置保持同步', () => {
  const res = spawnSync('python3', [resolve(ROOT, 'tools/sync-version.py'), '--check'], {
    cwd: ROOT,
    encoding: 'utf8',
  });
  assert.equal(res.status, 0, `sync-version.py --check 失败:\n${res.stderr}`);
});
