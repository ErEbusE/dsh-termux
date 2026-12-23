# Agent Note: 适配上游 dsh 0.4.0-alpha.1 兼容性核查与只读迁移提示

Status: implemented

## Problem

上游 `deepseek-harness` 已发布 Git 标签 `dsh-v0.4.0-alpha.1`（`e018ed8b99`），需要完成工作区项目的更新适配。核查发现两个关键约束：

1. **npm 尚未同步发布**：`@deepseek-ai/dsh@0.4.0-alpha.1` 在 npm registry 仍返回 `E404`（当前 dist-tag 为 `latest=0.3.0-rc.4`、`next=0.3.0-rc.5`、`alpha=0.3.0-alpha.1`），直接修改 `DSH_VERSION` 会导致 `patch-check.yml` 与 `release.yml` 构建失败。
2. **两项破坏性用户数据/配置迁移**：上游 `0.4.0-alpha.1` 将 `<DSH_HOME>/storages/workspace.json` 与 `schedule.json` 在首次启动时不可逆地升级为 v3（并在会话中写入 `environment/change` 事件，旧版 `0.3.x` 会以 `version-mismatch` 拒绝加载）；同时引入 `auxiliary-model` 体系，旧版 `timeline-experimental`（`reportReasoningEffort`）、`translator`/`cot-translation`（`provider: deepseek-account|deepseek-official`、`deepseekTimeoutMs`、`deepseekMaxOutputTokens`）与 `session-title-llm`（`provider`/`model`）配置字段会导致插件无法启动。

## Decision

1. **保持版本基线不变**：`DSH_VERSION` 维持 `@deepseek-ai/dsh@0.3.0-rc.4`，`VERSION` 维持 `2.2.1`，`NODE_VERSION` 维持 `24.23.0`。
2. **确认现有 19 个补丁与运行时适配无需改动**：
   - 对比 `dsh-v0.3.0-rc.4..dsh-v0.4.0-alpha.1` 全部源码及 `tsdown.config.ts`，所有补丁对应源码位点及前置特征串（含 `exec-host-ssh` 的 `fs.linkSync`、`client-connection` 的 `isTrustedApiRequest`、`sandbox-local` 的 `landlockProfileArgs`、`remote-connection` 的 `signCookie`、`host-authentication-token` 的 `sessionCookie`、`session-persistence-sqlite` 的 `publishNewFileWin32` 等）均无破坏性漂移。
   - 全局扫描未发现新增 `fs.link`/`fs.linkSync`、`SameSite=Strict`、`Sec-Fetch-Site`、`/bin/bash`、`/tmp/` 或需要 `patchelf` 处理的新增 glibc ELF 依赖；Node `engines`（`^24.22.3 || >=26.13.1`）及 `pre-release.yml` 构建/打包命令保持兼容。
3. **新增只读 `>= 0.4.0-alpha.1` 迁移检测**：
   - 在 [lib/common.sh](../../../../lib/common.sh) 新增 `dsh_warn_v04_migrations <target-version> [dsh-home]`（位于 `dsh-ui-embed` 区块之外，不影响 `packaging/install.sh` 内嵌同步契约），严格只读并恒返回 `0`：
     - 目标版本 `>= 0.4.0-alpha.1` 时，检查 `<DSH_HOME>/storages/workspace.json` 与 `schedule.json` 是否尚未升至 `"version": 3`（使用 POSIX ERE `[^0-9]|$` 保证跨 grep 兼容性）。
     - 检查 `<DSH_HOME>/cordis.patch.yml` 及 `profiles/*/cordis.{patch.yml,yml}` 中上述三类插件的旧版字段，支持顶层与缩进列表项，避免对无关插件误报。
   - 在 [scripts/update.sh](../../../../scripts/update.sh) 的 `cmd_dsh()` 中紧接 `dsh_warn_removed_agent_loop_agents` 调用并通过 `ui_warn` + `dump_warn_text` 展示。
4. **补充单元测试与发版说明**：
   - 在 [tests/unit.sh](../../../../tests/unit.sh) 增加 `8b` 测试节，覆盖版本边界（`0.3.0-rc.4`/`0.3.0-rc.5` 静默、`0.4.0-alpha.1`/`0.4.0` 触发）、v2/v3 存储文件、全部三类旧配置形状、缩进列表项、无关插件零误报以及 `cksum` 只读不变性。
   - 更新 [RELEASE_NOTES.md](../../../../RELEASE_NOTES.md) 记录核查结论与升级注意事项。

```mermaid
flowchart LR
  U["dsh update (>= 0.4.0-alpha.1)"] --> S["dsh_warn_v04_migrations"]
  S --> S1["检查 workspace.json / schedule.json 是否低于 v3"]
  S --> S2["检查 cordis*.yml 旧版 auxiliary-model 字段"]
  S1 --> W["仅打印 WARNING 提示，不修改用户文件"]
  S2 --> W
```

## Alternatives considered

1. **直接将 `DSH_VERSION` 改为 `@deepseek-ai/dsh@0.4.0-alpha.1`**：未采用。npm 尚无该版本，会导致 `patch-check.yml` 与 `release.yml` 报 `E404`。
2. **将 `DSH_VERSION` 提前升至 `0.3.0-rc.5`**：未采用。本次任务聚焦 `0.4.0-alpha.1` 适配，不顺带切换默认内置的稳定 `latest` 版本。
3. **在 `dsh update` 中自动备份或改写 `$DSH_HOME` 下的配置/存储**：未采用。沿用项目一贯的只读迁移提示原则，避免静默修改用户配置文件或产生意外副本。
4. **在 Termux 本机完整编译上游 `dsh-src` monorepo 以验证编译产物**：未采用。本机编译成本高且与 CI 环境不一致；改为源码级静态审计 + `tests/run.sh all`（覆盖 npm `latest`/`next`/`alpha`），待 npm 发布 `0.4.0-alpha.1` 或通过 `pre-release.yml` 在 ARM64 CI 上完成源码打包实测。

## Consequences

- `dsh-termux` 保持对现有 npm 发布通道（`0.3.0-rc.4`、`0.3.0-rc.5`、`0.3.0-alpha.1`）的稳定构建与全量补丁兼容，同时为 `0.4.0-alpha.1+` 用户提供即时的回退备份与配置迁移预警。
- 已知约束：`0.4.0-alpha.1` 尚未在 npm 上提供 tarball，本次未对该版本的编译后 `lib/*.js` 产物运行 `tests/patch-matrix.sh` 或真机 `dsh-staging` 冒烟；待 npm 发布或触发 `pre-release.yml` 构建后应补充实测验证。
