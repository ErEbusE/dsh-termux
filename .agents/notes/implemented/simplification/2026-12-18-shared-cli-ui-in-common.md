# Agent Note: 统一 CLI 终端视觉组件到 `lib/common.sh` 并收口边界

Status: implemented

## Problem
仓库内各安装、更新与 staging 脚本此前各自维护终端样式与输出格式：
- `packaging/install.sh` 与 `scripts/update.sh` 各自复制了完整的 DeepSeek Harness 调色板、终端宽度计算、`ui_*` 组件与 `ui_brand_banner`；
- `scripts/setup.sh`、`scripts/install-node.sh`、`scripts/install-dsh.sh`、`scripts/apply-patches.sh`、`scripts/wire-launcher.sh`、`scripts/staging.sh` 仍使用旧版 `==> / !!` 纯文本输出；
- 在初版收口中，还存在单脚本独用函数被塞入 `dsh-ui-embed` 同步块（`ui_progress_bar`/`dump_warn_text` 等）、`ui_render_help` 下沉但硬编码 `update.sh` 子命令、`USE_COLOR` 检测 `[ -t 1 ] || [ -t 2 ]` 导致 stdout 管道混入 ANSI 转义码、嵌套调用重复打印完整品牌横幅与误导性 `Next`、`staging.sh <subcmd> -h` 先打印横幅，以及 `summarize_patch_log` 在两处重复等问题。

## Decision
1. **最小化 `dsh-ui-embed` 单一事实源**：
   - 将共享终端 UI 核心（`DSH_UI_STYLE=1`、调色板、`TERM_COLS`/`RULE_WIDTH`/`RULE_POOL`、`ui_rule`、`ui_header`、`ui_step`、`ui_ok`、`ui_info`、`ui_warn`、`ui_err`、`ui_hint`、`ui_rail`、`dsh_display_path`、`dump_log_on_error`、`ui_brand_banner`）集中维护在 `lib/common.sh` 的 `# dsh-ui-embed-begin` .. `# dsh-ui-embed-end` 区块；
   - `packaging/install.sh` 因需在无 tarball 时通过 `curl | bash` 独立执行，内嵌字节完全一致的同一区块，并由 `tests/static.sh` 校验零漂移及防重定义（覆盖 `ui_rail`、`dsh_display_path`、`dump_log_on_error`）；
   - 将仅 `packaging/install.sh` 使用的下载进度 helpers（`BAR_FULL`、`BAR_EMPTY`、`ui_format_mb`、`ui_progress_bar`、`ui_download_spinner`）移回 `packaging/install.sh`；`dump_warn_text` 移出 embed 区块，留在 `lib/common.sh`；`packaging/install.sh` 的不可写 RC 提示改为复用 `ui_rail >&2`。
2. **收紧单脚本逻辑与 stdout 管道安全**：
   - `USE_COLOR` 判定由 `[ -t 1 ] || [ -t 2 ]` 收紧为 `[ -t 1 ]`，避免 stderr 为 TTY 时管道或命令替换捕获的 stdout 混入 ANSI 转义码；
   - 将仅 `scripts/update.sh` 使用的 `render_styled_help`（及其辅助函数）放回 `scripts/update.sh`，保持 `lib/common.sh` 精简；
   - `ui_rail`、`dump_log_on_error`、`dump_warn_text` 循环统一改为 `while IFS= read -r line || [ -n "$line" ]; do`，避免丢弃无末尾换行的最后一行。
3. **统一编排子阶段输出与交互细节**：
   - 在 `lib/common.sh` 新增 `ui_stage_header`：独立运行输出完整 `ui_header`，被 `setup.sh`/`staging.sh` 以 `DSH_SUBSTAGE=1` 调用时输出轻量 `▸ <title>` 分节头，并抑制子脚本中仅面向独立执行的 `Next`（及 `wire-launcher.sh` 的 `Try`）提示；`setup.sh` 结尾补齐 `Next` 提示；
   - `scripts/staging.sh` 将各子命令的 `ui_header` 移至参数解析之后（`sync_creds` 仅在非 `DSH_SUBSTAGE=1` 时打印），避免 `<subcmd> -h` 泄漏执行横幅及 `staging.sh install` 重复打印横幅；`cmd_status` 符号链接目标补用 `dsh_display_path`；
   - `scripts/wire-launcher.sh` 的 PATH 确认提示补用 `dsh_display_path`；
   - `lib/common.sh` 的 `ask_input` 捕获 validator 输出并用 `ui_warn` + `ui_hint` 呈现，消除纯文本混排；
   - `scripts/install-node.sh` 删除 `v` 前缀归一化前的冗余 `TARBALL` 赋值，验证脚本与日志移至 `$LOG_DIR`，失败时先打 `ui_err` 再用 `dump_log_on_error` 展示错误；
   - 将补丁日志统计抽为 `lib/patches.sh` 的 `dsh_summarize_patch_log`，供 `scripts/apply-patches.sh` 与 `scripts/update.sh` 共同调用。
4. **同步文档与测试**：
   - 更新 `CONTRIBUTING.md` 与 `assets/generate.py` 注释指向 `lib/common.sh`；
   - 在 `tests/static.sh` 扩展共享 UI helper 防重定义清单；
   - 在 `tests/unit.sh` 新增 `ui_rail` 无末尾换行、`dsh_summarize_patch_log`、`staging.sh <subcmd> -h` 无 stdout 泄漏、`DSH_SUBSTAGE=1` 轻量分节头、stdout 管道连接 TrueColor PTY stderr 不泄漏 ANSI、以及新版 `packaging/install.sh` 安装旧版无 `ui_*` `lib/common.sh` tarball 的向后兼容测试。

```mermaid
flowchart LR
  C["lib/common.sh\n(dsh-ui-embed + ui_stage_header + ask_*)"]
  P["lib/patches.sh\n(dsh_summarize_patch_log)"]
  I["packaging/install.sh\n(verbatim embed + download progress)"]
  U["scripts/update.sh\n(render_styled_help + dump_warn_text)"]
  O["scripts/setup.sh · staging.sh\n(DSH_SUBSTAGE=1 编排)"]
  S["scripts/install-node · install-dsh\napply-patches · wire-launcher"]
  T["tests/static.sh · unit.sh\n(零漂移 / 管道安全 / 旧 tarball 兼容)"]

  C -. "字节同步校验" .-> I
  C --> U
  C --> O
  C --> S
  P --> U
  P --> S
  O -- "DSH_SUBSTAGE=1" --> S
  T --> C
  T --> I
  T --> S
```

## Alternatives considered
1. **在 `lib/common.sh` 中保留 `ui_render_help` 并泛化给所有脚本复用**：因目前仅 `scripts/update.sh` 使用 `# help-begin`/`# help-end` 语法且硬编码其子命令名，按用户确认迁回 `scripts/update.sh` 以避免公共库承载单脚本专属代码。
2. **保留 `USE_COLOR` 为 `[ -t 1 ] || [ -t 2 ]`**：虽可让重定向 stdout 时 stderr 仍着色，但会导致 `cmd | grep` 或 `$(cmd)` 在交互终端中污染 stdout；按用户确认收紧为 `[ -t 1 ]`。
3. **继续将下载进度 helpers 与 `dump_warn_text` 放在 `dsh-ui-embed` 中**：会增加两侧必须手动字节同步的死代码面，因此仅保留双方真正共用的最小核心（含兼容旧 tarball 的 `ui_brand_banner`）。
4. **移除 `packaging/install.sh` 的内嵌 UI 块**：`curl | bash` 启动阶段尚未下载任何 tarball，无法从磁盘 `source lib/common.sh`，必须保留内嵌核心块。

## Consequences
- **收益**：消除 `update.sh` 与 `install.sh` 间核心 UI 的重复维护；`scripts/` 全部统一为 DeepSeek Harness 视觉语言；管道输出不再混入 ANSI 转义码；`setup.sh` 与 `staging.sh install` 嵌套输出更清爽且不再出现误导性 `Next`；补丁摘要逻辑与日志文案同源；`dsh-ui-embed` 体积与同步成本显著收窄。
- **约束**：改动 `lib/common.sh` 中 `dsh-ui-embed` 区块时必须同步更新 `packaging/install.sh` 对应区块，否则 `tests/static.sh` 失败。
- **验证**：已实跑 `bash tests/run.sh static`（`shellcheck` 19 个脚本无告警、embed 零漂移）、`bash tests/run.sh docs`（30 个相对链接/锚点通过）、`bash tests/run.sh unit`（含新增 pipe-safe、substage、无末尾换行、legacy tarball 兼容用例，全部通过）。
