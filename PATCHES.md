# Android / Termux 适配与补丁索引

本项目在 Termux 的 `glibc` 运行时上直接执行官方 Linux `arm64` Node.js，不编译任何原生模块。所有为适配 Android 行为差异而引入的改动均登记于此，分为两类：

- **补丁（`patches/*.patch`）**：作用于 `app/node_modules/@deepseek-ai/*/lib/` 编译产物，统一登记在 [lib/patches.sh](lib/patches.sh) 的 `DSH_PATCH_SET`。
- **环境修复（[lib/common.sh](lib/common.sh)）**：不改上游代码，通过 ELF interpreter 配置与启动包装器适配 Android 规则。

## 适配总览

| # | 问题现象 | 根因 | 处理方式 | 对应文件 |
|---|---|---|---|---|
| 1 | 会话保存、文件写入、SQLite 归档与 LiveShare 报 `EACCES: link` | Android SELinux 禁止应用私有目录创建硬链接 | 捕获 `EACCES`/`EPERM`/`ENOTSUP`/`EOPNOTSUPP` 回退到同目录 `rename()`/`renameSync()` | 见 [硬链接回退补丁](#1-硬链接-eacces-回退) |
| 2 | 附件图片保存与 `read_image` 失败 | `dsh-attachment-local` 逐级 `fsync` 祖先目录到 `/`（`/data/data` 无读权限）且用 `link()` 发布 | 遇不可读祖先目录停止向上 `fsync`；发布回退 `rename()`，别名回退复制 | `dsh-attachment-local-*.patch` |
| 3 | `workspace-write` 沙箱下无法写 `$TMPDIR`、受限 Agent 终端报 `HISTFILE` 权限错误 | Landlock 仅授权 `/tmp` 遗漏 `os.tmpdir()`（`$PREFIX/tmp`）；`dsh-api-terminal-controller` 又将 `HISTFILE` 写死 `/tmp` | 在 `landlockProfileArgs` 加入 `tmpdir()`；将受限终端 `historyFile` 改为 `os.tmpdir()` | `dsh-sandbox-local-landlock-tmpdir.patch`、`dsh-api-terminal-controller-history-tmpdir.patch` |
| 4 | `dsh web` 自动打开浏览器报 401 或纯文本 `forbidden`（403） | Android `VIEW` Intent 导航被 Chromium 标为 `Sec-Fetch-Site: cross-site`，既拒发 `SameSite=Strict` Cookie，又触发 `0.2.3+` 的跨站拦截 | 会话 Cookie 改为 `SameSite=Lax`；仅豁免顶层 `GET`/`HEAD` 文档导航 | 见 [浏览器认证与跨站导航](#4-浏览器认证与跨站顶层导航) |
| 5 | persistent bash / `dsh-terminal-bash` 启动报 `ENOENT` | 上游硬编码 `DEFAULT_BASH_SHELL = "/bin/bash"`，Termux 无此路径 | 改为 `"bash"`，通过 `PATH` 解析 | `dsh-terminal-bash-default-shell.patch` |
| 6 | 辅助子进程与 `dsoffice` 执行失败 / 参数被拆词 | `grun` 使 `process.execPath` 指向 `ld.so`；`0.2.3+` 新增动态 glibc ELF `dsoffice` | `patchelf --set-interpreter` 指向 Termux glibc loader 并直执 | [lib/common.sh](lib/common.sh) |
| 7 | `dsh web` 找不到浏览器 | `process.platform === "linux"` 触发 freedesktop `xdg-open`，Android 无桌面环境 | 包装器将 `$BROWSER` 指向 `bin/dsh-open`（URL 走 `termux-open-url`，文件走 `termux-open`） | [lib/common.sh](lib/common.sh) |
| 8 | 缺少独立更新入口 | Release 安装不含仓库目录 | 包装器拦截首参数 `dsh update` 转交内置 `scripts/update.sh` | [lib/common.sh](lib/common.sh) |

---

## Part I：补丁说明

所有补丁由 [lib/patches.sh](lib/patches.sh) 的 `DSH_PATCH_SET` 单点驱动，格式为 `<patch>:<rel>:<marker>[:<precondition>]`。带第 4 段 `<precondition>` 的为**条件补丁**（仅当目标文件存在且包含该特征串时才应用，用于兼容 `0.2.2` 与 `0.2.3+` 差异）；应用脚本会自动处理 git worktree 前缀并做幂等校验与 marker 校验。

### 1. 硬链接 EACCES 回退

Android 内核 SELinux 禁止在应用私有存储内调用 `link(2)`。以下 9 个补丁在平台拒绝硬链接时做兼容回退：其中 `dsh-util-file-operations` 与 `dsh-exec-host` 守护进程的 `createIfAbsent` 路径使用 `fs.copyFile(..., COPYFILE_EXCL)`（内核 `O_CREAT | O_EXCL`）以保留并发排他创建与 `EEXIST` 语义；其余路径在进程/跨进程锁保护下或原子替换语义下回退到同文件系统 `rename()` / `renameSync()`：

| 补丁文件 | 目标文件 | 说明 |
|---|---|---|
| `dsh-session-persistence-jsonl-link-fallback.patch` | `dsh-session-persistence-jsonl/lib/index.js` | 会话日志发布；在错误分支动态 `import("node:fs/promises")` 避免受顶部 import 变动影响 |
| `dsh-session-persistence-jsonl-migration-link-fallback.patch` | `dsh-session-persistence-jsonl/lib/index.js` | 旧会话格式迁移发布（`publishCurrentExclusive`，条件应用） |
| `dsh-session-persistence-jsonl-worker-link-fallback.patch` | `dsh-session-persistence-jsonl/lib/worker.cjs` | 迁移校验 Worker 内同路径副本（条件应用） |
| `dsh-fs-local-link-fallback.patch` | `dsh-fs-local/lib/index.js` | `0.2.2`–`0.2.3-alpha.3` `writeFileAtomic` 的 `options.createIfAbsent` 发布路径（条件应用） |
| `dsh-util-file-operations-link-fallback.patch` | `dsh-util-file-operations/lib/index.js` | `0.2.3-alpha.4+` 共享文件操作 `publish` 的 `createIfAbsent` 发布路径（条件应用；回退到 `fs.copyFile(..., COPYFILE_EXCL)` 保留并发排他性；仅使用函数内局部变量以兼容远端环境源码求值） |
| `dsh-exec-host-daemon-link-fallback.patch` | `dsh-exec-host/lib/daemon.js` | `0.3.0+` `dsh-exec-host` 打包守护进程内嵌的 `fileOperation` `createIfAbsent` 发布路径（条件应用；回退到 `fs.copyFile(..., COPYFILE_EXCL)` 保留并发排他性；仅使用函数内局部变量） |
| `dsh-exec-host-ssh-link-fallback.patch` | `dsh-exec-host-ssh/lib/index.js` | `0.3.0+` SSH 远端引导脚本首次落盘 `daemon.js` 的 `fs.linkSync` 回退（条件应用；兼容 SSH 连接另一台 Termux 设备，持锁下先确认目标不存在再 `renameSync`） |
| `dsh-session-persistence-sqlite-link-fallback.patch` | `dsh-session-persistence-sqlite/lib/index.js` | `0.2.3+` SQLite 会话归档与路由标记发布（条件应用） |
| `dsh-experimental-liveshare-link-fallback.patch` | `dsh-experimental-liveshare/lib/index.js` | `0.2.3+` LiveShare `publishClaim` 的 `linkSync`（条件应用） |

### 2. 附件存储持久化

- `dsh-attachment-local-durable-walk.patch`：`syncDirectory()` 打开目录遇 `EACCES`/`EPERM` 视为持久化边界直接返回（Android app uid 无法打开 `/data/data`、`/data`、`/`）。
- `dsh-attachment-local-link-fallback.patch`：`publishStagedObject` 回退到 `rename()`；`publishImmutableAlias` 回退到复制写入（避免移动源文件），仍由后续摘要校验仲裁一致性。

### 3. Landlock 与 `$TMPDIR` 适配

- `dsh-sandbox-local-landlock-tmpdir.patch`：`landlockProfileArgs` 在 `workspace-write` 模式下追加 `tmpdir()`，使受限子进程可正常使用 `$TMPDIR`（`mktemp` 等）。规则在 `execve` 时绑定至 inode，子进程修改环境变量无法扩大权限。
- `dsh-api-terminal-controller-history-tmpdir.patch`：受限 Agent 终端（`workspace-write`）原先将 bash `HISTFILE` 硬编码到 `/tmp/dsh-agent-history-${id}`（Termux `/tmp` 不可写，导致每条命令后报 `Permission denied`）；改为动态 `import("node:os")` 取 `tmpdir()`，落入已由 Landlock 放行的 `$PREFIX/tmp`，并在终端退出后由 `removeHistory()` 正常清理。

### 4. 浏览器认证与跨站顶层导航

Android 通过 `android.intent.action.VIEW` 拉起浏览器，Chromium 将该次导航（以及 `303` 重定向和刷新）归类为 `Sec-Fetch-Site: cross-site`：

- `dsh-client-connection-samesite-lax.patch`（`0.2.2`，条件 `dsh-auth-`）
- `dsh-host-authentication-token-samesite-lax.patch`（`0.2.3+`，条件 `dsh-auth-`）
- `dsh-client-remote-connection-samesite-lax.patch`（`0.2.3-alpha.3`–`0.2.3-alpha.4`，条件 `createSessionCookie(request, secure)`）
- `dsh-client-remote-connection-sign-cookie-samesite-lax.patch`（`0.3.0+`，条件 `signCookie(payload, secure)`）
  将浏览器会话 Cookie 从 `SameSite=Strict` 改为 `SameSite=Lax`（跨站 `fetch`/XHR/表单 `POST` 仍不携带）。
- `dsh-client-connection-cross-site-navigate.patch`（`0.2.3+`，条件 `ctx.on("webserver/authorize",`）：遵循 W3C Fetch Metadata Resource Isolation Policy，在 `isTrustedApiRequest` 中仅豁免顶层 `GET`/`HEAD` 文档导航（`Sec-Fetch-Mode: navigate` 且 `Sec-Fetch-Dest: document`），所有跨站 `fetch`/XHR、WebSocket、`iframe` 与 `POST` 仍一律 `403` 拦截，且 `GET /` 仍须通过 `HttpOnly` 会话 Cookie 认证。

### 5. `dsh-terminal-bash` 默认 Shell

- `dsh-terminal-bash-default-shell.patch`：将 `DEFAULT_BASH_SHELL` 从 `"/bin/bash"` 改为 `"bash"`，通过 `PATH` 查找（同时兼容 Termux `$PREFIX/bin/bash` 与标准 Linux，已实测 `node-pty` 与 `landlock-run` 均可直接执行）。

---

## Part II：环境修复（[lib/common.sh](lib/common.sh)）

### 直接执行 glibc ELF（Node.js 与 `dsoffice`）

- `configure_glibc_node` 与 `configure_glibc_app_binaries` 通过 `patchelf --set-interpreter` 将 Node 与 `0.2.3+` 新增的 `@deepseek-ai/libreoffice-kit-linux-arm64-glibc/bin/dsoffice` 指向 Termux glibc loader。
- **两条铁律**：① **绝不同时传 `--set-rpath`**（实测会导致 arm64 Node 段错误）；② **绝不原地修改**，始终采用 `复制 → patchelf → 校验 → 原子 mv`，避免正在运行的进程因 mmap 改写触发 `SIGBUS`。

### Android 浏览器交接（`bin/dsh-open`）

- `bin/dsh` 启动器默认导出 `BROWSER=<runtime>/bin/dsh-open`（已有外部 `$BROWSER` 时优先保留）。
- `dsh-open` 按参数分发：`http(s)://` 走 `termux-open-url`，本地文件路径（如 `.html`/`.svg`）走 `termux-open`。

### `dsh update` 快捷入口

- 上游 `dsh` 无 `update` 子命令，`bin/dsh` 仅在 `$1 = "update"` 时拦截并 `exec bash <runtime>/scripts/update.sh "$@"`，其余参数原样透传给上游 CLI。

---

## 补丁漂移再生指南

当上游新版改动目标文件导致 `tests/run.sh matrix` 或 `dsh update` 报错时，可按如下步骤快速再生补丁：

```sh
# 1. 拉取对应子包到仓库外临时目录并初始化临时 git 仓库（兼容 Termux 与标准 Linux）
REGEN_DIR="${TMPDIR:-/tmp}/regen" && mkdir -p "$REGEN_DIR" && cd "$REGEN_DIR"
npm pack @deepseek-ai/<pkg>@<version>
tar -xzf deepseek-ai-*.tgz
mkdir -p <pkg> && mv package/lib <pkg>/lib
git init && git add -A && git commit -m "pristine"

# 2. 手动应用相同修改到目标文件（如 index.js、worker.cjs、daemon.js）后导出补丁
git diff -- <pkg>/lib/<file> > /path/to/dsh-termux/patches/<patch-file>.patch

# 3. 回归验证
cd /path/to/dsh-termux
bash tests/run.sh all --require-shellcheck
```
