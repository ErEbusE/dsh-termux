# Agent Note: TUI 文件管理器退出自动返回浏览器与常见工具扩充

Status: implemented

## Problem

1. 用户实测在 `dsh web` 中点击「文件管理器」或「显示文件位置」拉起 `yazi` 后，按 `q` 退出只会关闭临时 Termux 会话并停留在 Termux 主界面，需要手动再切回浏览器，打断浏览与编辑流程。
2. 原有 TUI 探测列表仅包含 9 款工具（5 款支持高亮定位文件 + 4 款目录级），缺少 `joshuto`、`xplr --force-focus` 文件定位参数以及 Termux 官方源自带的 `clifm`、`walk`、`fff`、`fm`、`cfm` 等常见轻量 TUI 文件管理器。

## Decision

1. **退出后自动返回浏览器原标签页（`patches/rules.mjs`）**：
   - 经真机实测确认：仅传 `am start -a android.intent.action.MAIN -c android.intent.category.APP_BROWSER` 会导致 Edge 新建重复页面；加上 `--activity-reorder-to-front --activity-single-top` 后可直接切回 Edge 原有 `dsh web` 标签页且不新建标签页。
   - 仅对 TUI 文件管理器调用路径（`native-command-termux-desktop` 的 `openTermuxDirectory`/`revealTermuxPath` TUI 分支，以及 `open-in-app-termux-filemanager` 的 `--dsh-termux-filemanager` 分支）经 `$PREFIX/bin/sh -c` 包裹执行（脚本不含任何逗号，默认浏览器占位符使用 `"-"` 以兼容 Android `am --esa`）。
   - 退出码为 `0` 时触发返回浏览器并原样 `exit "$_rc"` 结束临时会话；非 `0` 异常退出时不跳转，保留 Termux 界面便于排查报错。
   - 支持环境变量 `DSH_TERMUX_RETURN_BROWSER`：指定包名时改走 `CATEGORY_LAUNCHER -p <pkg> --activity-reorder-to-front --activity-single-top`；设为 `none`/`false`/`0` 关闭自动返回并直启 TUI。
   - 普通「终端」（`--dsh-termux-terminal`）与无 TUI 时的 shell 回退保持不包裹、退出不强制跳回浏览器。
2. **扩充 TUI 文件管理器适配列表至 15 款**：
   - 7 款支持高亮选中目标文件：`yazi`、`lf`、`ranger`（`--selectfile=`）、`vifm`（`--select`）、`nnn`、`joshuto`、`xplr`（`--force-focus`）。
   - 8 款目录级打开：`mc`、`spf`、`broot`、`clifm`、`walk`、`fff`、`fm`、`cfm`。
   - 刻意排除 `fx` 等易与非文件管理器 CLI 工具重名的包。
3. **测试与文档同步**：
   - `tests/probes.sh` Probe 6 扩充 `xplr`、`joshuto`、`DSH_TERMUX_RETURN_BROWSER` 包名/禁用分支，并对提取出的包装脚本执行 `sh -n -c` 语法检查与无逗号断言。
   - 同步更新 `PATCHES.md`、`README.md`、`README.en.md`。

## Alternatives considered

- **直接用 `APP_BROWSER` 而不加 `--activity-reorder-to-front --activity-single-top`**：已真机实测会导致 Edge 新建重复的 `dsh web` 页面，体验不佳，故加上这两个 flag。
- **使用 `ACTION_VIEW` 打开 `dsh web` URL 返回浏览器**：会导致新建标签页或触发页面重载，且 `dsh-native-command` / `dsh-host-open-in-app` 在服务端调用处并不总是持有当前前端标签页 URL。
- **退出普通「终端」时也自动返回浏览器**：用户在终端主动输入 `exit` 通常希望回到 Termux 其它会话而非强制切走，经与用户确认仅对 TUI 文件管理器启用。

## Consequences

- **收益**：形成「浏览器点击 → `yazi` 等精准定位 → 按 `q` 自动无损切回浏览器原标签页并回收临时会话」的完整闭环；开箱即用覆盖 Termux 官方源与开源社区 15 款常见 TUI 文件管理器。
- **边界与兼容性**：若用户使用非默认浏览器打开 `dsh web`，可通过 `DSH_TERMUX_RETURN_BROWSER` 指定包名；脚本依赖 `$PREFIX/bin/sh` 和 `am`（Termux 环境均内置），且不改变无 TUI 用户或普通终端的行为。
