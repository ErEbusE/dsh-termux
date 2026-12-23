# Agent Note: 默认内置 dsh 0.4.0-alpha.1、Node.js 24.24.0、窄屏帮助排版与迁移提示边界收敛

Status: implemented

## Problem

在 `v3.0.0` 完成补丁引擎重构并经过真机实际使用验证后，仍存在以下几处体验与版本配置问题需要收敛，为后续 `v3.1.0` 发版做准备：

1. **默认内置版本滞后**：`DSH_VERSION` 仍指向 `@deepseek-ai/dsh@0.3.0-rc.4`，而 `0.4.0-alpha.1` 已在真机验证可用；`NODE_VERSION` 仍停在 `24.23.0`，未包含 `2026-12-07` 发布的 Node.js 安全更新版 `24.24.0`（`security: true`）。
2. **`dsh update -h` / `install.sh -h` 未适配 Termux 窄屏**：终端宽度探测未读取 `/dev/tty` 的 `stty size`，且帮助渲染仅在单行超长时简单换行，多行 `Subcommands` 描述与长命令在 40–60 列下会回绕到第 0 列并出现锯齿断行。
3. **`dsh_warn_v04_migrations` 重复提示**：仅判断目标版本 `>= 0.4.0-alpha.1` 与磁盘文件状态，导致已经是 `0.4.x` 的用户升级到下一个 `0.4.x` 版本时仍可能看到跨代迁移提示。
4. **文档表述存在歧义与冗余**：`README.md` / `README.en.md` 首段容易让人误解安装的是 Node.js 还是 `dsh`，且对 `dsh update` 重复强调“无需克隆仓库”；`--force` 说明也未覆盖 `dsh` 降级放行语义。
5. **旧版过渡兼容包策略确认**：需评估是否拆出 `dsh-termux-patches-v3.tar.gz` 双资产方案。

## Decision

1. **维持单资产 `dsh-termux-patches.tar.gz` 与兼容桩长期保留**：
   - 保持 `patches/compat-v2.patch` 与 `lib/patches.sh` 中的单条 `DSH_PATCH_SET` 存根，不拆分 `dsh-termux-patches-v3.tar.gz` 双资产。该存根体积约 200B、零运行时分支开销，且不给 `v3+` 客户端引入永久 `-v3` 文件名包袱。
2. **更新默认内置版本**：
   - `DSH_VERSION` 更新为 `@deepseek-ai/dsh@0.4.0-alpha.1`。
   - `NODE_VERSION` 更新为 `24.24.0`（Node.js 24 LTS Krypton 最新安全版，已确认 `nodejs.org` 提供 `node-v24.24.0-linux-arm64.tar.xz` 与对应 SHA-256）；同步更新 `lib/common.sh`、`packaging/build-runtime.sh`、`scripts/update.sh` 帮助与示例中的版本号。
3. **跨代边界收敛 `dsh_warn_v04_migrations`**：
   - 在 `lib/common.sh` 为 `dsh_warn_v04_migrations` 增加可选第 3 参数 `prev-version`。当 `prev-version` 为合法 semver 且 `>= 0.4.0-alpha.1` 时直接返回 `0`（静默跳过）；从 `< 0.4.0-alpha.1` 或未知旧版本升级时仍保留只读检测与提醒。
   - 在 `scripts/update.sh` 传入 `$current_ver`；在 `scripts/staging.sh` 安装前捕获既有 staging `dsh` 版本并传入 `$prev_ver`；在 `tests/unit.sh` 补充 `0.4.x -> 0.4.x` 静默与 `0.3.x/unknown -> 0.4.0-alpha.1` 告警回归测试。
4. **终端宽度探测与纯 Bash 窄屏自适应帮助排版**：
   - 在 `lib/common.sh` 与 `packaging/install.sh` 同步更新 `dsh-ui-embed` 块（保持逐字节一致）：`TERM_COLS` 按 `COLUMNS` -> `stty size </dev/tty` -> `tput cols` -> `60` 顺序探测；`RULE_WIDTH` 下限收至 `20`；`ui_header()` 在窄屏下自动折行字幕并缩短副标题。
   - 重构 `scripts/update.sh` 的 `render_styled_help()`：合并注释块中的跨行描述为逻辑条目，新增 `_help_wrap_lines` 与 `_help_print_usage_cmd`（保持 `[...]` 参数组尽量完整换行）。`TERM_COLS < 80` 时采用标签独占一行 + 4 空格悬挂折行排版；`TERM_COLS >= 80` 时采用对齐双栏 + 右栏悬挂折行（超宽 `Usage` 自动堆叠）；非 TTY 输出与 `# help-begin`..`# help-end` 注释原文保持完全一致。
   - `packaging/install.sh` 的 `usage_opt()` 与页脚 `Docs:` 同步采用相同的窄屏堆叠与悬挂折行策略。
   - 在 `tests/unit.sh` 11f 中为 PTY 注入 `TIOCSWINSZ` 与 `COLUMNS`，覆盖 `update.sh -h`（40/52/80/100 列）、`update.sh help`（48 列）与 `install.sh -h`（42/80 列）的行宽不溢出断言。
5. **润色中英文 README**：
   - 明确 `dsh-termux` 打包并运行 `dsh`、自带官方 Linux `arm64` Node.js 二进制；移除 `dsh update` 章节“无需克隆仓库”冗余措辞；同步更新 `-v` 示例与 `--force` 说明。

## Alternatives considered

- **双资产过渡方案（`dsh-termux-patches.tar.gz` 兼容桥 + `dsh-termux-patches-v3.tar.gz` 新架构）**：未采用。一旦 v3 客户端硬编码 `-v3` 后缀便成为永久历史包袱，且 `v2.2.1` 的 `dsh update patches` 不会 `exec` 重启新 `update.sh`，离线 `--from` 与双包同步维护成本明显高于保留单资产内的 200B 兼容桩。
- **内置 Node.js 直接升级到 Active LTS `v26.15.1`**：未采用。虽然满足 `dsh` 的 `engines.node`（`>=26.13.1`）与项目安全下限（`>=26.15.1`），但上游 CI 主构建链路仍以 Node 24（`^24.22.3`）为准，且 `dsh` 依赖 `--expose-internals` 与多款预编译原生插件；选择同主版本的 `v24.24.0` 可在补齐安全修复的同时保持零 ABI 风险。
- **依赖外部 `fmt` / `fold` / `python3` 实现帮助排版折行**：未采用。Termux 基础环境与单文件 `install.sh` 不应额外引入运行时依赖，纯 Bash 单词换行与行内反引号宽度估算足以覆盖所有 ASCII 帮助文案。

## Consequences

- **收益**：
  - 默认新安装即获得 `dsh 0.4.0-alpha.1` 与带安全修复的 `Node.js v24.24.0`。
  - 在 40–60 列 Termux 手机竖屏下，`dsh update -h` 与 `install.sh -h` 排版整洁无溢出；宽屏仍保留双栏对齐。
  - `0.4.x -> 0.4.x` 升级不再重复弹出 v3 存储与旧配置迁移提醒。
  - 中英文 README 对产品定位和 `dsh update` 行为描述更清晰准确。
- **权衡与后续**：
  - `compat-v2.patch` 与单条 `DSH_PATCH_SET` 存根将随 `dsh-termux-patches.tar.gz` 长期保留（后续若放弃兼容 `v2.2.1` 可直接删除，无需变更资产名）。
  - 本次变更尚未提升 `VERSION`、未更新 `RELEASE_NOTES.md` 也未触发 `v3.1.0` 发版，待用户提供下一个适配点排查完成后统一发版。
