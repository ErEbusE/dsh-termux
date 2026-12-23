# Agent Note: 接入 Android/Termux 桌面文件打开与目录定位（及 web 通知排查结论）

Status: implemented

## Problem

在 `dsh web` 中，Agent 编辑或交付文件时界面会显示「此主机没有可用的桌面，无法使用外部程序打开文件或文件夹；文件仍可在侧边栏预览」，同时侧边栏文档预览顶部与右键菜单也隐藏了外部打开按钮。

排查上游代码后发现三层原因：
1. `dsh-native-command` 的 `canOpenNativePath()` 在 Linux 下只认 `WSL`、`DISPLAY`、`WAYLAND_DISPLAY`，Termux 环境下全部为空，导致 `desktopFiles.hostDesktop().available` 为 `false`。
2. 即使放开 `canOpenNativePath()`，前端 `OpenTargetButton` 仍会调用 `desktopFiles.applications()`，而在 Android/Termux 上没有 `.desktop` 与 `gio mime` 关联，列表为空或报错会导致主按钮退化为 `reveal` 并提示「无法获取应用列表」。
3. Termux 自带的 `xdg-open`（软链到 `termux-open`）仅适合打开文件，不支持直接打开目录；但本机已验证 `TermuxDocumentsProvider`（`com.termux.documents`）与系统文件管理器（`com.google.android.documentsui`）原生支持 `ACTION_VIEW` + `vnd.android.document/directory`。

同时核查了 `dsh web` 是否存在原生系统通知功能：全库搜索显示仅 Electron 桌面端 `apps/desktop/src/update-attention.ts` 调用了 `new Notification(...)` 用于强制更新提醒，Web 端并无原生系统通知能力。

## Decision

1. **新增声明式补丁 `native-command-termux-desktop`（`patches/rules.mjs`）**：
   - 仅在 `TERMUX_VERSION` 非空或 `PREFIX` 含 `com.termux` 时生效，保持普通无头 Linux 行为不变。
   - `canOpenNativePath()` 在 Termux 下返回 `true`。
   - `queryFileApplications()` 在 Termux 下直接返回 3 项零依赖原生动作（无需 Termux:API 或 root）：
     - `termux:open`（`Android`，默认）→ `termux-open --view <path>`
     - `termux:chooser`（`Android · Choose app`）→ `termux-open --view --chooser <path>`
     - `termux:share`（`Android · Share`）→ `termux-open --send <path>`
   - `openNativePathWithIntent()`、`openNativeFileApplication()` 对文件走 `termux-open`，对目录转交 `openTermuxDirectory()`；同时对 `openNativeTextFile()`（`intent === "text-editor"`，如设置页打开 `cordis.patch.yml`）及 Android `MimeTypeMap` 未映射或误判的常见配置/代码扩展名与文件名（如 `.yml`/`.yaml`/`.toml`/`.json`/`.ts`/`.sh`/`Makefile` 等，不干预 `.md`/`.html`/`.svg`/`.pdf` 与媒体文件）自动传入 `--content-type text/plain`。
   - `revealNativePath()` 与 `openTermuxDirectory()` 先 `realpath`，对 Termux `$HOME` 下路径构建 `content://com.termux.documents/document/<encoded>`，对 `/storage/emulated/0`、`/sdcard` 下路径构建 `content://com.android.externalstorage.documents/document/primary%3A<rel>`，通过 `am start --user <id> -a android.intent.action.VIEW -d <uri> -t vnd.android.document/directory` 拉起系统文件管理器；其他路径或 `am` 失败时回退 `termux-open`。
2. **新增声明式补丁 `open-in-app-termux-filemanager`（`patches/rules.mjs`）**：
   - 在 `dsh-host-open-in-app/lib/index.js` 的 `runLaunch()` 中，当处于 Termux 环境且命令为 `xdg-open` 时转交 `runShellOpen()` → `openNativePath()`，确保工作区“文件管理器打开”同样走 `DocumentsProvider`。
3. **不接入 `dsh web` 系统通知**：上游 Web 端无原生系统通知，按最小侵入原则不强行注入第三方通知逻辑。
4. **测试与文档**：
   - 在 `tests/probes.sh` 新增 Probe 6，用 mock `run`/`env` 验证无头 Linux 隔离、`canOpenNativePath`、3 项关联动作、`termux-open` 参数、未知应用拒绝、Termux/ExternalStorage `DocumentsProvider` URI 编码（含中文与空格路径）以及真实目录识别。
   - 更新 `PATCHES.md`（规则总数 `13` → `15`）及中英文 README FAQ（补充 Android 10+ 后台拉起需开启 `SYSTEM_ALERT_WINDOW` 悬浮窗权限说明）。

## Alternatives considered

- **仅修补 `canOpenNativePath()` 返回 `true`**：未采用。前端仍会调用不存在的 Linux `gio mime` 导致报错退化，且 `termux-open` 无法打开目录。
- **依赖 `Termux:API` 实现文件打开或通知**：未采用。文件打开与 `DocumentsProvider` 目录定位只需 `termux-tools` 内置的 `termux-open` 与 `am`，零额外 App 依赖；且 `dsh web` 本身无原生系统通知功能。
- **通过 `patches` 直接强改 `ui-deliverables` / `ui-open-in-app` 前端文案与逻辑**：未采用。把适配收敛在 Host 侧 `dsh-native-command` 与 `dsh-host-open-in-app` 两个包内，可复用上游全部交付卡片、预览顶栏、右键菜单与错误处理路径。

## Consequences

- **收益**：`dsh web` 交付卡片、侧边栏预览与工作区菜单在 Termux 上原生支持外部应用打开、应用选择器、系统分享和文件管理器目录定位，且不影响普通无头 Linux 主机。
- **已知前提与限制**：
  - 用户从手机浏览器点击外部打开时，Termux 位于后台；Android 10+ 需为 Termux 授予「显示在其他应用上层（悬浮窗）」（`SYSTEM_ALERT_WINDOW`）权限，否则系统会静默拦截拉起外部 App。
  - 外部应用读取 `TermuxContentProvider` 分享出的文件还需在 `~/.termux/termux.properties` 中开启 `allow-external-apps = true` 并执行 `termux-reload-settings`（尊重 Termux 安全默认，安装/更新脚本不自动修改该文件，仅在文档与测试清单中明确说明）。
  - `openTermuxDirectory()` 仅针对 `$HOME` 和 `/storage/emulated/0`（`/sdcard`）构造 `DocumentsProvider` URI，其余路径自动回退 `termux-open`。
  - 当前按用户确认先部署到 `dsh-staging` 供真机实测，尚未提升 `VERSION` 或发布 `v3.1.0`。
