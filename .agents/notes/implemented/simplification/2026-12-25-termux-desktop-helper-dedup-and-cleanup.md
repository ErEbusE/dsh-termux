# Agent Note: 去重 Termux 桌面补丁辅助逻辑、补充 open-in-app 运行时探针并清理 v2 残留

Status: implemented

## Problem

1. `patches/rules.mjs` 中 `native-command-termux-desktop` 与 `open-in-app-termux-filemanager` 两条规则重复实现了 15 款 TUI 文件管理器清单、`TERMUX_*_RETURN_SH`、uid/sh/shell/dirLabel/executable 检测与 `RunCommandService`/`TermuxActivity` 调用逻辑，维护容易漂移。
2. `formatTermuxEsaArgs` 仅转义 `,` 为 `\,`，未先转义路径中的反斜杠 `\`。
3. `tests/probes.sh` 对 `dsh-host-open-in-app` 只做正则 marker 与 `node --check`，未执行真实路由运行时探针。
4. `scripts/setup.sh` 统计 `patches/*.patch`（仅剩兼容占位 `compat-v2.patch`），输出误导性的 `1 patches`；`scripts/apply-patches.sh` 与 `packaging/build-patchset.sh` 的注释仍残留 v2 的 `git apply` / `patches/*.patch` 描述。

## Decision

1. 在 `patches/rules.mjs` 的 `native-command-termux-desktop` 规则中：
   - 修复 `formatTermuxEsaArgs` 先转义 `\` 再转义 `,`（`replaceAll("\\", "\\\\").replaceAll(",", "\\,")`）。
   - 为 `resolveTermuxTuiFileManager(env, resolveExecutable = null)` 增加可选的 `resolveExecutable` 回调参数，兼容 `dsh-host-open-in-app` 的 `internals.resolveExecutable`。
   - 导出 `export const __dshTermuxDesktop = { isTermuxDesktop, termuxShellPath, termuxDirectoryLabel, resolveTermuxTuiFileManager, runTermuxCommand };`。
2. 在 `open-in-app-termux-filemanager` 规则中：
   - 通过对 `@deepseek-ai/dsh-native-command` 的现有 `import` 语句做精确替换引入 `__dshTermuxDesktop`（前提在 `when` 中显式断言）。
   - 删除所有重复的 Termux 常量与辅助函数，全部委托给 `__dshTermuxDesktop`，保持原有 `dsh-termux-open-in-app-filemanager`、`--dsh-termux-filemanager`、`--dsh-termux-terminal` marker 不变。
3. 在 `tests/probes.sh`：
   - 补充 `a\,b.md` 的反斜杠 + 逗号转义断言。
   - 新增 `dsh-host-open-in-app` 运行时探针（mock `ctx` + 临时 `PATH` 中的 mock `am`）：覆盖仅 `am`（仅返回 `terminal` 并直启 Shell）、`am` + `yazi`（返回 `filemanager` 与 `terminal`，`POST open filemanager` 包裹 `APP_BROWSER` 返回脚本）、以及 `DSH_TERMUX_FILEMANAGER=none`（隐藏 `filemanager` 保留 `terminal`）。
4. 更新 `scripts/setup.sh` 从 `patches/apply.mjs check-rules` 解析真实规则数（回退显示 `Node.js patch engine`），并清理 `scripts/apply-patches.sh` 与 `packaging/build-patchset.sh` 中过时的 v2 注释。

## Alternatives considered

- **在 `app/node_modules` 中额外写入独立共享 helper 文件供两条规则 import**：会引入新的包外相对路径依赖并增加 `manifest.json`、打包与回退复杂度；而 `dsh-host-open-in-app` 本就依赖并导入 `@deepseek-ai/dsh-native-command`，直接复用其内部导出最简洁零额外文件。
- **保留两处重复代码仅抽取测试**：不能消除未来修改 TUI 清单或 `RunCommandService` 参数时两处规则漂移的风险。

## Consequences

- Termux 桌面与 TUI 文件管理器辅助逻辑收敛为单一事实源，`patches/rules.mjs` 显著瘦身。
- `dsh-native-command` 转义反斜杠与逗号的行为更可靠，且 `dsh-host-open-in-app` 已拥有与前者同级别的真实运行时探针。
- `scripts/setup.sh` 输出与实际补丁规则数量一致，v2 残留误导注释清除。
