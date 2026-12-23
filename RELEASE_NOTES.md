<!--
发版说明（Release Notes）：
- 推送 `release` 分支或手动触发 `release.yml` 时，CI 会自动剥离本注释块并将正文置于 GitHub Release 顶部。
- `workflow_dispatch` 传入 `notes` 时会优先覆盖本文件。
- 每次发版前由维护者或 Agent 更新本文件即可（仅记录自上一正式版以来的增量变更）。
-->

### 修复（v3.1.2）

- **修复 `dsh web` 与侧边栏终端显示 UTC 时区的问题**：
  - `lib/common.sh`（`write_dsh_wrapper` 与 `run_glibc_node`）将 `/data/data/com.termux/files/usr/glibc/bin` 从 `PATH` 前置改为**追加到末尾**，避免 glibc `coreutils`/`util-linux`（如 `glibc-runner` 默认 `Recommends` 带来的 `date`）覆盖 Termux bionic 命令，让 `date`、`bash`、`curl` 等用户态工具优先走 Termux 原生 bionic（正确对接 Android 时区库与 `netd`）；`node`/`dsoffice` 已通过 patched ELF interpreter 直接加载 glibc 库，`glibc/bin` 专属命令仍可在末尾兜底命中。
  - 启动器在未显式设置 `$TZ` 时自动从 `getprop persist.sys.timezone`（回退 `/system/bin/getprop`）读取 IANA 时区并导出到 `TZ`（保留外部显式传入的 `$TZ`），修复 glibc Node.js `Date`/`Intl`、Agent 本地日期及 `schedule` 定时任务按 UTC 偏移的问题。

### 升级提示

- 已有 `v3.x` 用户可直接运行 `dsh update patches` 并重启 `dsh web` 刷新启动器即可生效（本地 `*-glibc` 包无需调整）。
