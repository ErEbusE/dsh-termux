# Agent Note: 修复 Termux 目录打开报错并补充跳回 Termux 终端入口

Status: implemented

## Problem

在 `dsh web` 中点击「显示文件位置」和「在应用中打开 → 文件管理器」时出现两类故障（已在真机实测确认）：

1. **第三方文件管理器报 `Permission Denial`**：原先 `native-command-termux-desktop` 对 `$HOME` 下目录发送隐式 `am start -a android.intent.action.VIEW -d content://com.termux.documents/document/... -t vnd.android.document/directory`。该 Intent 被第三方文件管理器（`in.mfile`）接管，但 `TermuxDocumentsProvider` 受系统级权限 `android.permission.MANAGE_DOCUMENTS` 保护，第三方应用无权直接打开，弹出 `Permission Denial: opening provider com.termux.filepicker.TermuxDocumentsProvider ... requires that you obtain access using ACTION_OPEN_DOCUMENT or related APIs`。
2. **系统自带 `DocumentsUI` 无法直达 Termux `$HOME` 子目录**：改为显式指定 `-p com.google.android.documentsui` 后虽不再报权限错误，但系统「文件」仍停留在「最近」/「手机存储」而未进入目标目录 `~/vibe-coding/dsh-termux`。原因是上游 `TermuxDocumentsProvider` 未实现 `DocumentsProvider.findDocumentPath()`，`DocumentsUI` 无法构建面包屑路径栈。
3. **缺少直接切回 Termux 终端的入口**：用户在移动端查看项目或定位文件后，最常用的动作是回到 Termux 对应工作目录继续操作，但 `dsh-host-open-in-app` 在 Linux 上未注册 Termux 的 `terminal`（「终端」）入口。

## Decision

1. **拆分目录打开策略（`patches/rules.mjs` / `native-command-termux-desktop`）**：
   - 共享存储路径（`/storage/emulated/0`、`/sdcard` 及子目录）对应的 `ExternalStorageProvider` 实现了 `findDocumentPath()`，继续使用 `content://com.android.externalstorage.documents/document/primary%3A...`（`-t vnd.android.document/directory`），但改为显式限定包名，依次尝试 `com.google.android.documentsui` 与 `com.android.documentsui`，避免被第三方文件管理器抢占；若均失败则回退到 Termux 会话。
   - Termux `$HOME` 及其他路径移除 `content://com.termux.documents/document/...` 尝试，改为通过 `am startservice --user <uid> -n com.termux/com.termux.app.RunCommandService -a com.termux.RUN_COMMAND` 拉起前景 Termux 新会话（`RUN_COMMAND_PATH` 取绝对 `$SHELL` 或 `$PREFIX/bin/bash`，`RUN_COMMAND_WORKDIR` 为 `realpath` 后的目标目录，`RUN_COMMAND_LABEL` 为目录名，`RUN_COMMAND_BACKGROUND=false`，`RUN_COMMAND_SESSION_ACTION=0`），若失败则回退 `am start -n com.termux/com.termux.app.TermuxActivity`。
2. **在「在应用中打开」补充「终端」入口（`patches/rules.mjs` / `open-in-app-termux-filemanager`）**：
   - 在 `resolveWithRegistry` 中针对 Termux Linux 环境且 `app.id === "terminal"` 时探测 `am`，返回一个内部标记启动项（`args: ["--dsh-termux-terminal"]`）。
   - 在 `runLaunch` 的 `argv` 分支拦截该标记并调用 `runTermuxTerminalOpen()`（复用 `watchMs` 结算语义，调用上述 `RunCommandService` 并回退 `TermuxActivity`）；同时保留将 `xdg-open` / `*/xdg-open` 路由到 `runShellOpen()` → `openNativePath()`。
   - 同步更新 `tests/probes.sh` Probe 6（含 `DocumentsUI` 回退链与 `RunCommandService` 参数断言）、`PATCHES.md` 与中英文 `README` 权限说明。

```mermaid
flowchart TD
  A["点击 显示文件位置 / 文件管理器"] --> B{"是否位于 /storage/emulated/0 或 /sdcard?"}
  B -- 是 --> C["am start -p com.google.android.documentsui"]
  C -- 失败 --> D["am start -p com.android.documentsui"]
  D -- 失败 --> E["am startservice RunCommandService"]
  B -- 否 --> E
  F["点击 在应用中打开 -> 终端"] --> E
  E -- 成功 --> G["切回 Termux 前台新会话 (pwd = 目标目录)"]
  E -- 失败 --> H["am start TermuxActivity"]
```

## Alternatives considered

- **仅显式指定 `com.google.android.documentsui`**：已实测验证虽绕开 `in.mfile` 的权限拒绝，但因 `TermuxDocumentsProvider` 缺失 `findDocumentPath()`，打开后停在「最近」/「手机存储」，无法满足「显示文件位置」的定位需求，故未单独采用。
- **全部目录（包括 `/sdcard`）一律跳回 Termux**：共享存储下 `ExternalStorageProvider` 确实能通过显式 `DocumentsUI` 精准打开子目录，用户明确选择了保留共享存储走系统 `DocumentsUI`、`$HOME` 及失败兜底走 Termux、并新增「终端」入口的折中方案。
- **调用 `TermuxOpenReceiver` 打开目录**：`termux-open` 面向单文件分享，不支持直达目录浏览，无法解决问题。

## Consequences

- **收益**：彻底消除 `in.mfile` 抢占引起的 `Permission Denial`，`$HOME` 目录可 100% 精准切回 Termux 新会话（已真机实测验证），共享存储继续享受系统文件管理器直达能力，且「在应用中打开」新增了原生「终端」按钮。
- **约束与权限**：`RunCommandService` 与 `TermuxContentProvider` 同样依赖用户手动开启 `~/.termux/termux.properties` 中的 `allow-external-apps = true` 与系统悬浮窗权限（`SYSTEM_ALERT_WINDOW`）；项目仍保持不自动修改用户配置的原则，并在 README 与 PATCHES.md 中明确补充说明。
- **上游依赖与维护**：`open-in-app-termux-filemanager` 新增了对 `resolveWithRegistry` 函数签名的精确锚点依赖，由 `patches/apply.mjs` 的 `replaceExact` 与 `tests/patch-matrix.sh` 守护，避免未来上游改动静默失效。
