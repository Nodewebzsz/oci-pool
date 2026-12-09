# Agent 工作规范

- **跨端 UI 同步**：用户侧 UI / 交互变更默认同时覆盖 Web（`oci-server/src/main/resources/static/modern-ui/src/`，改动后执行 `npm --prefix oci-server/modern-ui-build run build` 更新 `dist/`）与 macOS 原生客户端（`oci-pool-mac/OciPool/Features/`），适配 Claude / 经典与深浅色语义令牌，并保留各平台原生布局与交互习惯。
- **本地预览隔离**：macOS 本地预览须构建到 `.build/ui-preview` 并改用独立 Bundle ID `com.nodewebzsz.ocipool.ui-dev`，避免覆盖 `/Applications/OciPool.app` 及正式偏好；Web 本地开发服务使用 `deploy/docker-compose.dev.yml`（端口 `19856` / `19857`）。
- **验证与发布边界**：提交前运行 `bash tools/ci-check.sh`；未收到明确发布/推送指令时，不执行 `git push` 或 `scripts/release_local.sh`。
