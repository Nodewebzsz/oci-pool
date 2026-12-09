#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

echo "==> [1/5] 版本单一事实源检查"
python3 tools/sync-version.py --check

echo "==> [2/5] Modern UI 前端构建"
npm --prefix oci-server/modern-ui-build run build

echo "==> [3/5] Node 契约、UI 规范与仓库卫生测试"
node --test tools/*.test.mjs oci-server/modern-ui-build/test/*.test.mjs

echo "==> [4/5] Python 发布与打包脚本单测"
python3 -m unittest discover -s scripts/tests -v

echo "==> [5/5] 后端核心安全与回归测试"
mvn -o -q -pl oci-server test -Dtest=PasswordPolicyResourceTest,IpReputationServiceTest,PanelCorsTest,ClientIpResolverTest

echo "✅ 全部自动化门禁检查通过"
