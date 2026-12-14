<!--
发版说明（Release Notes）：
- 推送 `release` 分支或手动触发 `release.yml` 时，CI 会自动剥离本注释块并将正文置于 GitHub Release 顶部。
- `workflow_dispatch` 传入 `notes` 时会优先覆盖本文件。
- 每次发版前由维护者或 Agent 更新本文件即可。
-->

### 主要变更

- 本次 Release 内置 `@deepseek-ai/dsh` `0.3.0-rc.2`（当前 npm `latest` 与 `next` 通道均已指向此版本）；经 `tests/patch-matrix.sh` 与上游源码全量审计，现有 19 项 Android 补丁全量兼容 `0.3.0-rc.2`，无需新增或改动补丁。
- 收窄 `lib/common.sh` 中 `dsh_warn_removed_agent_loop_agents` 的触发区间至 `[0.3.0-alpha.1, 0.3.0-rc.2)`：由于上游 `0.3.0-rc.2`（`#10488`）已恢复兼容旧版 `agent-loop.agents` 配置（空数组/假值静默忽略，非空仅记弃用日志、不再阻断启动），通过 `dsh update` 升级至 `0.3.0-rc.2+` 时不再输出过时的启动失败告警。

### 升级注意

- **`0.2.x` → `0.3.0-rc.2`**：上游 `0.3.0-rc.2` 已原生兼容旧版 `cordis.patch.yml` 中残留的 `agent-loop.agents`（含旧设置页写入的 `agents: []`），无需手工编辑配置即可平滑升级启动。
- **`0.3.0-alpha.1` → `0.3.0-rc.2`**：上游自 `0.3.0-rc.1` 起移除了实验性 bundle `@deepseek-ai/dsh-client-ui-rewind`。未安装该插件的用户不受影响；若曾在 `0.3.0-alpha.1` 通过 `dsh plugin --profile <name> add @deepseek-ai/dsh-client-ui-rewind` 启用过它，升级后请执行 `dsh plugin --profile <name> remove @deepseek-ai/dsh-client-ui-rewind`，并清理 `cordis.patch.yml` 中的 `id: rewind` / `@deepseek-ai/dsh-client-ui-rewind` 条目及 `compatibility.json` 中对应项（已生成的 `origin: 'rewind'` 历史会话仍可正常读取）。
