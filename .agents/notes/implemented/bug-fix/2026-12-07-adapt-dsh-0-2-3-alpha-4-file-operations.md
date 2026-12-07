# Agent Note: 适配 dsh 0.2.3-alpha.4 共享文件操作抽离并发布 v2.0.1

Status: implemented

## Problem

上游 `@deepseek-ai/dsh@0.2.3-alpha.4`（npm `alpha` 通道）为了与新增的实验性 SSH Environment 插件共享文件读写与原子发布逻辑，将 `@deepseek-ai/dsh-fs-local` 中的 `writeFileAtomic` 抽离至独立新包 `@deepseek-ai/dsh-util-file-operations` 的 `fileOperation()` / `publish()` 中。

这导致本项目原有强制补丁 `patches/dsh-fs-local-link-fallback.patch` 在 `0.2.3-alpha.4` 上因目标函数移除而触发 `version drift` 失败，阻断了 `dsh update -t alpha`、`scripts/setup.sh`、`scripts/staging.sh` 及 CI `patch-matrix`。同时，`tests/probes.sh` 的 Probe 1 仍直接模拟旧版 `LocalFileSystem.prototype.writeText` 内部结构，在 `0.2.3-alpha.4` 上也会失效。

此外，用户需要发新版本以刷新 GitHub Release 上的 `dsh-termux-patches.tar.gz`（让现有 `v2.0.0` 安装的 `dsh update` 自动拉取新补丁），并在中英文 README 中简明推荐配套的 `termux-glibc-nss-netd` 项目以解决 glibc DNS 超时与 Android VPN FakeIP 问题。

## Decision

1. **新增条件补丁 `patches/dsh-util-file-operations-link-fallback.patch`**：
   - 作用于 `dsh-util-file-operations/lib/index.js` 中 `fileOperation()` 内 `publish` 的 `options.createIfAbsent === true` 分支；
   - 当 `(hooks.linkFile ?? fs.link)(tempPath, path)` 返回 `EACCES`/`EPERM`/`ENOTSUP`/`EOPNOTSUPP` 时回退到 `await fs.rename(tempPath, path)`，保留 `EEXIST` 走 `guardedCreateFailure` 抛出 `FS_NOT_OBSERVED` 的既有语义；
   - 严格遵守上游 `fileOperation()` 可通过 `Function.prototype.toString()` 序列化到远端环境求值的不变量：补丁仅引用函数内既有局部变量（`error`、`codeOf`、`fs`、`tempPath`、`path`、`display`、`guardedCreateFailure`）与 JS 全局方法，不引入任何模块级 import 或外部闭包；
   - 登记为条件补丁（marker：`dsh-termux-file-ops-link-fallback`，precondition：`await (hooks.linkFile ?? fs.link)(tempPath, path);`）。
2. **保留对 `0.2.2-rc.5` 与 `0.2.3-alpha.3` 的向后兼容**：
   - 在 `lib/patches.sh` 的 `DSH_PATCH_SET` 中将 `dsh-fs-local-link-fallback.patch` 转为条件补丁（precondition：`await linkFile(tempPath, absolutePath);`），从而在 `0.2.2-rc.5`–`0.2.3-alpha.3` 正常应用、在 `0.2.3-alpha.4+` 显式跳过。
3. **更新真机行为探针 `tests/probes.sh`（Probe 1）**：
   - 检测是否存在 `@deepseek-ai/dsh-util-file-operations/lib/index.js`：存在时校验 `dsh-termux-file-ops-link-fallback` marker，实测 `fileOperation` 在 `hooks.linkFile` 抛 `EACCES` 时回退 `rename` 成功创建文件，并验证再次 `createIfAbsent` 写入已存在文件时仍抛出 `FS_NOT_OBSERVED`；不存在时保留旧版 `LocalFileSystem.prototype.writeText` 探针路径。
4. **文档与发版**：
   - 同步更新 `PATCHES.md`、`RELEASE_NOTES.md`，在中英文 `README.md` / `README.en.md` 的常见问题与相关文档区块补充 `termux-glibc-nss-netd` 的简短说明与一键安装命令；
   - 单独提交 `VERSION` bump 至 `2.0.1`，并推送 `main` 与快进 `release` 分支触发 `release.yml` 发布 `v2.0.1`。

## Alternatives considered

1. **直接替换 `dsh-fs-local-link-fallback.patch` 并放弃 `0.2.2-rc.5` 兼容**：
   - 否决。当前 npm `latest`/`next` 通道仍为 `0.2.2-rc.5`，且 `DSH_NPM_SUPPORT_FLOOR` 为 `0.2.2-rc.5`。放弃兼容会直接破坏所有默认通道用户的安装与更新。
2. **仅修改 `dsh-fs-local` 传入自定义 `hooks.linkFile` 绕过 `dsh-util-file-operations`**：
   - 否决。`dsh-util-file-operations` 是共享底层包，直接在其 `publish` 处补丁可统一覆盖所有本地调用方，且与 `dsh-session-persistence-*`、`dsh-attachment-local` 等其他硬链接回退补丁保持一致的层次与可审计性。
3. **不发新版本，仅更新 `main` 分支**：
   - 否决。已安装用户的 `dsh update` / `dsh update patches` 从 GitHub `releases/latest` 拉取 `dsh-termux-patches.tar.gz`，不发 `v2.0.1` 则用户无法直接通过 `dsh update -t alpha` 升级到 `0.2.3-alpha.4`。

## Consequences

- **直接收益**：`dsh-termux` 完整适配 `0.2.3-alpha.4`，同时保持对 `0.2.2-rc.5` 与 `0.2.3-alpha.3` 的零破坏兼容；`v2.0.1` 发布后，存量用户执行 `dsh update -t alpha` 将自动刷新补丁集并顺利升级。
- **验证基线**：
  - `bash tests/run.sh all --require-shellcheck` 全绿（19 个脚本 `bash -n` 与 `shellcheck 0.11.0` 通过，15 个补丁注册一致，单测与文档链接校验通过，`patch-matrix` 覆盖 `0.2.2-rc.5` 与 `0.2.3-alpha.4`）；
  - `PATCH_MATRIX_VERSIONS="0.2.2-rc.5 0.2.3-alpha.3 0.2.3-alpha.4" bash tests/patch-matrix.sh` 3 个版本 × 15 个补丁全部通过（应用 + marker + 幂等重打 + 干净回退）；
  - Termux 真机隔离环境 `scripts/staging.sh install -t alpha -y` 成功安装 `0.2.3-alpha.4`，`tests/run.sh probe` 全部 7 项探针通过（含 `dsh-util-file-operations` 回退与 `FS_NOT_OBSERVED` 断言、Landlock `$TMPDIR`、附件 0311 祖先目录保存、`dsh-terminal-bash` + `node-pty`、`dsoffice` 直执、`dsh web` 启动与 Android 跨站导航 200 / `SameSite=Lax` / 跨站 CORS 403）。
- **后续约束**：当上游未来将 `latest` 升级至 `0.2.3-alpha.4+` 且提升 `DSH_NPM_SUPPORT_FLOOR` 时，可一并清理退休的 `dsh-fs-local-link-fallback.patch`。
