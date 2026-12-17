<!--
发版说明（Release Notes）：
- 推送 `release` 分支或手动触发 `release.yml` 时，CI 会自动剥离本注释块并将正文置于 GitHub Release 顶部。
- `workflow_dispatch` 传入 `notes` 时会优先覆盖本文件。
- 每次发版前由维护者或 Agent 更新本文件即可。
-->

### 主要变更

- **内置 `@deepseek-ai/dsh` `0.3.0-rc.4`**：上游 `0.3.0-rc.3` → `0.3.0-rc.4` 仅包含 bash 工具 `description` 参数可选化与前端工具卡片展示修复；经 `tests/patch-matrix.sh`、真机探针与源码全量审计，现有 19 项 Android 补丁与运行时包装器全量兼容，无需新增或改动补丁。
- **安装器与更新器视觉及交互升级**：
  - `packaging/install.sh` 与 `scripts/update.sh` 升级为 DeepSeek Harness × OpenCode CLI 风格，支持 TrueColor / 256 色 / 16 色 / `NO_COLOR` 自适应配色与 Termux 竖屏窄屏排版。
  - 安装器新增 DeepSeek 蓝渐变实时下载进度条、解包前 tarball 完整性校验、管道模式自动确认（`curl -fsSL ... | bash` 开箱即用，保留 `-y` 兼容）与 `--no-modify-path` 参数。
  - 更新器新增 TTY 动态旋转指示器与耗时统计，成功时输出精简摘要、失败时完整回显错误日志，`dsh update check` 与交互选版菜单清晰标注版本状态。
- **多 Shell 运行期条件 `PATH` 保护**：`packaging/install.sh` 与 `scripts/wire-launcher.sh` 共用 `lib/common.sh` 中的 `dsh_ensure_path_in_rc`，自动识别 `bash` / `zsh` / `fish` / `sh`，写入带 `# dsh-termux` 标记的运行期条件判断块（POSIX `case` / Fish `contains`），避免重复 `source` 或嵌套 Shell 产生重复 `PATH`。
- **隔离测试环境增强**：`dsh-staging` 新增 `dsh-staging update` 快捷更新路由，通过 `DSH_SKIP_LAUNCHER_REWRITE=1` 确保绝不覆写生产 `~/.local/bin/dsh`。

### 升级注意

- **`0.3.0-rc.2` → `0.3.0-rc.4`**：上游自 `0.3.0-rc.3` 起调整内置 `chat` 预设为仅开放 `web_search` / `web_fetch` 并省略常规工作目录提示（若需文件或终端等完整工具，请使用标准模式新建会话；自定义 `preset-chat.config.plugins` 的 profile 仍沿用自定义列表）；默认开启的 Computer Use 与 `computer-use` skill 仅限 macOS / Windows，Android / Termux（`linux`）不加载且不受影响；`0.3.0-rc.4` 无额外破坏性变更。
- **`0.2.x` → `0.3.0-rc.4`**：上游自 `0.3.0-rc.2` 起已原生兼容旧版 `cordis.patch.yml` 中残留的 `agent-loop.agents`（含旧设置页写入的 `agents: []`），无需手工编辑配置即可平滑升级启动。
- **`0.3.0-alpha.1` → `0.3.0-rc.4`**：上游自 `0.3.0-rc.1` 起移除了实验性 bundle `@deepseek-ai/dsh-client-ui-rewind`。未安装该插件的用户不受影响；若曾在 `0.3.0-alpha.1` 通过 `dsh plugin --profile <name> add @deepseek-ai/dsh-client-ui-rewind` 启用过它，升级后请执行 `dsh plugin --profile <name> remove @deepseek-ai/dsh-client-ui-rewind`，并清理 `cordis.patch.yml` 中的 `id: rewind` / `@deepseek-ai/dsh-client-ui-rewind` 条目及 `compatibility.json` 中对应项（已生成的 `origin: 'rewind'` 历史会话仍可正常读取）。
