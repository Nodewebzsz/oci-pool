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

test('Agent 面向文档受字节预算约束且禁止历史死文档与重复矩阵回潮', () => {
  const agentsBytes = readFileSync(resolve(ROOT, 'AGENTS.md')).byteLength;
  assert.ok(
    agentsBytes <= 1200,
    `AGENTS.md 当前为 ${agentsBytes} 字节，超出 1200 字节上限；可执行规则请写入 tools/*.test.mjs 而非追加散文`,
  );

  const res = spawnSync('git', ['ls-files', '*.md', '*.mdc'], { cwd: ROOT, encoding: 'utf8' });
  assert.equal(res.status, 0, res.stderr);
  const trackedMarkdown = res.stdout.split('\n').filter(Boolean);

  // 允许入库的 Markdown 白名单：人类公开文档、第三方 vendor 说明、以及经消融实验实证保留的根 AGENTS.md
  const allowedExact = new Set([
    'AGENTS.md',
    'README.md',
    'README.en.md',
    'CONTRIBUTING.md',
    'Contributing.en.md',
    'docs/public-deployment-upgrade.md',
  ]);
  const unexpectedDocs = trackedMarkdown.filter(
    f => !allowedExact.has(f) && !f.includes('/vendor/'),
  );
  assert.deepEqual(
    unexpectedDocs,
    [],
    `发现未在白名单内的非结构化文档（请先可执行化或走消融评估再决定是否保留）: ${unexpectedDocs.join(', ')}`,
  );
});
