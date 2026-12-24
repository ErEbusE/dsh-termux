# Agent Note: Termux「文件管理器」按 TUI 文件管理器存在性门控并支持定位选中文件

Status: implemented

## Problem

在将 `$HOME` 目录打开改为通过 `RunCommandService` 跳回 Termux 会话后，用户在「在应用中打开」菜单里会同时看到「终端」和「文件管理器」两个按钮，但在未安装任何终端文件管理器时两者行为完全一致（都是打开目标目录的普通 shell），容易误导用户。同时，若用户确实安装了 `yazi`、`lf`、`ranger` 等终端 TUI 文件管理器，现有逻辑也未能调用它们直接打开目录或高亮定位目标文件。

## Decision

1. **统一 TUI 文件管理器探测与偏好覆写（`patches/rules.mjs`）**：
   - 在 `native-command-termux-desktop` 与 `open-in-app-termux-filemanager` 中按相同优先级探测：`yazi` → `lf` → `ranger` → `vifm` → `nnn` → `mc` → `spf` → `broot` → `xplr`。
   - 支持通过环境变量 `DSH_TERMUX_FILEMANAGER` 显式指定命令名或绝对路径；设为 `none`/`false`/`0` 可显式禁用 TUI 探测并走回退路径。
2. **「文件管理器」入口严格门控（`open-in-app-termux-filemanager`）**：
   - 在 `resolveWithRegistry` 中针对 Termux 环境：`terminal`（「终端」）有 `am` 即注册；`filemanager`（「文件管理器」）仅在有 `am` 且探测到已安装 TUI 文件管理器时才注册。
   - 点击「文件管理器」直接通过 `RunCommandService` 拉起 TUI 进程（不包裹交互式 shell，按 `q` 退出即结束临时会话），与「终端」语义彻底区分。未安装时菜单仅显示「终端」。
3. **「显示文件位置」不受隐藏影响并支持文件高亮（`native-command-termux-desktop`）**：
   - `revealNativePath` 改为传递完整文件路径给 `revealTermuxPath()`。
   - 若探测到 TUI 文件管理器，直接拉起 TUI 打开所在目录；对 `yazi`/`lf`/`ranger`/`vifm`/`nnn` 传入对应选中参数（`--esa com.termux.RUN_COMMAND_ARGUMENTS` 自动将 `,` 转义为 `\,` 以满足 Android `am --esa` 语法）。
   - 若未安装 TUI 文件管理器，保留轻量回退链：`/storage/emulated/0` 与 `/sdcard` 优先显式拉起系统 `DocumentsUI`（`com.google.android.documentsui` → `com.android.documentsui`），`$HOME`、其他目录或 `DocumentsUI` 失败时回退至 Termux 目标目录新会话（再失败回退 `TermuxActivity`）。
4. **同步更新测试与文档**：
   - `tests/probes.sh` Probe 6 显式设置 `PATH: ""` 隔离宿主机环境以保证无 TUI 测试确定性，并新增临时 `mock-tui-bin` 覆盖 `yazi` 选中、逗号转义、`DSH_TERMUX_FILEMANAGER=ranger`/`none` 以及目录直开。
   - 更新 `PATCHES.md`、`README.md` 与 `README.en.md` 说明安装 `yazi` 等工具后重启 `dsh web` 即可启用该能力。

```mermaid
flowchart TD
  A["Termux 在应用中打开菜单"] --> B["terminal: 有 am 即显示 -> bash"]
  A --> C{"filemanager: 探测到 TUI?"}
  C -- 是 --> D["显示文件管理器 -> 直启 TUI (按 q 退出)"]
  C -- 否 --> E["隐藏文件管理器"]
  F["显示文件位置 (revealNativePath)"] --> G{"探测到 TUI?"}
  G -- 是 --> H["直启 TUI 并高亮选中目标文件"]
  G -- 否 --> I{"是否位于 /sdcard 或 /storage/emulated/0?"}
  I -- 是 --> J["显式 DocumentsUI (google -> android)"]
  J -- 失败 --> K["回退 Termux 新会话"]
  I -- 否 --> K
```

## Alternatives considered

- **在未装 TUI 时也保留「文件管理器」入口并回退 bash**：与「终端」完全重叠，会误导用户，因此决定门控隐藏。
- **在交互式 shell 中拉起 TUI（退出后停留在 bash）**：用户在确认交互中选择直接拉起 TUI 进程、按 `q` 干净退出会话，需要 shell 时使用独立的「终端」按钮。
- **移除 `/sdcard` 下的显式 `DocumentsUI` 回退**：保留该分支仅需十余行无外部依赖的纯函数和包名重试，且已通过真机验证在共享存储下可正常直达子目录、维护成本极低，因此予以保留。

## Consequences

- **收益**：彻底消除「文件管理器」与「终端」语义重复的误导问题；装有 `yazi` 等 TUI 的用户获得接近桌面的目录打开与精准文件高亮定位体验；无 TUI 用户菜单简洁清晰，且「显示文件位置」仍保持可用。
- **已知约束**：新安装 TUI 文件管理器或调整 `DSH_TERMUX_FILEMANAGER` 后需重启 `dsh web`，因为 `dsh-host-open-in-app` 在插件生命周期内缓存 `resolveOpenInAppApps` 结果。
- **测试保障**：`PATH: ""` 与临时 stub 保证了测试在不同用户设备上具有确定性；`tests/patch-matrix.sh` 覆盖全部 3 个上游 npm 构建版本。
