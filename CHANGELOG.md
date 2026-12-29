<!--
dsh-termux 累积更新日志（单一事实源，面向用户精简撰写；底层实现细节见 PATCHES.md）：
- 每次发版前在顶部追加 `## vX.Y.Z (YYYY-MM-DD)` 区块（最新在前）。
- 一级 `- ` 条目保持简短（跨版本更新摘要展示给终端用户）；缩进 `  - ` 子条目为补充说明，仅在 `dsh update notes` 完整视图中展示。
- `### 升级提示` / `### 升级注意` 区块中的一级条目在跨版本摘要中会优先保留并高亮提示。
- 推送 `release` 分支或手动触发 `release.yml` 时，CI 自动截取对应 `v<VERSION>` 区块作为 GitHub Release 正文。
-->

## v3.3.3 (2026-12-30)

### 版本更新

- **预构建包内置的 `dsh` 从 `0.4.0-rc.1` 升级到 `0.4.1-alpha.1`。**
  - 上游改进了自动权限审查，简化了会话模式，并修复了部分旧会话无法迁移的问题。

### 升级提示

- 已安装的用户可运行 `dsh update -v 0.4.1-alpha.1` 升级，无需重装。仅运行 `dsh update patches` 不会切换 `dsh` 版本。

## v3.3.2 (2026-12-29)

### 修复

- **修复升级到 `dsh 0.4.1-alpha.1` 时文件创建补丁无法应用的问题。**
  - 在 Android 禁止创建硬链接时，本地文件操作和执行守护进程仍能安全新建文件，不会覆盖已存在的文件。

### 升级提示

- 运行 `dsh update patches` 即可更新补丁，无需切换 dsh 版本。若此前升级到 `0.4.1-alpha.1` 失败，更新补丁后可重试 `dsh update -v 0.4.1-alpha.1`。

## v3.3.1 (2026-12-27)

### 修复与改进

- **安装器不再覆盖无法识别的非空目录。** 重装时若新启动器无法运行 `dsh --version`，会恢复原运行时。
- **`dsh update patches` 会核实补丁是否实际生效。** 更新中断或目标文件被替换后，可直接重试，不必加 `--force`。
  - 清单损坏时停止操作并保留备份。规则退役时，仅在目标文件未被另行修改的情况下恢复原文。
- **预构建包内置 `@deepseek-ai/dsh@0.4.0-rc.1`。** 轻量安装无法获取推荐清单时，优先使用发行包内置版本。
- **启动时默认每 6 小时检查一次更新。** 检查失败后，5 分钟后再次启动即可重试；手动运行 `dsh update check` 不受限制。
- **修复 Termux 窄屏上链接换行时多余的下划线。** 保留可点击链接，并修正 `dsh-staging` 更新完成后的端口提示。

### 升级提示

- 运行 `dsh update patches` 更新适配层。如需同步内置的上游版本，再运行 `dsh update -v 0.4.0-rc.1 -y`。升级后请重启正在运行的 `dsh web`。

## v3.3.0 (2026-12-26)

### 新特性与改进

- **最小在线安装模式（`install.sh --minimal`）**：
  - 支持 `curl ... | bash -s -- --minimal` 跳过 275 MiB 预构建全量包，仅从 GitHub 拉取约 61 KB 骨架（经 `SHA256SUMS` 校验），在线装配 Node.js 与最新已验证版 `@deepseek-ai/dsh`，无需 `git`。
  - 支持 `--dsh <tag|ver>` 指定目标通道或精确版本，以及 `-i/--interactive` 在管道调用下通过 `/dev/tty` 直接复用 `dsh update` 的通道选择菜单；原生兼容标准镜像环境变量 `DSH_NODE_MIRROR` 与 `npm_config_registry`。
  - `patch-check.yml` 补丁矩阵通过后自动在 `upstream-notes` 同步 `VERIFIED_CHANNELS` 推荐版本清单（拉取失败自动回退至 npm `dist-tags` 最高版本）。
- **Node.js `.tar.gz` 自动回退（零新增 `xz` 依赖）**：
  - `dsh_download_and_verify_node` 在未安装 `xz-utils` 时自动回退下载 `.tar.gz` 并校验 `SHASUMS256.txt`，同时输出单行轻提示；`install.sh --minimal`、`dsh update node` 与 `scripts/install-node.sh` 均受益。
- **内置上游版本同步至 `@deepseek-ai/dsh@0.4.0-alpha.2` 与工程解耦**：
  - 默认内置 `dsh` 升级至 `0.4.0-alpha.2`（全 17 个补丁目标与真机探针通过，含新增会话全文搜索 SQLite FTS5/zstd 实测兼容），并统一 `scripts/install-dsh.sh` 读取根目录 `DSH_VERSION`。
  - 解耦 `tests/doc-sync.mjs` 中版本号文件与 README 演示 SVG 的强绑定，日常版本同步不再被迫重绘演示图。

### 升级提示

- 已有 `v3.x` 用户运行 `dsh update patches` 即可同步新脚本与 `.tar.gz` 回退支持；如需更新上游 `dsh` 到 `0.4.0-alpha.2`，运行 `dsh update -t alpha`。
- 预构建一键安装（默认）仍最适合低内存设备与离线场景；`--minimal` 需端侧 `npm install`，建议 8GB+ 内存设备使用。

## v3.2.0 (2026-12-26)

### 新特性

- **双语累积更新日志与 `dsh update notes [dsh]` 命令**：
  - `dsh update patches` 与 `dsh update` 升级完成后自动展示跨版本 `What's New` 要点与升级提示，并支持随时离线运行 `dsh update notes [--since VER] [--all] [--lang zh|en]` 查阅历史版本。
  - 新增 `dsh update notes dsh`，自动消费 CI 每日同步编译的上游 `@deepseek-ai/dsh` 双语更新日志（无 API 限流，离线或未同步版本平滑回退至 GitHub Release/Compare 链接）。
  - 针对 Termux 手机窄屏优化中英文悬挂折行、层级符号配色与带下划线（OSC 8）的可点击链接，并按 `--lang` > `DSH_LANG` > Android `getprop` > `LANG` 优先级自动选语。
- **启动期同步更新提醒（零后台进程）**：
  - 交互式启动 `dsh` 时同步轻检 `dsh-termux` 与上游 `@deepseek-ai/dsh`（`latest`/`next`/`alpha`）更新，通过本地快照差分按新版本各提醒一次；设置 `DSH_NO_UPDATE_CHECK=1` 可关闭。
- **子命令专属帮助与窄屏帮助优化**：
  - 新增 `dsh update <node|patches|check|notes> -h`（及 `dsh update help <subcmd>`）聚焦展示对应子命令参数与示例，并优化 `update.sh`、`install.sh` 与 `setup.sh` 窄屏帮助留白。

### 升级提示

- 已有 `v3.x` 用户直接运行 `dsh update patches` 即可单跳升级并自动补齐本地双语更新日志与启动期更新检测。
- 如需关闭启动期更新提醒，可在 Shell 配置中导出 `DSH_NO_UPDATE_CHECK=1`；如需固定更新日志语言，可导出 `DSH_LANG=zh` 或 `DSH_LANG=en`。

## v3.1.3 (2026-12-24)

### 新特性与修复

- **修复「显示文件位置」与「文件管理器」报错，重构 Termux 目录跳转体验**：
  - 移除易被第三方文件管理器抢占报错的隐式 `ACTION_VIEW` 调用，并修复 `$HOME` 子目录无法直达的问题。
  - 在「在应用中打开」新增原生**「终端」**入口，直接切回 Termux 并在目标目录打开新会话。
  - **支持 15 款 Termux TUI 文件管理器**（仅已安装时显示「文件管理器」入口，可用 `DSH_TERMUX_FILEMANAGER` 指定或设 `none` 禁用）：
    - 文件高亮定位（7 款）：`yazi`、`lf`、`ranger`、`vifm`、`nnn`、`joshuto`、`xplr`。
    - 目录打开（8 款）：`mc`、`spf`、`broot`、`clifm`、`walk`、`fff`、`fm`、`cfm`。
  - **TUI 正常退出（按 `q`）自动切回浏览器原标签页**，异常退出留在 Termux 方便排障（可用 `DSH_TERMUX_RETURN_BROWSER` 指定浏览器或设 `none` 关闭）。
  - **未装 TUI 时「显示文件位置」仍可用**：`/sdcard` 显式调用系统 `DocumentsUI`，`$HOME` 等目录回退到 Termux 新会话。

### 升级提示

- 已有 `v3.x` 用户运行 `dsh update patches` 并重启 `dsh web` 即可生效。
- 如需「文件管理器」入口与文件高亮定位，执行 `pkg install yazi`（或其他支持的 TUI）后重启 `dsh web`。
- 权限前提不变：需开启 Termux 悬浮窗权限，并在 `~/.termux/termux.properties` 启用 `allow-external-apps = true`。

## v3.1.2 (2026-12-23)

### 修复

- **修复 `dsh web` 与侧边栏终端显示 UTC 时区的问题**：
  - 将 `glibc/bin` 改为追加到 `PATH` 末尾，让 `date`、`bash`、`curl` 等命令优先走 Termux 原生 bionic，正常对接 Android 时区与 `netd`。
  - 未显式设置 `$TZ` 时，启动器自动读取 Android 系统时区（`persist.sys.timezone`）并导出，修复 Node `Date`/`Intl` 与定时任务按 UTC 偏移。

### 升级提示

- 已有 `v3.x` 用户运行 `dsh update patches` 并重启 `dsh web` 即可生效。

## v3.1.1 (2026-12-23)

### 修复

- **修复 `v2.2.1` 升级 `v3` 后执行 `dsh update -y` 报无 `manifest.json` 错误**：
  - `dsh update` 自动识别遗留 `v2` 补丁标记并安全刷新对应 `@deepseek-ai/*` 子包，失败时原样回滚。
  - `dsh update patches` 遇到无清单遗留补丁时给出明确迁移指令提示。

### 升级提示

- 若在 `v3.1.0` 上遇到 `appears already patched without a matching manifest`，重新运行 `dsh update -y` 或 `dsh update -t alpha -y` 即可自动迁移。

## v3.1.0 (2026-12-23)

### 主要变更

- **默认内置版本升级**：
  - 内置 `@deepseek-ai/dsh@0.4.0-alpha.1` 与 Node.js LTS `24.24.0`（含安全修复）。
- **接入 Android / Termux 桌面文件打开与目录定位**：
  - 恢复交付卡片、文档预览与右键菜单中的外部打开入口，提供 `Android`、`Choose app`、`Share` 三项零依赖原生动作。
  - 自动为常见代码/配置文件（`.yml`、`.json`、`.ts`、`.sh` 等）附带 `text/plain`，避免被系统误判为二进制或视频格式。
- **窄屏体验优化**：
  - 重构 `dsh update -h` 与 `install.sh -h` 排版以适配 Termux 手机窄屏。
  - `0.4.x -> 0.4.x` 升级不再重复提示 v3 存储迁移告警。

### 升级与使用注意

- **外部打开文件权限前提**（脚本不自动改用户配置）：授予 Termux 悬浮窗权限，并在 `~/.termux/termux.properties` 开启 `allow-external-apps = true` 后执行 `termux-reload-settings`。
- **从 `0.3.x` 升级到 `0.4.0-alpha.1`**：首次启动会将 `workspace.json` 与 `schedule.json` 升级至 v3（旧版 `0.3.x` 无法读取，回退前请先备份）；辅助任务默认优先使用 DeepSeek 账号，可在 `cordis.patch.yml` 中配置 `auxiliary-model` 调整。

## v3.0.0 (2026-12-23)

### 主要变更

- **零依赖 Node.js 声明式补丁引擎（彻底移除运行时 `git` 依赖）**：
  - 以 `patches/apply.mjs` + `patches/rules.mjs` 替代 `git apply`，自动备份原文件并校验语法与全局不变量，失败自动回滚。
  - 兼容 `v2.2.1` 老用户单跳无缝升级至 `v3.0.0`。
- **防降级保护与安全性加固**：
  - `dsh update -y` 默认拒绝静默降级（需 `--force` 放行），跨 `0.4.0+ -> 0.3.x` 额外提示 v3 存储风险。
  - 统一 Node.js 下载与 SHA-256 校验、安装器原子替换与 `scripts/staging.sh` 离线/Release 隔离安装入口。
- **默认版本与 CI 提速**：
  - 默认内置 `dsh@0.3.0-rc.4` 与 Node.js `24.23.0`；重构预发布与补丁矩阵流程。

### 升级注意

- **从 `v2.2.x` 升级**：直接运行 `dsh update patches` 或 `dsh update -y` 即可单跳无缝迁移。
- **尝鲜 `dsh 0.4.0-alpha.1+`**：首次启动会升级本地存储至 v3（`0.3.x` 不可回读，请先备份），并按提示迁移旧版 `auxiliary-model` 配置字段。
