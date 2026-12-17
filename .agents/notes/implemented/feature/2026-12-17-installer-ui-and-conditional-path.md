# Agent Note: 安装脚本视觉升级与多 Shell 运行期条件 PATH 写入

Status: implemented

## Problem

原有 `packaging/install.sh` 与 `scripts/wire-launcher.sh` 存在以下体验与工程不足：

1. **PATH 写入缺少运行期去重保护**：两处脚本均硬编码向 `~/.bashrc` 追加无条件的 `export PATH="$BIN_DIR:$PATH"`。当用户反复 `source ~/.bashrc`、嵌套启动子 Shell，或环境中已通过其他配置包含 `~/.local/bin` 时，会反复产生重复 PATH 条目；同时未适配 `zsh`、`fish`、`sh`/`ash` 等常见 Termux Shell，也未提供 `--no-modify-path` 开关。
2. **Release 一键安装器体验与健壮性偏基础**：旧版 `packaging/install.sh` 仅输出纯文本日志、无下载进度反馈；管道模式（`curl ... | bash`）强制要求额外传 `-s -- -y`；且交互模式在确认前直接覆盖 `$PREFIX/lib/common.sh`，若用户中止安装可能误删已有目录中的 `lib/`。

## Decision

1. **在 `lib/common.sh` 沉淀多 Shell 运行期条件 PATH 公共能力**：
   - 新增 `dsh_display_path`、`dsh_format_path_expr`、`dsh_detect_shell_rc`、`dsh_render_path_snippet` 与 `dsh_ensure_path_in_rc`，作为 `packaging/install.sh` 与 `scripts/wire-launcher.sh` 的单一事实源。
   - 根据 `DSH_SHELL` / `SHELL` 自动识别目标配置文件：`bash` -> `~/.bashrc`、`zsh` -> `${ZDOTDIR:-$HOME}/.zshrc`、`fish` -> `${XDG_CONFIG_HOME:-$HOME/.config}/fish/config.fish`、`ash` -> `~/.ashrc` 或 `~/.profile`、`sh`/`dash` -> `~/.profile`。
   - **始终写入运行期条件判断块**（不在安装时因当前 `$PATH` 恰好包含 `~/.local/bin` 而跳过写入），仅通过 `# dsh-termux` 标记保证重复安装幂等：
     - POSIX Shell（`bash`/`zsh`/`sh`/`ash`/`dash`）写入 `case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) export PATH="$HOME/.local/bin:$PATH" ;; esac`（位于 `$HOME` 外的自定义 `--bin` 路径按字面路径输出）。
     - `fish` 写入 `if not contains -- "$HOME/.local/bin" $PATH` / `set -gx PATH "$HOME/.local/bin" $PATH` / `end`。
2. **统一 `scripts/wire-launcher.sh` 的 PATH 写入路径**：
   - 移除硬编码 `~/.bashrc` 与无条件 `export PATH`，改为调用 `dsh_detect_shell_rc` 与 `dsh_ensure_path_in_rc`，保留原有经典日志风格与交互提示。
3. **升级 `packaging/install.sh` 视觉风格与安装健壮性**：
   - 融合 DeepSeek Harness 官网（`deepseek.com/harness`）视觉色板（`#3964fe` / `#5686fe` / `#7aaaff` / `#b7c8fe` 品牌蓝与中性灰阶、`#41c977` / `#dd8629` / `#fa423e` 状态色及 `Agent = Model + Harness` 标语）与 OpenCode CLI 的像素半块字标及流式下载体验，支持 TrueColor -> 256 色 -> 16 色 -> `NO_COLOR`/非 TTY 自动降级，并根据终端列宽动态缩放分隔线、进度条与完成页锁排（兼容 Termux 竖屏窄终端）。
   - 下载阶段在 TTY stderr 下通过后台 `curl -D <headers>` + 0.1s 轮询实现重定向感知的 DeepSeek 蓝渐变进度条（`■`/`･`）与连接态 Braille 旋转指示器，并在 `EXIT`/`INT`/`TERM` 陷阱中安全恢复光标并清理 `$TMPDIR` 下临时目录（绝不使用 `/tmp`）。
   - 支持 `curl -fsSL .../install.sh | bash` 管道模式自动确认（保留 `-y`/`--yes` 完全兼容），新增 `--no-modify-path` 参数；解包前先校验 tarball 完整性与必需成员，交互确认前备份已有 `$PREFIX/lib/common.sh` 以便中止时无损回滚；保留对旧版未含 `dsh_ensure_path_in_rc` tarball 的降级兼容分支。
4. **同步文档与测试契约**：
   - 更新 `README.md` 与 `README.en.md` 的一键安装命令与多 Shell 条件 PATH 说明。
   - 在 `tests/static.sh` 增加 `dsh_ensure_path_in_rc` 委托契约检查；在 `tests/unit.sh` 新增条件 PATH 单元测试（覆盖安装期已在 PATH 仍写入、`bash`/`sh` 运行期首次/二次 source/中间位/前缀碰撞、`zsh`/`fish`/`sh` 路由、外部路径与幂等性）及 `packaging/install.sh` 离线 mock 端到端测试。

## Alternatives considered

1. **安装期判断 `$PATH` 是否已含 `~/.local/bin`，存在则跳过写入（OpenCode 原脚本做法）**：
   - 未采用。若用户在临时修改过 `PATH` 的会话中安装，会漏写持久化配置；而在未包含 `PATH` 时又会退化为无条件 `export`，导致多次 `source` 或嵌套 Shell 重复叠加 `PATH`。采用运行期条件判断块可同时兼顾持久化与零重复。
2. **仅修改 `packaging/install.sh`，保留 `scripts/wire-launcher.sh` 原样**：
   - 未采用。会导致 Release 安装与仓库本地安装两条路径写入格式分叉；将逻辑抽入 `lib/common.sh` 后两处行为完全一致且可被 `tests/unit.sh` 直接单测。
3. **沿用 `mkfifo` + `sed -u` 解析 `curl --trace-ascii`（OpenCode v1 做法）**：
   - 未采用。FIFO 与 `sed -u` 在不同 BusyBox/Termux 环境下更易出现缓冲或阻塞问题；改用 `curl -D <headers>` + `stat`/`wc` 定时轮询（类似 OpenCode v2）更稳健，且通过拆分 `-D` 与 stderr 避免了错误日志混入响应头。
4. **管道模式继续强制要求传 `-y`**：
   - 未采用。`install.sh` 不触碰 `~/.dsh/` 且解包前已校验 tarball 完整性，管道模式自动启用确认符合 `curl ... | bash` 主流心智，同时保留 `-y`/`--yes` 与 `--no-modify-path` 满足显式控制和向后兼容。

## Consequences

- **直接收益**：一键安装命令更简洁（无需强制 `-s -- -y`），Termux 竖屏与宽屏下具备清晰、现代的 DeepSeek 视觉反馈与实时下载进度；多 Shell 下写入的 `PATH` 均具备运行期去重保护且不破坏 `tests/static.sh` 与 `packaging/package-runtime.sh smoke` 契约。
- **后续约束**：卸载指引对应的是删除 Shell RC 中带 `# dsh-termux` 标记的整个条件判断块（4~5 行），而非单行 `export`；新增 `lib/common.sh` 公共函数须继续保持 ShellCheck 0.12 零告警及 `tests/unit.sh` 回归覆盖。
