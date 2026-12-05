# Agent Note: 适配 DeepSeek Harness 0.2.3-alpha.3（拆分认证、SQLite/LiveShare 补丁与 dsoffice ELF）

Status: implemented

## Problem

在完成 `0.2.2-rc.5`（最新 RC）适配后，在隔离目录中拉取并全仓审计当前最新发布的 `@deepseek-ai/dsh@0.2.3-alpha.3`（`alpha` dist-tag，新增约 30 个 `@deepseek-ai/*` 子包），虽然 `0.2.2-rc.5` 的 9 条补丁在 `patch-matrix` 中表面全绿，但全仓审计暴露出 **4 类静默不兼容风险**：

1. **浏览器认证迁移导致 `SameSite=Strict` 回归**：上游将浏览器会话 Cookie 签发从 `dsh-client-connection` 拆分到了新包 `dsh-host-authentication-token`（`sessionCookie`）与 `dsh-client-remote-connection`（`createSessionCookie`）。原 `dsh-client-connection-samesite-lax.patch` 因前置条件 `dsh-auth-` 消失而静默跳过，导致 `0.2.3-alpha.3` 的 `dsh web` 重新输出 `SameSite=Strict`。
2. **新增硬链接调用点**：
   - 新包 `dsh-session-persistence-sqlite/lib/index.js` 在会话归档（`archiveSession`）与路由标记发布两处调用 `await link(...)`。
   - `dsh-experimental-liveshare/lib/index.js` 新增 `publishClaim` 调用 `linkSync(staged, path)`。
   - 上述位置在 Android SELinux 应用私有目录均会触发 `EACCES: link`。
3. **新增动态链接 glibc ELF 二进制**：上游将 `libreoffice-kit-wasm` 替换为 `@deepseek-ai/libreoffice-kit-linux-arm64-glibc/bin/dsoffice`（225MB），其 ELF interpreter 指向 `/lib/ld-linux-aarch64.so.1`，在 Termux 上直接执行会报 `ENOENT`。
4. **Node.js 引擎版本下限收紧**：`0.2.3-alpha.3` 的 `engines.node` 升至 `^24.22.3 || >=26.13.1`（原校验规则为 `>=24.9.0`）。

## Decision

1. **补齐 4 条条件补丁（与 `0.2.2-rc.5` 共存无冲突）**：
   - `patches/dsh-host-authentication-token-samesite-lax.patch`（条件 `dsh-auth-`，marker `dsh-termux-host-auth-samesite-lax`）：将 `sessionCookie` 改为 `SameSite=Lax`。
   - `patches/dsh-client-remote-connection-samesite-lax.patch`（条件 `createSessionCookie(request, secure)`，marker `dsh-termux-remote-samesite-lax`）：将远程会话 Cookie 改为 `SameSite=Lax`。
   - `patches/dsh-session-persistence-sqlite-link-fallback.patch`（条件 `publishNewFileWin32(staging, destination)`，marker `dsh-termux-sqlite-link-fallback`）：两处 `link()` 均在 `EACCES`/`EPERM`/`ENOTSUP`/`EOPNOTSUPP` 时回退到同目录 `rename()`。
   - `patches/dsh-experimental-liveshare-link-fallback.patch`（条件 `function publishClaim(path, record, hostId)`，marker `dsh-termux-liveshare-link-fallback`）：`linkSync()` 在平台拒绝硬链接时回退到 `renameSync()`，`EEXIST` 仍返回 `false`。
   - 所有条件前置串均取自补丁未删除的上下文行，避免应用后条件翻转；在 `0.2.2-rc.5` 上自动跳过，在 `0.2.3-alpha.3` 上全部应用并校验。
2. **新增 `configure_glibc_app_binaries` 自动修复内置 glibc ELF**：
   - 在 `lib/common.sh` 新增 `configure_glibc_app_binaries <app_dir>`，沿用与 `configure_glibc_node` 相同的安全流程（仅 `--set-interpreter`、复制 → `patchelf` → 原子 `mv`、幂等短路），自动修复 `@deepseek-ai/libreoffice-kit-linux-arm64-glibc/bin/dsoffice`。
   - 接入 `scripts/apply-patches.sh`、`scripts/wire-launcher.sh`、`scripts/update.sh` 与 `packaging/install.sh`，并在 `tests/probes.sh` 新增 `dsoffice` 直执探针。
3. **收紧 Node.js 版本校验**：
   - 更新 `lib/common.sh` 的 `validate_node_version`、`scripts/setup.sh` 提示与 `tests/unit.sh` 单测以精确对齐 `^24.22.3 || >=26.13.1`（当前钉选的 `NODE_VERSION=24.23.0` 满足要求）。
4. **更新 `PATCHES.md`**：补齐 Fix 10/11/12 与 Patch 10 章节说明。

## Alternatives considered

1. **直接放弃 `0.2.2-rc.5` 兼容、将 `DSH_NPM_SUPPORT_FLOOR` 升至 `0.2.3-alpha.3`**：
   - 未采用。目前 npm `latest` / `next` 仍指向稳定 RC `0.2.2-rc.5`，而 `0.2.3-alpha.3` 仅为 `alpha` 通道；使用条件补丁可同时无损覆盖 `latest`（`0.2.2-rc.5`）与 `alpha`（`0.2.3-alpha.3`）。
2. **忽略 `dsoffice` 的 ELF interpreter 修复（留待调用时失败）**：
   - 未采用。实测仅做 `patchelf --set-interpreter` 即可让 `dsoffice` 在 Termux 原生运行，复用现有 `patchelf` 基础设施成本极低且能避免文档工具在 Termux 上无声失效。

## Consequences

- **直接收益**：同一套补丁集与运行时脚本同时完整适配当前最新 RC（`0.2.2-rc.5`）与最新预览版（`0.2.3-alpha.3`），`dsh web` Cookie 认证、SQLite 会话归档、LiveShare 声明发布与 `dsoffice` 二进制在 Termux 均可正常工作。
- **验证基线**：`tests/run.sh all --require-shellcheck`（含 `0.2.2-rc.5` 与 `0.2.3-alpha.3` 双版本 `patch-matrix`）与 `tests/run.sh probe`（在两棵隔离树上实测启动、`SameSite=Lax`、硬链接回退、Landlock、附件持久化、`node-pty` 与 `dsoffice`）均全绿。
