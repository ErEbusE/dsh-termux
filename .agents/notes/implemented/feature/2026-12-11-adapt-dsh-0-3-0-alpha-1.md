# Agent Note: 适配 dsh 0.3.0-alpha.1（远程连接 Cookie 签名迁移与 exec-host 硬链接回退）

Status: implemented

## Problem

上游 `@deepseek-ai/dsh` 发布 `0.3.0-alpha.1`（npm `alpha` 通道）后，对全量源码与 npm 编译产物审计发现两类 Android / Termux 适配缺口与一处测试盲区：

1. **远程连接 `SameSite=Strict` 补丁静默跳过**：上游在远程连接新增设备管理功能，`@deepseek-ai/dsh-client-remote-connection` 将 `createSessionCookie(request, secure)` 签名为 3 参 `createSessionCookie(request, secure, device)`，并把实际拼接 `SameSite=Strict` 的逻辑抽离到 `signCookie(payload, secure)`（由创建与续期共用）。由于既有条件补丁 `dsh-client-remote-connection-samesite-lax.patch` 以前置条件 `createSessionCookie(request, secure)` 判定适用性，该补丁在 `0.3.0-alpha.1` 上被静默跳过，导致远程连接会话 Cookie 残留 `SameSite=Strict`，且 `tests/patch-matrix.sh` 误报通过。
2. **`exec-host` 内联与引导路径硬链接风险**：上游将 `dsh-environment*` 重命名为 `dsh-exec-host*`，且在 `dsh-exec-host/lib/daemon.js` 中通过 `tsdown` `noExternal: [/.*/]` 内联打包了 `@deepseek-ai/dsh-util-file-operations` 的 `fileOperation`（含 `await (hooks.linkFile ?? fs.link)(tempPath, path);`）。该守护进程会由 `dsh-exec-host-local` 在本机 Termux 直接启动；此外 `dsh-exec-host-ssh/lib/index.js` 的远端引导脚本 `remoteScript` 在首次落盘 `daemon.js` 时调用 `fs.linkSync(temporary, daemonPath)`，在 Termux 通过 SSH 连接另一台 Termux 设备时也会触发 Android SELinux `EACCES`。
3. **存量 profile 升级配置中断**：上游 `0.3.0-alpha.1` 移除了 `@deepseek-ai/dsh-agent-loop` 的 `config.agents` 字段并拒绝任何含 `agents:`（含旧版设置页自动写入的 `agents: []`）的配置，导致既有 profile 升级后启动报 `ValidationError: $.agents expected nullable`。
4. **受限 Agent 终端 `HISTFILE` 硬编码 `/tmp`**：`dsh-api-terminal-controller` 的 `agentLaunch()` 将 `workspace-write` 模式下受限 bash 的 `HISTFILE` 写死为 `` `/tmp/dsh-agent-history-${id}` ``（跨 `0.2.2-rc.5` 至 `0.3.0-alpha.1` 均存在）；Termux `/tmp` 不可写，导致每条命令结束后报 `bash: history: /tmp/dsh-agent-history-...: cannot create: Permission denied`。

## Decision

在保持对 `0.2.2-rc.5`（`DSH_NPM_SUPPORT_FLOOR` / npm `latest`）至 `0.3.0-alpha.1+` 全版本向后兼容的前提下，实施了以下改动：

1. **新增 4 个补丁并登记至 `lib/patches.sh`（`DSH_PATCH_SET` 共 19 项）**：
   - `patches/dsh-client-remote-connection-sign-cookie-samesite-lax.patch`（目标 `dsh-client-remote-connection/lib/index.js`，marker `dsh-termux-remote-sign-cookie-samesite-lax`，前置条件 `signCookie(payload, secure)`）：将 `signCookie` 中的 `SameSite=Strict` 改为 `SameSite=Lax`。保留既有 `dsh-client-remote-connection-samesite-lax.patch` 兼容 `0.2.3-alpha.3`–`0.2.3-alpha.4`。
   - `patches/dsh-exec-host-daemon-link-fallback.patch`（目标 `dsh-exec-host/lib/daemon.js`，marker `dsh-termux-exec-host-daemon-link-fallback`，前置条件 `await (hooks.linkFile ?? fs.link)(tempPath, path);`）：在 `EACCES`/`EPERM`/`ENOTSUP`/`EOPNOTSUPP` 时回退 `fs.rename(tempPath, path)`，仅使用 `fileOperation` 作用域内局部变量，不改动标准 Linux `EEXIST` 语义，且与 `dsh-exec-host-ssh` 的运行时动态 SHA-256 摘要校验兼容。
   - `patches/dsh-exec-host-ssh-link-fallback.patch`（目标 `dsh-exec-host-ssh/lib/index.js`，marker `dsh-termux-exec-host-ssh-link-fallback`，前置条件 `try { fs.linkSync(temporary, daemonPath); }`）：在远端引导脚本捕获平台拒绝硬链接错误时，于安装目录锁保护下先校验 `inspect() === null` 再回退 `fs.renameSync(temporary, daemonPath)`，保留 `EEXIST` 不覆盖语义。
   - `patches/dsh-api-terminal-controller-history-tmpdir.patch`（必选补丁，目标 `dsh-api-terminal-controller/lib/index.js`，marker `dsh-termux-terminal-history-tmpdir`）：在 `async agentLaunch()` 中通过动态 `await import("node:os")` 取 `tmpdir()`（去除末尾 `/`）替换硬编码 `/tmp`，落盘至已被 `dsh-sandbox-local-landlock-tmpdir.patch` 放行的 `$PREFIX/tmp`，并经实测确认 `removeHistory()` 从 `cwd: '/'` 调用 `rm -f` 可正常清理。
2. **加强测试不变量与真机探针**：
   - `tests/patch-matrix.sh` 在打补丁后新增事后断言：扫描已拉取的 `@deepseek-ai` 产物中不得残留 `HttpOnly; SameSite=Strict`，且存在 `dsh-client-remote-connection/lib/index.js` 时必须命中新旧两个 SameSite marker 之一。
   - `tests/probes.sh` 扩展校验 `dsh-exec-host/lib/daemon.js`、`dsh-exec-host-ssh/lib/index.js` 与 `dsh-client-remote-connection/lib/index.js` 的补丁 marker、`SameSite=Strict` 清理状态及 `node --check` 语法校验。
3. **新增 `0.3.0+` 只读配置迁移提醒与基线验证**：
   - 在 `lib/common.sh` 新增只读检测函数 `dsh_warn_removed_agent_loop_agents`（由 `scripts/update.sh` 在更新至 `>= 0.3.0-alpha.1` 后调用），扫描 `$DSH_HOME/cordis.patch.yml` 与 `$DSH_HOME/profiles/*/cordis*.yml` 中 `agent-loop` 下的 `agents:` 键并打印迁移提示，绝不自动改写用户配置；在 `tests/unit.sh` 补充覆盖版本边界、只读不变性与非目标插件零误报的单测。
   - 更新 `PATCHES.md` 补丁清单与 `RELEASE_NOTES.md`（补充 `0.2.x → 0.3.0-alpha.1` `agents: []` 迁移说明）。
   - 通过 `tests/run.sh` 静态/单测/文档、`0.2.2-rc.5` / `0.2.3-alpha.4` / `0.3.0-alpha.1` 三代 `patch-matrix.sh` 矩阵测试、隔离环境 `dsh-staging` 真机 `tests/run.sh probe` 及真实 `~/.dsh-staging` profile 的 `dsh-staging web` 启动验证。

## Alternatives considered

1. **直接替换 `dsh-client-remote-connection-samesite-lax.patch` 而非双版本共存**
   - 否决原因：当前 npm `latest` 仍为 `0.2.2-rc.5`，且 `0.2.3-alpha.3`–`0.2.3-alpha.4` 用户处于支持范围内；直接替换会破坏 `0.2.3-alpha.4` 的补丁兼容性。按项目既有代际条件补丁惯例并存两项，可平滑覆盖全支持区间。
2. **跳过 `dsh-exec-host/lib/daemon.js` 或 `dsh-exec-host-ssh/lib/index.js` 补丁**
   - 否决原因：`dsh-exec-host/lib/daemon.js` 会由 `dsh-exec-host-local` 直接在 Termux 本机执行，跳过会导致本地执行宿主的新建文件写入报 `EACCES`；`dsh-exec-host-ssh` 虽然只在远端目标机执行，但用户明确希望兼容 Termux SSH 连接另一台 Termux 设备的场景，因此一并纳入条件补丁。
3. **仅依赖前置条件与 marker 校验，不在 `tests/patch-matrix.sh` 增加事后不变量扫描**
   - 否决原因：本次 `0.3.0-alpha.1` 已经暴露出“前置条件因上游函数签名变化不再命中 → 条件补丁静默跳过 → 矩阵测试误报全绿”的盲区。增加 `HttpOnly; SameSite=Strict` 与远程连接 marker 的事后断言成本极低，却能直接阻断同类回归。
4. **在 `scripts/update.sh` 中自动修改 `~/.dsh/profiles/*/cordis.patch.yml` 移除 `agents: []`**
   - 否决原因：本项目长期遵循“安装与更新绝不改写 `~/.dsh/` 用户配置与会话数据”的边界承诺；自动用文本工具改写用户 YAML 存在注释丢失或误删非空 `agents:` 声明的风险。改为只读检测并给出明确路径和修复说明，更安全且不越界。
5. **同时补丁侧边栏终端 IME 标点重复问题或为 `zoxide` 放宽 Landlock**
   - 否决原因：侧边栏终端全角标点 `“”` 后输 `"` 触发重复是纯前端 `@xterm/xterm` + `terminal-ime.ts`（`observeImeCommits`）与移动端浏览器输入法的上游交互缺陷，非 Termux 特定问题，应留待上游修复；`zoxide` 写 `$HOME/.local/share/zoxide` 属用户 shell 配置范畴，放宽沙箱写入 `$HOME` 会破坏 `workspace-write` 安全边界。

## Consequences

- `DSH_PATCH_SET` 增至 19 个补丁，完整覆盖 `0.2.2-rc.5`、`0.2.3-alpha.4` 与 `0.3.0-alpha.1+` 的 Android / Termux 适配点（含受限 Agent 终端 `HISTFILE` 路径适配）。
- `tests/patch-matrix.sh` 具备捕获条件补丁静默跳过的事后防线，后续上游再次重构 Cookie 构造代码时 CI 与本地测试会第一时间失败告警。
- `dsh-exec-host-ssh` 仍位于上游 `packages/experimental/`，其内嵌 `remoteScript` 字符串模板在未来版本中可能继续调整；借助条件补丁与 `patch-matrix` 机制，一旦发生漂移可快速定位并再生补丁。
