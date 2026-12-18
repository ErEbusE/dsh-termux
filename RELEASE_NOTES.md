<!--
发版说明（Release Notes）：
- 推送 `release` 分支或手动触发 `release.yml` 时，CI 会自动剥离本注释块并将正文置于 GitHub Release 顶部。
- `workflow_dispatch` 传入 `notes` 时会优先覆盖本文件。
- 每次发版前由维护者或 Agent 更新本文件即可（仅记录自上一正式版以来的增量变更）。
-->

### 主要变更

- **修复 `dsh update patches` 自覆写脚本导致的末尾语法报错**：
  - 在 `lib/common.sh` 新增原子安装原语（`dsh_atomic_install_file`、`dsh_atomic_install_dir`、`dsh_install_machinery`），并统一收口 `scripts/update.sh`、`scripts/setup.sh` 与 `scripts/staging.sh` 的运行时文件写入：单文件经同目录临时目录暂存后 `mv -f` 原子换新 inode，`patches/` 目录切换失败自动回滚，避免 `cp` 原地覆写正在执行的 Bash 脚本导致读出新文件尾部残段。
  - `scripts/update.sh` 末尾子命令调度收口为单个复合块（`{ case ... esac; exit $?; }`），确保 Bash 在执行任何自更新前已完成整本解析并在块内退出；同时在 `cmd_patches` 调用 `rewrite_launcher` 前于父 Shell 重载新版 `lib/common.sh`，保证交互终端（TTY）下新包装器模板即时生效。
- 内置 `@deepseek-ai/dsh` 维持 `0.3.0-rc.4`。

### 升级注意

- **Node.js `26.x < 26.15.1` 用户**：受 CVE-2026-143945 影响，请执行 `dsh update node -y`（或 `-v 26.15.1`）升级后重启正在运行的 `dsh web`；使用内置 LTS `24.23.0` 的用户不受影响。
- **从 `v2.1.x` 通过 `dsh update patches` 升级**：因旧版 `update.sh` 存在原地覆写缺陷，本次升级完成提示后末尾仍可能出现一次无害的语法报错（升级本身已完成；也可改用 `dsh update` 更新）。升级至本版本（或从 `v2.2.0` 升级）后该问题彻底消除。
