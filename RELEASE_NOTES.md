<!--
发版说明（Release Notes）：
- 推送 `release` 分支或手动触发 `release.yml` 时，CI 会自动剥离本注释块并将正文置于 GitHub Release 顶部。
- `workflow_dispatch` 传入 `notes` 时会优先覆盖本文件。
- 每次发版前由维护者或 Agent 更新本文件即可（仅记录自上一正式版以来的增量变更）。
-->

### 新特性与修复（v3.1.3）

- **修复「显示文件位置」与「文件管理器」报错，并重构 Termux 目录跳转体验**：
  - 移除对 `content://com.termux.documents/document/...` 的隐式 `ACTION_VIEW` 调用，解决被第三方文件管理器（如 `in.mfile`）抢占时触发的 `Permission Denial`，以及上游 `TermuxDocumentsProvider` 缺失 `findDocumentPath()` 无法直达 `$HOME` 子目录的问题。
  - 在「在应用中打开」补充 Termux 原生**「终端」**入口（通过 `RunCommandService` 切回前台并在目标目录打开新会话）。
  - **按已安装的 TUI 文件管理器门控「文件管理器」入口**（避免与「终端」重复误导用户），共适配 **15 款** Termux 常见 TUI 文件管理器（支持 `DSH_TERMUX_FILEMANAGER` 指定名称/绝对路径或设为 `none`/`false`/`0` 禁用）：
    - 支持「显示文件位置」精准高亮选中目标文件（7 款）：`yazi`、`lf`、`ranger`、`vifm`、`nnn`、`joshuto`、`xplr`（`--force-focus`）。
    - 支持目录打开（8 款）：`mc`、`spf`（superfile）、`broot`、`clifm`、`walk`、`fff`、`fm`、`cfm`。
  - **TUI 正常退出（按 `q`）自动切回浏览器原标签页**：通过 `ACTION_MAIN` + `CATEGORY_APP_BROWSER` + `--activity-reorder-to-front --activity-single-top` 回到原标签页（不新建标签页）并回收临时会话；异常退出（非 `0`）留在 Termux 方便排障；支持 `DSH_TERMUX_RETURN_BROWSER` 指定非默认浏览器包名或设为 `none`/`false`/`0` 关闭（普通「终端」退出不受影响）。
  - **未安装 TUI 时「显示文件位置」仍保持可用**：共享存储（`/storage/emulated/0`、`/sdcard`）显式调用系统 `DocumentsUI`（`com.google.android.documentsui` → `com.android.documentsui`），`$HOME`、其他目录或失败时回退到 Termux 目标目录新会话。

### 升级提示

- 已有 `v3.x` 用户直接运行 `dsh update patches` 并重启 `dsh web` 即可生效。
- 如需显示「文件管理器」入口并启用文件高亮定位，可按需执行 `pkg install yazi`（或上述任意支持的 TUI 文件管理器）后重启 `dsh web`。
- 权限前提不变：需授予 Termux 悬浮窗权限（`SYSTEM_ALERT_WINDOW`），并在 `~/.termux/termux.properties` 中开启 `allow-external-apps = true` 后执行 `termux-reload-settings`。
