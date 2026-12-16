<!--
发版说明（Release Notes）：
- 推送 `release` 分支或手动触发 `release.yml` 时，CI 会自动剥离本注释块并将正文置于 GitHub Release 顶部。
- `workflow_dispatch` 传入 `notes` 时会优先覆盖本文件。
- 每次发版前由维护者或 Agent 更新本文件即可。
-->

### 主要变更

- 本次 Release 内置 `@deepseek-ai/dsh` `0.3.0-rc.3`（当前 npm `latest` 与 `next` 通道均已指向此版本）；经 `tests/patch-matrix.sh` 与上游 `dsh-v0.3.0-rc.2..dsh-v0.3.0-rc.3` 源码全量审计，现有 19 项 Android 补丁与运行时包装器全量兼容 `0.3.0-rc.3`，无需新增或改动补丁。

### 升级注意

- **`0.3.0-rc.2` → `0.3.0-rc.3`**：上游调整内置 `chat` 预设为仅开放 `web_search` / `web_fetch` 并省略常规工作目录提示（若需文件或终端等完整工具，请使用标准模式新建会话；自定义 `preset-chat.config.plugins` 的 profile 仍沿用自定义列表）。上游本版本中默认开启 Computer Use 与 `computer-use` skill 仅限 macOS / Windows，Android / Termux（`linux`）不加载且不受影响。
- **`0.2.x` → `0.3.0-rc.3`**：上游自 `0.3.0-rc.2` 起已原生兼容旧版 `cordis.patch.yml` 中残留的 `agent-loop.agents`（含旧设置页写入的 `agents: []`），无需手工编辑配置即可平滑升级启动。
- **`0.3.0-alpha.1` → `0.3.0-rc.3`**：上游自 `0.3.0-rc.1` 起移除了实验性 bundle `@deepseek-ai/dsh-client-ui-rewind`。未安装该插件的用户不受影响；若曾在 `0.3.0-alpha.1` 通过 `dsh plugin --profile <name> add @deepseek-ai/dsh-client-ui-rewind` 启用过它，升级后请执行 `dsh plugin --profile <name> remove @deepseek-ai/dsh-client-ui-rewind`，并清理 `cordis.patch.yml` 中的 `id: rewind` / `@deepseek-ai/dsh-client-ui-rewind` 条目及 `compatibility.json` 中对应项（已生成的 `origin: 'rewind'` 历史会话仍可正常读取）。
