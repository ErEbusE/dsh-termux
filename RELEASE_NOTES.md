<!--
发版说明（Release Notes）：
- 推送 `release` 分支或手动触发 `release.yml` 时，CI 会自动剥离本注释块并将正文置于 GitHub Release 顶部。
- `workflow_dispatch` 传入 `notes` 时会优先覆盖本文件。
- 每次发版前由维护者或 Agent 更新本文件即可。
-->

### 主要变更

- 适配 `@deepseek-ai/dsh` `0.2.2-rc.5`（`latest`/`next`）与 `0.2.3-alpha.3`（`alpha`），含拆分认证 `SameSite=Lax`、Android 跨站顶层导航放行、SQLite/LiveShare 硬链接回退、默认 `PATH` `bash` 及 `dsoffice` ELF 修复。
- 升级内置 Node.js LTS 至 `24.23.0`（引擎校验 `^24.22.3 || >=26.13.1`），npm 支持下限提升至 `0.2.2-rc.5`。
- 重构运行时目录为 `~/.local/opt/dsh-termux/`（`bin/`、`node/`、`app/`、`lib/`、`scripts/`、`patches/`、`cache/`）；安装旧目录 `~/.local/opt/dsh-termux-runtime` 的用户建议用新安装器重装（`~/.dsh` 数据不受影响）。
- 重写 `dsh update` 为清晰子命令：`dsh update` / `dsh update patches` / `dsh update check`。
- 新增 `scripts/staging.sh` 支持独立试用环境 `dsh-staging`（`~/.dsh-staging`）。
