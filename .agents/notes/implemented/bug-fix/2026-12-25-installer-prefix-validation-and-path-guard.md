# Agent Note: 修复 install.sh 污染 Termux PREFIX、路径校验缺失、确认前执行与 PATH 保护块陈旧

Status: implemented

## Problem

1. `packaging/install.sh` 直接使用变量名 `PREFIX` 存放安装目标目录，覆盖了 Termux 系统导出的 `PREFIX=/data/data/com.termux/files/usr`，使脚本内所有子进程（含自检阶段的 `dsh --version` 与系统工具）拿到错误的 `$PREFIX`。
2. `packaging/install.sh` 未对 `--prefix` / `--bin` 做路径校验与尾斜杠规范化：相对路径会写入失效包装器与软链；带尾斜杠（如 `/x/foo/`）会导致 `BACKUP_PREFIX=/x/foo/.old.$$` 落入原目录内而使 `mv` 失败；含空白或 `$` / `` ` `` / `"` / `\` 的路径会破坏生成的 shell 包装器。
3. `packaging/install.sh` 在 `ask_yes_no` 确认前就从压缩包解出并 `source` 了 `lib/common.sh`，即使拒绝安装也已执行了包内代码。
4. `lib/common.sh` 的 `dsh_ensure_path_in_rc` 仅检查是否存在 `# dsh-termux` 标记，使用新的 `--bin` 路径重装时仍输出 `already configured`，RC 文件继续指向旧目录；此外 `write_dsh_wrapper` 硬编码了 `/data/data/com.termux/files/usr/glibc/bin`，未复用 `glibc_prefix()`。

## Decision

1. 在 `packaging/install.sh` 将安装目录变量统一重命名为 `INSTALL_PREFIX`（保留 `--prefix` CLI 选项与 `DSH_RUNTIME_DIR` 默认值），避免覆盖 Termux `$PREFIX`。
2. 强化路径校验与尾斜杠规范化：
   - `lib/common.sh` 的 `validate_abs_path` 拒绝相对路径、任意空白字符及 `$` / `` ` `` / `"` / `\`。
   - `packaging/install.sh` 在参数解析后立即剥离 `INSTALL_PREFIX` / `BIN_DIR` 尾斜杠，并拒绝相对路径、根目录 `/`、空白及 shell 元字符（返回退出码 `2`）。
   - `scripts/wire-launcher.sh` 与 `scripts/setup.sh` 同步剥离 `RUNTIME_DIR` / `APP_DIR` / `BIN_DIR` 尾斜杠。
3. 在 `packaging/install.sh` 新增独立函数 `install_confirm`（不命名为 `ask_yes_no` 以保持 `tests/static.sh` 去重契约），并将确认提示前移到 `tar -xzf ... lib/common.sh` 与 `source` 之前。
4. 在 `lib/common.sh` 新增 `dsh_rc_has_path_guard` 与 `_dsh_replace_path_guard`：
   - 当 RC 文件已含 `# dsh-termux` 且路径表达式匹配当前 `bin_dir` 时返回 `exists`。
   - 当存在标准 `# dsh-termux` 保护块但指向旧路径时，原地原子替换为新路径（保留前后文与文件权限）并返回 `updated`。
   - 当用户手动改写过 `# dsh-termux` 区块无法识别时，不修改文件并返回 `conflict`（状态码 `1`），提示手动更新。
   - `packaging/install.sh` 与 `scripts/wire-launcher.sh` 均改为基于 `dsh_rc_has_path_guard` 决定是否提示添加或更新。
5. 将 `write_dsh_wrapper` 中的 `PATH` 追加行改为 `$(glibc_prefix)/bin`（默认仍为 `/data/data/com.termux/files/usr/glibc/bin`）。
6. 在 `tests/unit.sh` 新增对应回归测试：导出 `PREFIX` 不被污染、非法路径拒绝、尾斜杠规范化、交互拒绝时不执行包内 `lib/common.sh`、bash/fish 更换 `bin_dir` 原地更新 `# dsh-termux`、`validate_abs_path` 元字符拦截。

## Alternatives considered

- **在 `install.sh` 确认前仅校验 `lib/common.sh` 的哈希而不调整提示顺序**：确认本身不需要依赖 `lib/common.sh`，把 `install_confirm` 提前到解压前最简单且同样适用于离线 `-p` 包和无 `SHA256SUMS` 的历史版本。
- **把路径直接拼入 `# dsh-termux <path>` 注释做比对**：无法兼容已安装用户既有的纯 `# dsh-termux` 标记块；直接解析并校验标准保护块内的路径表达式可无缝兼容存量 RC 文件。

## Consequences

- `install.sh` 不再污染 Termux 的系统 `$PREFIX` 环境变量。
- 非法路径在触盘和解压前即被拦截；带尾斜杠路径可安全完成原子切换。
- 用户拒绝安装时不会执行压缩包中的任何 shell 代码。
- 更换 `--bin` / `DSH_BIN_DIR` 重装时可自动原地更新现有 `# dsh-termux` 保护块，同时保留用户自定义内容。
