<!--
发版说明（Release Notes）：
- 推送 `release` 分支或手动触发 `release.yml` 时，CI 会自动剥离本注释块并将正文置于 GitHub Release 顶部。
- `workflow_dispatch` 传入 `notes` 时会优先覆盖本文件。
- 每次发版前由维护者或 Agent 更新本文件即可。
-->

### 主要变更

- 本次 Release 内置 `@deepseek-ai/dsh` `0.3.0-rc.1`（`next` 通道），现有 19 项 Android 补丁全量兼容 `0.2.2-rc.5`（`latest`）至 `0.3.0-rc.1`（`next`），无需新增或改动补丁。
- 扩展 `tests/patch-matrix.sh` 同时覆盖 `latest`、`next` 与 `alpha` 三个 npm dist-tag（自动去重），确保发布至 `next` 通道的 RC 版本在本地测试与 CI `verify.yml` 中均被持续校验。
- 修复 ShellCheck `0.12.0` 新增告警（`SC2336` 将 `cp -r` 统一为 POSIX `cp -R`；`SC2337` 消除 `pipefail` 下管道 `grep -q` 竞态），保持 `tests/run.sh all --require-shellcheck` 在 Termux 本机与 CI 均全绿。

### 升级注意

- **`0.3.0-alpha.1` → `0.3.0-rc.1`**：上游移除了实验性 bundle `@deepseek-ai/dsh-client-ui-rewind`。未安装该插件的用户不受影响；若曾在 `0.3.0-alpha.1` 通过 `dsh plugin --profile <name> add @deepseek-ai/dsh-client-ui-rewind` 启用过它，升级后请执行 `dsh plugin --profile <name> remove @deepseek-ai/dsh-client-ui-rewind`，并清理 `cordis.patch.yml` 中的 `id: rewind` / `@deepseek-ai/dsh-client-ui-rewind` 条目及 `compatibility.json` 中对应项（已生成的 `origin: 'rewind'` 历史会话仍可正常读取）。
- **`0.2.x` → `0.3.0-rc.1`**：上游 `0.3.0` 起移除了 `@deepseek-ai/dsh-agent-loop` 的 `config.agents` 字段（旧版设置页保存 `maxParallelToolCalls` 时会一并写入 `agents: []`）。若升级后启动报错 `$.agents expected nullable`，请手动删除 `~/.dsh/profiles/*/cordis.patch.yml` 中 `agent-loop` 下的 `agents:` 行（保留 `maxParallelToolCalls` 即可）；`dsh update` 更新后亦会自动进行只读检测提醒。
