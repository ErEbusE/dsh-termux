<!--
发版说明（Release Notes）：
- 推送 `release` 分支或手动触发 `release.yml` 时，CI 会自动剥离本注释块并将正文置于 GitHub Release 顶部。
- `workflow_dispatch` 传入 `notes` 时会优先覆盖本文件。
- 每次发版前由维护者或 Agent 更新本文件即可。
-->

### 主要变更

- 本次 Release 内置 `@deepseek-ai/dsh` `0.3.0-alpha.1`（`alpha`），同时保持对 `0.2.2-rc.5`（`latest`）至 `0.3.0-alpha.1+` 的向后兼容：
  - 上游在远程连接设备管理中将 Cookie 签名抽离至 `RemoteBrowserAuth.signCookie(payload, secure)` 并为 `createSessionCookie` 新增第 3 个 `device` 参数，新增条件补丁 `dsh-client-remote-connection-sign-cookie-samesite-lax.patch` 将其改为 `SameSite=Lax`（保留旧补丁兼容 `0.2.3-alpha.3`–`0.2.3-alpha.4`）。
  - 上游将 `dsh-environment*` 重命名为 `dsh-exec-host*` 并在 `dsh-exec-host/lib/daemon.js` 中内联打包 `fileOperation`，新增条件补丁 `dsh-exec-host-daemon-link-fallback.patch` 与 `dsh-exec-host-ssh-link-fallback.patch`，在 Android SELinux 禁止 `link(2)` 时安全回退至 `rename` / `renameSync`（兼容本地执行宿主与 SSH 连接另一台 Termux 设备）。
  - 新增 `dsh-api-terminal-controller-history-tmpdir.patch`，修复 `workspace-write` 沙箱下受限 Agent 终端将 bash `HISTFILE` 硬编码至不可写 `/tmp` 导致持续报 `Permission denied` 的问题，改为使用 `os.tmpdir()`（`$PREFIX/tmp`）。
- 加强 `tests/patch-matrix.sh` 事后不变量校验：打补丁后自动扫描残留的 `HttpOnly; SameSite=Strict` 及 `dsh-client-remote-connection` marker，防止上游重构签名导致条件补丁静默跳过。
- 扩展 `tests/probes.sh` 真机探针，覆盖 `dsh-exec-host/lib/daemon.js`、`dsh-exec-host-ssh` 与 `dsh-client-remote-connection` 的补丁标记及语法校验。
- `dsh update` 更新至 `0.3.0-alpha.1+` 后新增只读配置检测（不自动修改 `~/.dsh/`）：如发现 profile 配置中仍残留 `agent-loop` 的 `agents:` 字段，自动打印迁移提示。

### 升级注意（`0.2.x` → `0.3.0-alpha.1`）

- 上游 `0.3.0-alpha.1` 移除了 `@deepseek-ai/dsh-agent-loop` 的 `config.agents` 字段（旧版设置页保存 `maxParallelToolCalls` 时会一并写入 `agents: []`）。若升级后启动报错 `$.agents expected nullable`，请手动删除 `~/.dsh/profiles/*/cordis.patch.yml` 中 `agent-loop` 下的 `agents:` 行（保留 `maxParallelToolCalls` 即可）。
