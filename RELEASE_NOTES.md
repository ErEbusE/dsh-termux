<!--
发版说明（Release Notes）：
- 推送 `release` 分支或手动触发 `release.yml` 时，CI 会自动剥离本注释块并将正文置于 GitHub Release 顶部。
- `workflow_dispatch` 传入 `notes` 时会优先覆盖本文件。
- 每次发版前由维护者或 Agent 更新本文件即可（仅记录自上一正式版以来的增量变更）。
-->

### 主要变更（v3.1.0）

- **默认内置版本升级**：
  - 默认内置 `@deepseek-ai/dsh@0.4.0-alpha.1`（经真机与隔离环境回归测试验证）。
  - 默认内置 Node.js 升级至 LTS 安全更新版 `24.24.0`（含安全修复）。
- **接入 Android / Termux 桌面文件打开与目录定位**：
  - 新增 `native-command-termux-desktop`（`dsh-native-command`）与 `open-in-app-termux-filemanager`（`dsh-host-open-in-app`）两条补丁规则（共 15 条），解决 `dsh web` 交付卡片提示「此主机没有可用的桌面」及无法外部打开文件/文件夹的问题。
  - 在 Termux 环境下直接提供 3 项零依赖原生动作：`Android`（默认 `termux-open --view`）、`Android · Choose app`（`--view --chooser`）、`Android · Share`（`--send`）；不再调用不存在的 Linux `gio mime`。
  - 对设置页等 `openNativeTextFile()`（`intent === "text-editor"`）调用以及 Android `MimeTypeMap` 未映射或易误判的常见配置/代码文件（如 `.yml`/`.yaml`/`.toml`/`.json`/`.ts`/`.sh`/`Makefile`/`.env.*` 等）自动附带 `--content-type text/plain`，确保系统弹出文本阅读/编辑器应用（保留 `.md`/`.html`/`.svg`/`.pdf` 等原生映射）。
  - 文件夹定位（显示文件位置）与工作区“文件管理器打开”通过 `am start` 拉起 Android `DocumentsProvider`（`com.termux.documents` / `com.android.externalstorage.documents`）对应目录，其余路径或 `am` 失败时回退 `termux-open`。
  - 经核查 `dsh web` 原生无操作系统级通知能力，未额外注入通知逻辑。
- **体验与维护性改进**：
  - `lib/common.sh` 与 `packaging/install.sh` 终端宽度探测支持 `stty size </dev/tty`，重构 `dsh update -h` 与 `install.sh -h` 排版以适配 Termux 手机窄屏（`< 80` 列自动堆叠并悬挂折行，`80–95` 列统一 `Usage` 堆叠，`>= 96` 列双栏对齐）。
  - `dsh_warn_v04_migrations` 增加可选 `prev-version` 参数：`0.4.x -> 0.4.x` 升级不再重复提示 v3 存储与旧版 `auxiliary-model` 迁移告警。
  - 维持单资产 `dsh-termux-patches.tar.gz` 长期保留约 200B 的 `v2.2.1` 兼容桩（`patches/compat-v2.patch`），不拆 `-v3` 双资产。
  - 润色中英文 `README`，明确运行时自带 Node.js、更新示例版本号及 `--force` 降级说明。

### 升级与使用注意

- **外部打开文件/文件夹权限前提**（安装/更新脚本不自动修改用户配置）：
  1. 在 Android 系统设置中为 Termux 开启「**显示在其他应用上层（悬浮窗）**」（`SYSTEM_ALERT_WINDOW`），避免 Android 10+ 拦截后台拉起外部 App。
  2. 在 `~/.termux/termux.properties` 中取消注释 `allow-external-apps = true` 并执行 `termux-reload-settings`，允许外部应用读取 `TermuxContentProvider` 分享出的文件内容。
- **从 `0.3.x` 升级到 `0.4.0-alpha.1`**：
  - 首次启动会将 `<DSH_HOME>/storages/workspace.json` 与 `schedule.json` 升级至 v3 并写入 `environment/change` 会话事件（旧版 `0.3.x` 会以 `version-mismatch` 拒绝加载）；如需回退请在首次启动前备份这两个文件。
  - `0.4.0-alpha.1` 默认让会话标题、Timeline 报告、模型翻译等辅助任务优先使用已登录的 DeepSeek 账号 / 官方 API Key；若需改为跟随当前会话模型或指定自定义 provider，可在 `cordis.patch.yml` 中配置 `auxiliary-model` 或 `auxiliary-model-timeline-report`（如 `model: primary`）。
