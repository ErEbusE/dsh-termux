# Agent Note: 移除 RC 文件原地重写、修复 termux-am --esa 反斜杠转义并补跨文件补丁不变量

Status: implemented

## Problem

第二轮评审结合本机 Termux `am.apk` 核实后，确认前一批修复存在 4 处值得收口的问题：

1. `77acfbf` 引入的 `_dsh_replace_path_guard` 用 `mktemp` + `mv -f` 替换 RC 文件，当 `~/.bashrc` / `~/.zshrc` 是 dotfiles 符号链接时会打断链接且不更新目标源文件，且 ~55 行双语法 `awk` 状态机对小体量项目维护成本过高。
2. `6c7a3ed` 修改 `formatTermuxEsaArgs` 同时转义 `\` 和 `,`，但实测本机 `termux-am`（`am.apk` `classes.dex`）仅用 `(?<!\\),` 切分并将 `\\,` 还原为 `,`，不对 `\\` 做反转义；转义 `\` 会把含反斜杠的路径变成双反斜杠传给 TUI。
3. `native-command-termux-desktop` 与 `open-in-app-termux-filemanager` 都是 `required: false` 且拥有独立 `when` 条件，一旦前者跳过而后者命中，`node --check` 无法捕获跨文件命名导入缺失，错误会漏到运行时。
4. `scripts/update.sh` 的 `validate_patch_set()` 在找不到可执行 Node 时静默放行，未做到 fail-closed。

## Decision

1. **简化 PATH 保护块逻辑（方案 B 瘦身）**：
   - 删除 `lib/common.sh` 中的 `_dsh_replace_path_guard`；保留 `dsh_rc_has_path_guard`。
   - `dsh_ensure_path_in_rc` 改为：路径匹配返回 `0`（`exists`）；存在 `# dsh-termux` 但指向不同路径时不修改文件、返回 `1`（`mismatch`）；不存在标记时仍通过 `>>` 追加（天然跟随符号链接）。
   - `packaging/install.sh` 与 `scripts/wire-launcher.sh` 在检测到旧 `# dsh-termux` 指向不同路径时直接输出警告与新片段供用户手动替换。
2. **回退 `formatTermuxEsaArgs` 的反斜杠转义**：恢复为 `.replaceAll(",", "\\,")` 并注释说明 `termux-am` 实测语义；同步更新 `tests/probes.sh` 并增加 Java 还原往返断言。
3. **补充跨文件导出不变量与尾逗号兼容**：
   - `patches/apply.mjs` 的 `checkInvariants` 向 `inv.check(src, { readTarget })` 传入跨文件读取辅助函数。
   - `patches/rules.mjs` 在 `GLOBAL_INVARIANTS` 增加 `termux-desktop-shared-export`：当 `dsh-host-open-in-app/lib/index.js` 含 `__dshTermuxDesktop` 时，`dsh-native-command/lib/index.js` 必须存在且含 `export const __dshTermuxDesktop`。
   - `open-in-app-termux-filemanager` 的 `import` 注入正则先剥离可选尾逗号再拼接 `, __dshTermuxDesktop`。
4. **`validate_patch_set` 找不到 Node 时 fail-closed**：移除可选判断外包，找不到可执行 Node 时输出报错并返回 `1`。
5. **不做低收益扩张**：保持现有行为单测而不新增第二套字节级 embed 同步块，不在 README 增加 `DSH_REQUIRE_CHECKSUM` 噪音，也不改动 CI Action 标签或 `pre-release.yml` 顺序。

## Alternatives considered

- **在 `_dsh_replace_path_guard` 中先 `realpath` 解析软链再 `mv`**：虽能修复软链回归，但仍保留 ~55 行解析用户 RC 文件的 `awk` 状态机，收益远小于维护成本；直接提示用户手动替换极低频的 `--bin` 变更更安全简单。
- **彻底撤销 `__dshTermuxDesktop` 跨包导出并重新复制辅助函数**：会重新引入两份 15 款 TUI 列表与启动脚本；跨文件不变量仅增加 ~15 行代码即可锁死漂移风险，性价比更高。

## Consequences

- `lib/common.sh` 净减约 58 行，符号链接 dotfiles 场景彻底零破坏风险。
- 含 `\` 或 `,` 的路径通过 `termux-am --esa` 传递时与实际 APK 解析规则一致。
- 补丁引擎在 `__dshTermuxDesktop` 导出失配时立即 fail-closed 并回滚；`validate_patch_set` 在缺少 Node 时不再静默跳过校验。
