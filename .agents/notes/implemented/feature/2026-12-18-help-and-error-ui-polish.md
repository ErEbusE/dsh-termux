# Agent Note: 安装器与更新器帮助页、错误左轨与交互提示视觉统一

Status: implemented

## Problem

在完成 `packaging/install.sh` 与 `scripts/update.sh` 主流程视觉升级后，边缘路径仍存在多处体验割裂：

1. **帮助输出未视觉化**：`dsh update help` / `-h` 直接输出带原始 `# ` 注释前缀的纯文本，`install.sh -h` 亦无色彩区分，在手机窄屏下不易扫描选项与占位符。
2. **错误与警告样式不统一**：`ui_err` 缺少与 `ui_ok`/`ui_info`/`ui_warn` 一致的 11 字符标签列；`dsh_floor_refusal`、`dsh_warn_removed_agent_loop_agents`、`curl`/`tar`/`configure_glibc_node` 等输出直接以原始文本或 `!! ` 形式裸露；`update.sh` 遇到未知参数时打印帮助后以退出码 `0` 退出。
3. **确认提示错位**：`lib/common.sh` 中的 `ask_yes_no` 在 `-y` 模式下输出 3 空格缩进的 `[auto-yes] ...`（且包含未缩写的长绝对路径），与 DeepSeek Harness 布局不对齐。

## Decision

1. **帮助输出单源双模渲染**：
   - `scripts/update.sh` 保持 `# help-begin`..`# help-end` 注释区块为唯一文案源：非 TTY / `NO_COLOR` 下仍原样输出以严格满足 `tests/static.sh` 哨兵 diff 契约；交互 TTY 下以纯 Bash 渲染器剥离 `# ` 前缀、添加 `Updater Help` 页眉与 `▸` 分节标题，按命令/子命令/选项/占位符/行内代码分级着色，并在 `< 68` 列自动折行。
   - `packaging/install.sh` 同步新增 `usage_styled`（`Installer Help`），非 TTY 下保持 `usage_plain`。
2. **统一错误行、左轨日志与修复提示**：
   - 将两处 `ui_err` 统一为 `<Label> <Message>` 11 字符标签对齐，新增 `ui_hint`（`     ╰  ...`）与左轨日志回显 `dump_log_on_error`（`     │  ...`，自动剥离 `!! ` 前缀并高亮 `npm error`/`ERR!`/`curl:`/`error:`/`FAIL`）。
   - `scripts/update.sh` 将 `dsh_floor_refusal` 与 `dsh_warn_removed_agent_loop_agents` 纳入红/琥珀色左轨块；`npm install` 发生 `EIDLETIMEOUT`/`ETIMEDOUT`/`ECONNRESET` 时追加 `npm_config_maxsockets=6` 重试建议；未知参数统一输出两行错误提示并以退出码 `1` 退出。
   - `packaging/install.sh` 捕获 `curl`、`tar`、`configure_glibc_node` 与 `configure_glibc_app_binaries` 输出，成功时保持静默整洁，失败时经 `dump_log_on_error` 回显。
3. **可选视觉化 `ask_yes_no`（向后兼容）**：
   - 在 `lib/common.sh` 的 `ask_yes_no` 中引入可选 `DSH_UI_STYLE=1` 分支（默认 `0`，不影响 `setup.sh` / `wire-launcher.sh` / `staging.sh`）：`-y` 输出对齐的 `·  Auto-yes`，交互提示使用 DeepSeek 蓝 `?` 与柔灰 `[Y/n]:`。
4. **补充 PTY 回归测试**：
   - 在 `tests/unit.sh` 新增 TrueColor PTY 测试覆盖 `update.sh -h` / `help`、`install.sh -h`、未知参数退出码 `1` 与红色高亮，以及版本下限拒绝的 `✕` + `│` 左轨渲染。

## Alternatives considered

1. **在 `scripts/update.sh` 中另写一份独立的彩色帮助字符串**：
   - 未采用。与 `# help-begin`..`# help-end` 维护两份文案容易漂移；直接解析哨兵区块可零重复且永不偏离契约。
2. **直接修改 `lib/common.sh` 中 `dsh_floor_refusal` / `dsh_warn_removed_agent_loop_agents` 嵌入 ANSI 颜色**：
   - 未采用。`lib/common.sh` 被 `tests/unit.sh` 与无色彩脚本直接调用，在调用方（`update.sh`）统一做左轨包装既保持库函数纯净，又兼容所有现有单测。
3. **无条件改写 `ask_yes_no` 的默认输出格式**：
   - 未采用。通过 `DSH_UI_STYLE=1` 显式开启可避免对 `setup.sh` / `wire-launcher.sh` / `staging.sh` 产生未预期的风格混杂。

## Consequences

- **直接收益**：安装器与更新器的成功路径、帮助页、确认提示、警告块与全部错误路径形成一致的 DeepSeek Harness 终端视觉体验；未知参数返回正确非零退出码；CI 契约与既有脚本零破坏。
- **后续约束**：在 `packaging/install.sh` 与 `scripts/update.sh` 中新增错误输出时应统一使用两参数 `ui_err <Label> <Message>` 配合 `dump_log_on_error` / `ui_hint`。
