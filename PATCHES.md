# Android / Termux 适配与补丁索引

本项目在 Termux 的 `glibc` 运行时上直接执行官方 Linux `arm64` Node.js，不编译任何原生模块。所有为适配 Android 行为差异而引入的改动分为两类：

- **声明式 Node.js 补丁引擎（[patches/apply.mjs](patches/apply.mjs) + [patches/rules.mjs](patches/rules.mjs)）**：零外部依赖、零 `git` 依赖，通过内置 Node.js 对 `app/node_modules/@deepseek-ai/*/lib/` 编译产物执行精确锚点替换、自动备份原始文件并维护 SHA-256 清单（`app/.dsh-termux-patches/manifest.json`），写入后自动执行 `node --check` 语法校验与全局不变量断言。
- **环境修复（[lib/common.sh](lib/common.sh)）**：不改上游代码，通过 ELF interpreter 配置与启动包装器适配 Android 规则。

> `patches/compat-v2.patch` 与 `lib/patches.sh` 中的单条 `DSH_PATCH_SET` 仅用于让 `v2.2.1` 老用户在运行 `dsh update` 或 `dsh update patches` 时通过单跳自升级无缝切换到 `v3.0.0` 新引擎。

## 适配总览

| # | 问题现象 | 根因 | 处理方式 | 对应规则 ID |
|---|---|---|---|---|
| 1 | 会话保存、文件写入、SQLite 归档与 LiveShare 报 `EACCES: link` | Android SELinux 禁止应用私有目录创建硬链接 | 捕获 `EACCES`/`EPERM`/`ENOTSUP`/`EOPNOTSUPP` 回退到 `rename()`/`renameSync()` 或 `COPYFILE_EXCL` | 见 [硬链接回退规则](#1-硬链接-eacces-回退) |
| 2 | 附件图片保存与 `read_image` 失败 | `dsh-attachment-local` 逐级 `fsync` 祖先目录到 `/`（`/data/data` 无读权限）且用 `link()` 发布 | 遇不可读祖先目录停止向上 `fsync`；发布回退 `rename()`，别名回退 `writeFile(..., { flag: "wx" })` | `attachment-local-durability-and-link` |
| 3 | `workspace-write` 沙箱下无法写 `$TMPDIR`、受限 Agent 终端报 `HISTFILE` 权限错误 | Landlock 仅授权 `/tmp` 遗漏 `os.tmpdir()`（`$PREFIX/tmp`）；`dsh-api-terminal-controller` 又将 `HISTFILE` 写死 `/tmp` | 在 `landlockProfileArgs` 加入 `tmpdir()`；将受限终端 `historyFile` 改为 `os.tmpdir()` | `sandbox-landlock-tmpdir`、`terminal-controller-history-tmpdir` |
| 4 | `dsh web` 自动打开浏览器报 401 或纯文本 `forbidden`（403） | Android `VIEW` Intent 导航被 Chromium 标为 `Sec-Fetch-Site: cross-site`，既拒发 `SameSite=Strict` Cookie，又触发 `0.2.3+` 的跨站拦截 | 会话 Cookie 改为 `SameSite=Lax`；仅豁免顶层 `GET`/`HEAD` 文档导航 | `samesite-lax`、`client-connection-cross-site-navigate` |
| 5 | persistent bash / `dsh-terminal-bash` 启动报 `ENOENT` | 上游硬编码 `DEFAULT_BASH_SHELL = "/bin/bash"`，Termux 无此路径 | 改为 `"bash"`，通过 `PATH` 解析 | `terminal-bash-default-shell` |
| 6 | 辅助子进程与 `dsoffice` 执行失败 / 参数被拆词 | `grun` 使 `process.execPath` 指向 `ld.so`；`0.2.3+` 新增动态 glibc ELF `dsoffice` | `patchelf --set-interpreter` 指向 Termux glibc loader 并直执 | [lib/common.sh](lib/common.sh) |
| 7 | `dsh web` 找不到浏览器 | `process.platform === "linux"` 触发 freedesktop `xdg-open`，Android 无桌面环境 | 包装器将 `$BROWSER` 指向 `bin/dsh-open`（URL 走 `termux-open-url`，文件走 `termux-open`） | [lib/common.sh](lib/common.sh) |
| 8 | 缺少独立更新入口 | Release 安装不含仓库目录 | 包装器拦截首参数 `dsh update` 转交内置 `scripts/update.sh` | [lib/common.sh](lib/common.sh) |
| 9 | `dsh web` 交付卡片提示「此主机没有可用的桌面」，无法外部打开文件/文件夹 | 上游 `canOpenNativePath()` 在 Linux 仅认 `WSL`/`DISPLAY`/`WAYLAND_DISPLAY`，且缺少 `.desktop`/`gio` 关联与目录打开能力 | 文件打开返回 3 项 `termux-open` 原生动作；「在应用中打开」始终提供「终端」，仅当检测到 15 款常见 TUI 文件管理器（如 `yazi`/`joshuto`/`xplr`/`clifm`）时才显示「文件管理器」且正常退出（`q`）自动切回浏览器；「显示文件位置」优先用 TUI 高亮定位文件，否则 `/sdcard` 走系统 `DocumentsUI`、`$HOME` 等回退 Termux 会话 | `native-command-termux-desktop`、`open-in-app-termux-filemanager` |
| 10 | `dsh web` 中 Agent 或侧边栏终端执行 `date` 及 Node `Date`/`Intl` 显示 UTC 而非设备本地时区 | 启动器曾将 `glibc/bin` 前置在 `PATH` 覆盖了 Termux bionic `date`（glibc 缺少 `localtime`/`zoneinfo`）；且 glibc Node 不读取 Android `persist.sys.timezone` | 将 `glibc/bin` 改为追加到 `PATH` 末尾，并在未设置 `$TZ` 时从 `getprop persist.sys.timezone` 注入 IANA 时区 | [lib/common.sh](lib/common.sh) |

---

## Part I：声明式补丁规则（15 条）

规则定义在 [patches/rules.mjs](patches/rules.mjs)，由 [patches/apply.mjs](patches/apply.mjs) 统一执行（[lib/patches.sh](lib/patches.sh) 仅作薄 Shell 封装）：

- **严格匹配数断言**：每条规则默认要求精确命中 `1` 次（`replaceExact`），`0` 次或超过预期立即报错中止，防止静默跳过。
- **原始备份与确定性回退**：每次修改前将原始字节写入 `app/.dsh-termux-patches/pristine/<rel>` 并记录 `pristineSha256` / `patchedSha256`；重打补丁时直接从原始备份恢复后重算，回退（`reverse`）可逐字节恢复原文件。
- **内置语法检查与全局不变量**：每次写入后自动执行 `node --check`，并校验 `GLOBAL_INVARIANTS`（无残留 `HttpOnly; SameSite=Strict`、无 `DEFAULT_BASH_SHELL = "/bin/bash"`、无硬编码 `/tmp/dsh-agent-history-`）。

### 1. 硬链接 EACCES 回退

| 规则 ID | 目标文件 | 说明 |
|---|---|---|
| `jsonl-materialize-link` | `dsh-session-persistence-jsonl/lib/index.js` | 会话日志发布；动态 `import("node:fs/promises")` 避免受顶部 import 变动影响 |
| `jsonl-migration-link` | `dsh-session-persistence-jsonl/lib/index.js`、`lib/worker.cjs` | 旧会话格式迁移发布（`publishCurrentExclusive`，条件应用） |
| `fs-local-legacy-link` | `dsh-fs-local/lib/index.js` | `0.2.2`–`0.2.3-alpha.3` `writeFileAtomic` 的 `createIfAbsent` 路径（条件应用） |
| `file-ops-create-if-absent` | `dsh-util-file-operations/lib/index.js`、`dsh-exec-host/lib/daemon.js` | `0.2.3-alpha.4+` 共享文件操作与 `0.3.0+` 守护进程 `createIfAbsent` 路径；回退 `fs.copyFile(..., COPYFILE_EXCL)` 保留并发排他性（仅使用函数内局部变量） |
| `exec-host-ssh-daemon-link` | `dsh-exec-host-ssh/lib/index.js` | SSH 远端引导脚本首次落盘 `daemon.js` 的 `fs.linkSync` 回退（持锁先判 `inspect() === null` 再 `renameSync`） |
| `sqlite-link-fallback` | `dsh-session-persistence-sqlite/lib/index.js` | SQLite 会话归档与路由标记发布（条件应用） |
| `liveshare-claim-link-fallback` | `dsh-experimental-liveshare/lib/index.js` | LiveShare `publishClaim` 的 `linkSync`（条件应用） |

### 2. 附件存储持久化（`attachment-local-durability-and-link`）

- `syncDirectory()` 打开目录遇 `EACCES`/`EPERM` 视为持久化边界直接返回（Android app uid 无法打开 `/data/data`、`/data`、`/`）。
- `publishStagedObject` 回退到 `rename()` 并跳过后续 `unlink(staged.path)`。
- `publishImmutableAlias` 回退到 `writeFile(target, await readFile(source), { flag: "wx" })`，既保留源文件又避免竞态目标已 `chmod(0400)` 时报 `EACCES`。

### 3. Landlock 与 `$TMPDIR` 适配

- `sandbox-landlock-tmpdir`：`landlockProfileArgs` 在 `workspace-write` 模式下追加 `tmpdir()`。
- `terminal-controller-history-tmpdir`：受限 Agent 终端 `HISTFILE` 改为动态 `import("node:os")` 取 `tmpdir()`（`$PREFIX/tmp`）。

### 4. 浏览器认证与跨站顶层导航

- `samesite-lax`：一条规则统一覆盖 `dsh-client-connection`、`dsh-host-authentication-token` 与 `dsh-client-remote-connection`（兼容 `0.2.2`–`0.4.x`），将 `HttpOnly; SameSite=Strict` 改为 `HttpOnly; SameSite=Lax`。
- `client-connection-cross-site-navigate`：遵循 W3C Fetch Metadata Resource Isolation Policy，在 `isTrustedApiRequest` 中仅豁免顶层 `GET`/`HEAD` 文档导航（`Sec-Fetch-Mode: navigate` 且 `Sec-Fetch-Dest: document`）。

### 5. `dsh-terminal-bash` 默认 Shell

- `terminal-bash-default-shell`：将 `DEFAULT_BASH_SHELL` 从 `"/bin/bash"` 改为 `"bash"`，通过 `PATH` 解析。

### 6. Android / Termux 桌面文件与文件夹打开

- `native-command-termux-desktop`（`dsh-native-command/lib/index.js`，条件应用）：仅当检测到 `TERMUX_VERSION` 或 `PREFIX` 含 `com.termux` 时启用（不影响普通无头 Linux）：
  - `canOpenNativePath()` 返回 `true`，恢复交付卡片、文档预览与右键菜单中的外部打开入口。
  - `queryFileApplications()` 直接返回 `termux:open`（`Android`，默认）、`termux:chooser`（`Android · Choose app`）、`termux:share`（`Android · Share`），避免调用不存在的 Linux `.desktop` / `gio mime`。
  - `openNativeFileApplication()` / `openNativePathWithIntent()` 调用 `termux-open --view` / `--view --chooser` / `--send`；对 `openNativeTextFile()`（`intent === "text-editor"`，如设置页打开 `cordis.patch.yml`）以及 Android `MimeTypeMap` 未映射或误判的常见配置/代码文件（如 `.yml`/`.yaml`/`.toml`/`.json`/`.ts`/`.sh`/`Makefile` 等）自动附带 `--content-type text/plain`，避免回落为 `application/octet-stream` 或 `video/mp2ts`。
  - `revealNativePath()` 与目录打开：
    - **优先使用已安装的 Termux TUI 文件管理器（15 款）**：
      - 支持精准高亮选中目标文件（7 款）：`yazi`、`lf`、`ranger`（`--selectfile=`）、`vifm`（`--select`）、`nnn`、`joshuto`、`xplr`（`--force-focus`）。
      - 目录级打开（8 款）：`mc`、`spf`（superfile）、`broot`、`clifm`、`walk`、`fff`、`fm`、`cfm`。
      - 支持环境变量 `DSH_TERMUX_FILEMANAGER` 指定名称/绝对路径，或设为 `none`/`false`/`0` 禁用。通过 `am startservice` 调用 `com.termux/com.termux.app.RunCommandService` 经 `$PREFIX/bin/sh -c` 包裹运行 TUI（`--esa` 自动转义 `,` 为 `\,`）：按 `q` 正常退出（退出码 `0`）后自动执行 `am start -a android.intent.action.MAIN -c android.intent.category.APP_BROWSER --activity-reorder-to-front --activity-single-top` 切回浏览器原标签页并关闭临时会话；异常退出（非 `0`）留在 Termux 查看错误。支持 `DSH_TERMUX_RETURN_BROWSER` 指定非默认浏览器包名（走 `CATEGORY_LAUNCHER -p <pkg>`）或设为 `none`/`false`/`0` 关闭自动返回。
    - **未安装 TUI 文件管理器时的回退**：共享存储（`/storage/emulated/0`、`/sdcard`）显式指定 `-p com.google.android.documentsui`（失败再试 `-p com.android.documentsui`）打开 `content://com.android.externalstorage.documents/document/primary%3A...`（`vnd.android.document/directory`），避免隐式 `ACTION_VIEW` 被第三方文件管理器抢占；Termux `$HOME`、其他目录或 `DocumentsUI` 均失败时，通过 `RunCommandService`（`BACKGROUND=false`、`SESSION_ACTION=0`）切回 Termux 前台并在目标目录打开新会话，失败再回退拉起 `TermuxActivity`（原因：上游 `TermuxDocumentsProvider` 受系统权限 `MANAGE_DOCUMENTS` 保护且未实现 `findDocumentPath()`，第三方文件管理器直接报 `Permission Denial`，系统 `DocumentsUI` 也无法直达 `$HOME` 子目录）。
- `open-in-app-termux-filemanager`（`dsh-host-open-in-app/lib/index.js`，条件应用）：
  - 在 Termux 下始终补充注册 `terminal`（「终端」）入口，直接通过 `RunCommandService` 跳回 Termux 目标目录新会话（退出不强制跳回浏览器）。
  - **门控 `filemanager`（「文件管理器」）入口**：仅当存在 `am` 且检测到上述 15 款已安装的 TUI 文件管理器之一（或经 `DSH_TERMUX_FILEMANAGER` 指定）时才注册该入口，点击后直接拉起对应 TUI 打开工作区目录并在按 `q` 正常退出后自动切回浏览器（同样支持 `DSH_TERMUX_RETURN_BROWSER`）；未安装时隐藏「文件管理器」，避免与「终端」重复误导用户（路由上仍保留 `xdg-open` → `runShellOpen()` 兼容路径）。
- **Android / Termux 权限前提**（脚本不自动改动用户配置）：
  - 在系统设置中授予 Termux「显示在其他应用上层（悬浮窗）」（`SYSTEM_ALERT_WINDOW`），避免 Android 10+ 拦截后台拉起外部 App。
  - 在 `~/.termux/termux.properties` 中设置 `allow-external-apps = true` 并执行 `termux-reload-settings`，允许外部应用读取 `TermuxContentProvider` 分享出的文件及调用 Termux `RunCommandService` 跳回终端会话。

---

## Part II：环境修复（[lib/common.sh](lib/common.sh)）

### 直接执行 glibc ELF（Node.js 与 `dsoffice`）

- `configure_glibc_node` 与 `configure_glibc_app_binaries` 共用 `_dsh_patchelf_set_interpreter` 将 ELF interpreter 指向 Termux glibc loader。
- **两条铁律**：① **绝不同时传 `--set-rpath`**（实测会导致 arm64 Node 段错误）；② **绝不原地修改**，始终采用 `复制 → patchelf → 校验 → 原子 mv`。

### Android 时区与 `PATH` 顺序（`bin/dsh` 与 `run_glibc_node`）

- 将 `/data/data/com.termux/files/usr/glibc/bin` 从前置改为**追加**到 `PATH` 末尾，确保 `date`、`bash` 等用户态命令优先走 Termux bionic 版本（正确使用 Android tzdata 与系统集成），而 `node`、`dsoffice` 等 glibc ELF 已通过 patched interpreter 直接加载 glibc 库。
- 当未显式设置 `$TZ` 时，启动器从 `getprop persist.sys.timezone`（回退 `/system/bin/getprop`）读取 IANA 时区并导出到 `TZ`（如 `Asia/Shanghai`），确保 glibc Node 的 `Date`/`Intl` 与定时任务和手机本地时区一致（外部显式传入的 `$TZ` 始终优先）。

### Android 浏览器交接（`bin/dsh-open`）

- `bin/dsh` 启动器默认导出 `BROWSER=<runtime>/bin/dsh-open`（已有外部 `$BROWSER` 时优先保留）。
- `dsh-open` 按参数分发：`http(s)://` 走 `termux-open-url`，本地文件路径走 `termux-open`。

### `dsh update` 快捷入口与防降级保护

- `bin/dsh` 在 `$1 = "update"` 时拦截并 `exec bash <runtime>/scripts/update.sh "$@"`。
- `dsh update` 内置防降级保护：若目标版本低于当前安装版本，`-y` 模式默认拒绝（需 `--force`），跨 `0.4.0+ -> 0.3.x` 额外提示 v3 存储不兼容风险。

---

## 规则维护与验证

当上游新版改动目标文件导致 `tests/run.sh matrix` 报错时：

1. 根据报错中的规则 ID 与锚点说明，查看对应 npm 子包的编译后 `lib/*.js`。
2. 直接更新 [patches/rules.mjs](patches/rules.mjs) 中对应规则的锚点（保持 `replaceExact` 严格命中数校验及既有 `dsh-termux-*` marker 不变）。
3. 运行验证：

```sh
node patches/apply.mjs check-rules
bash tests/run.sh all --require-shellcheck
```
