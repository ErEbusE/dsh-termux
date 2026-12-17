# Agent Note: 更新脚本（update.sh）DeepSeek Harness 视觉与交互升级

Status: implemented

## Problem

`packaging/install.sh` 升级为 DeepSeek Harness × OpenCode CLI 视觉风格后，日常更新入口 `scripts/update.sh`（`dsh update` / `dsh update patches` / `dsh update check`）仍停留在早期的纯文本 `==>` 输出模式，存在以下体验落差：

1. **视觉风格割裂**：缺少统一的品牌蓝配色体系、步骤对齐排版、交互菜单状态标注及窄屏适配。
2. **慢操作缺少实时反馈且日志冗长**：查询 GitHub Release / npm registry 时终端静默等待；`npm install` 与 19 个 Android 补丁的应用/回退逐行刷屏，在手机 Termux 竖屏上淹没关键结果。
3. **临时目录清理分散**：`cmd_patches` 局部注册 `EXIT` trap，`auto_refresh_machinery` 手动清理并在自更新 `exec` 前未统一收口。

## Decision

1. **统一 DeepSeek Harness × OpenCode CLI 视觉体系（独立自包含于 `scripts/update.sh`）**：
   - 采用与 `packaging/install.sh` 完全一致的官网色板（`#3964fe` / `#5686fe` / `#7aaaff` / `#b7c8fe` 品牌蓝、`#f9fafb` / `#cfd3d6` / `#81858c` / `#61666b` 中性灰阶及语义状态色），支持 TrueColor -> 256 色 -> 16 色 -> `NO_COLOR`/非 TTY 自动降级。
   - 严格保留 `# help-begin` / `# help-end` 哨兵注释区块与 `usage()` 零改动，确保 `tests/static.sh` 帮助契约完全通过。
2. **引入统一临时目录清理与 TTY Braille 旋转指示器（`run_with_spinner`）**：
   - 使用 `make_work_dir`（位于 `${TMPDIR:-$HOME/.cache/dsh-termux}`，不使用 `/tmp`）统一登记临时目录，`cleanup()` 在 `EXIT`/`INT`/`TERM` 及自更新 `exec` 前统一终止后台进程、恢复隐藏光标并清理临时目录。
   - TTY 下以 DeepSeek 蓝 Braille 旋转指示器 + 内置 `$SECONDS` 耗时收拢慢操作（远程版本查询、`npm install`、补丁回退与应用、ELF 校验）：成功时输出精简摘要（如 `applied N, skipped M (N markers verified)`、`@deepseek-ai/dsh@<ver> (Ns)`）；失败时通过 `dump_log_on_error` 完整回显日志并高亮错误行。
   - 保持 `lib/patches.sh` 输出不变，避免影响 CI（`patch-matrix.sh`、`build-runtime.sh`）的详尽诊断日志。
3. **按子命令分层设计展示密度**：
   - `dsh update check`：展示精简版本状态面板（本地 vs 最新 Release 标记 `up to date` / `update available`，npm dist-tags 标注 `(installed)`）。
   - `dsh update` 与 `dsh update patches`（发生实际更新时）：完成后展示与 `packaging/install.sh` 同款的垂直蓝渐变像素半块 `dsh` 徽标与 `old -> new` 版本跃迁（`>= 50` 列左右分栏，`< 50` 列自动竖排堆叠）；交互式版本菜单在 `stderr` 上清晰标注 `(installed)` 与 `(below floor)`。
4. **补充离线端到端回归测试**：
   - 在 `tests/unit.sh` 新增第 11 组 `scripts/update.sh` 离线 mock E2E 测试，覆盖 `check`、`patches --from`（无变更跳过与升级应用补丁校验）及支持下限拒绝路径。

## Alternatives considered

1. **将终端配色与 spinner 逻辑下沉到 `lib/common.sh`**：
   - 未采用。`lib/common.sh` 同时被 `scripts/setup.sh`、`scripts/staging.sh`、`tests/unit.sh` 等无视觉依赖脚本引入，将终端探测和全局 trap 注入 `lib/common.sh` 会引入隐式副作用；且 `packaging/install.sh` 需在解包 `lib/common.sh` 前渲染首屏。保持 `scripts/update.sh` 视觉层自包含边界更清晰。
2. **保留 `npm install` 与逐条补丁应用实时刷屏输出**：
   - 未采用。Termux 手机竖屏可视行数有限，19 个补丁的逐条 `OK` / `skipped` 与 `npm warn` 会将关键版本跃迁和启动提示挤出屏幕。采用“成功精简摘要 + 失败完整回显”兼顾了可读性与可排障性。
3. **在 `dsh update check` 也展示大号像素 `dsh` 徽标**：
   - 未采用。`check` 是高频轻量只读查询，紧凑面板信息密度更高，大号像素徽标保留给实际完成升级的 `dsh update` / `dsh update patches`。

## Consequences

- **直接收益**：`install.sh` 与 `update.sh` 拥有一致的品牌视觉与窄屏适配体验；长耗时步骤拥有实时进度与计时反馈，不再刷屏或静默卡顿；临时目录与终端光标在异常中断和自更新 `exec` 路径下均能安全回收。
- **后续约束**：`scripts/update.sh` 的 `# help-begin` / `# help-end` 区块与 `lib/patches.sh` 的日志关键句式（`OK (patch matches the installed version)`、`-- skipped:`、`OK marker present:`、`==> Reversed `）构成摘要提取契约，若调整 `lib/patches.sh` 文案需同步维护 `summarize_patch_log` 与 `tests/unit.sh`。
