<!--
发版说明（Release Notes）：
- 推送 `release` 分支或手动触发 `release.yml` 时，CI 会自动剥离本注释块并将正文置于 GitHub Release 顶部。
- `workflow_dispatch` 传入 `notes` 时会优先覆盖本文件。
- 每次发版前由维护者或 Agent 更新本文件即可。
-->

### 主要变更

- 适配 `@deepseek-ai/dsh` `0.2.3-alpha.4`（`alpha`）：上游将原子文件发布抽离至 `@deepseek-ai/dsh-util-file-operations`，新增条件补丁 `dsh-util-file-operations-link-fallback.patch`，并将 `dsh-fs-local-link-fallback.patch` 改为条件应用，同时兼容 `0.2.2-rc.5`（`latest`）至 `0.2.3-alpha.4+`。
- 修复离线 `-p` 安装模式下 `EXIT` trap 在 `set -e` 下误返回非零退出码的问题。
- 更新真机探针（`tests/probes.sh`）覆盖 `dsh-util-file-operations`；中英文 README 补充 `termux-glibc-nss-netd`（Android `netd` / VPN FakeIP 解析修复）说明与推荐。
