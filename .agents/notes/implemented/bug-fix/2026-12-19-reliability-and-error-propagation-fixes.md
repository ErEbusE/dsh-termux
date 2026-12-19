# Agent Note: 修复更新错误传播、自定义路径、并发排他创建与隔离问题

Status: implemented

## Problem
经独立架构与实现评审（`relayone/gpt-6.3-astra`, `xhigh`）并在本机核实，项目存在以下影响正确性与可靠性的具体缺陷：
1. **错误传播被吞掉（假成功）**：
   - `scripts/update.sh` 的 `_apply_refreshed_patch_set` 与 `_reverse_old_patch_set` 在 `if ! run_with_spinner` 条件上下文中调用，受 Bash `errexit` 失效规则影响，`dsh_apply_patch_set` 失败后仍可被后续 `configure_glibc_app_binaries` 覆盖为成功退出码并写入新 `VERSION`；
   - `lib/common.sh` 的 `configure_glibc_node`（以及 `configure_glibc_app_binaries`、`dsh_install_machinery`）在被 `if ! ...` 调用时，末尾 `mv -f` 失败会被后续 `echo` 覆盖为返回 `0`（UI 重构引入的回归）。
2. **自定义安装路径未传递给 updater**：`write_dsh_wrapper` 未在 `dsh update` 分支导出 `DSH_RUNTIME_DIR`/`DSH_APP_DIR`/`DSH_BIN_DIR`，自定义 `--prefix`/`--bin` 安装后执行 `dsh update` 会误指向默认路径。
3. **`createIfAbsent` 硬链接回退并发竞态**：`dsh-util-file-operations-link-fallback.patch` 与 `dsh-exec-host-daemon-link-fallback.patch` 在 `link(2)` 被 SELinux 拒绝后回退到 `fs.rename()`，而 `rename()` 会覆盖已存在目标，并发 `createIfAbsent` 时双方均可能报告 `create` 成功。
4. **其他隔离与只读语义缺陷**：
   - `scripts/update.sh` 的 `cmd_check` 会调用可能改写 ELF 的 `configure_glibc_node`，并非严格只读；
   - `cmd_node` 调用 `auto_refresh_machinery`，会在未重打补丁的情况下刷新 `VERSION`/`patches/`/`lib/`；
   - `_stage_and_swap_node` 未检查内置 `lib/node_modules/npm/bin/npm-cli.js` 是否存在；
   - `scripts/staging.sh` 生成的 wrapper 使用 `DSH_HOME="${DSH_HOME:-...}"`，可能继承生产环境变量；
   - `.github/workflows/release.yml` 与 `pre-release.yml` 调用 `softprops/action-gh-release@v3` 未显式绑定 `target_commitish` 与 `fail_on_unmatched_files`；
   - `dsh_floor_refusal` 与 `packaging/build-patchset.sh` 头部注释保留了过时的 `-p` / `--self` 用法说明。

## Decision
1. **显式传播错误**：
   - `lib/common.sh`：`configure_glibc_node` 与 `configure_glibc_app_binaries` 的 `mv -f` 改为显式失败检查并清理暂存文件后 `return 1`；`dsh_install_machinery` 每步显式 `|| return 1`。
   - `scripts/update.sh`：`_reverse_old_patch_set` 与 `_apply_refreshed_patch_set` 的 `source`、补丁执行与 ELF 配置均显式 `|| return 1`。
2. **绑定自定义安装路径**：
   - `write_dsh_wrapper` 新增可选第 5 参数 `bin_dir`，在 `update` 分支内显式导出 `DSH_RUNTIME_DIR`、`DSH_APP_DIR` 及（若传入）`DSH_BIN_DIR`；同步更新 `packaging/install.sh`、`scripts/wire-launcher.sh`、`scripts/update.sh` 三处调用点。
3. **修复 `createIfAbsent` 并发排他语义**：
   - `dsh-util-file-operations-link-fallback.patch` 与 `dsh-exec-host-daemon-link-fallback.patch` 改为回退到 `fs.copyFile(tempPath, path, fs.constants?.COPYFILE_EXCL ?? 1)`（底层 `O_CREAT | O_EXCL`），保留并发排他创建与 `EEXIST` 语义（仅使用函数参数与 JS 全局量，兼容远端源码求值）；同步更新 `PATCHES.md` 并在 `tests/probes.sh` 中新增 5 轮并发 `createIfAbsent` 竞态断言。
4. **收紧只读、隔离与校验边界**：
   - `scripts/update.sh`：`cmd_check` 移除 `configure_glibc_node` 调用；`cmd_node` 移除 `auto_refresh_machinery` 调用；`_stage_and_swap_node` 增加 `npm-cli.js` 存在校验。
   - `scripts/staging.sh`：`write_staging_wrapper` 固定 `export DSH_HOME="$staging_home"`，杜绝继承外部 `DSH_HOME`。
   - `.github/workflows/release.yml` 与 `pre-release.yml` 为 `action-gh-release@v3` 显式补充 `target_commitish` 与 `fail_on_unmatched_files: true`。
   - 修正 `dsh_floor_refusal` 与 `packaging/build-patchset.sh` 的过时命令提示。
5. **回归测试**：在 `tests/unit.sh` 新增自定义路径转发、`configure_glibc_node` 的 `mv` 失败传播、`staging.sh` 固定 `DSH_HOME`、`update.sh patches` 假成功拦截、`update.sh check` inode 不变、`update.sh node --from` 缺 npm 拒绝、`update.sh node` 不改写 `VERSION` 的回归测试。

## Alternatives considered
1. **对 `createIfAbsent` 额外加 `exists()` 检查后继续 `rename()`**：仍存在 check-then-act 并发窗口，无法消除竞态，故放弃并采用内核态 `O_CREAT | O_EXCL` 的 `COPYFILE_EXCL`。
2. **让 `cmd_node` 在自动刷新补丁集后顺带重打补丁**：会使单纯升级 Node.js 耦合到补丁集变更和上游 JS 兼容性风险；当前选择让 `cmd_node` 专注 Node 运行时升级，补丁刷新仍由 `dsh update` / `dsh update patches` 负责。
3. **同期拆分 `lib/common.sh` 为多模块并引入打包拼接/更新事务框架**：虽可通过过渡版本解决旧版更新器只认固定文件列表的兼容性问题，但当前项目规模下尚无拆分或重型事务引擎的迫切必要，优先聚焦已复现的正确性缺陷收益更高。

## Consequences
- **收益**：消除了本次评审发现并复现的假成功、回归吞错、自定义路径误操作、`createIfAbsent` 并发覆盖、`check` 非只读、`staging` 环境变量泄漏及发版 Tag 漂移风险，所有修复均配齐自动化回归验证。
- **权衡**：`createIfAbsent` 回退使用 `copyFile(..., COPYFILE_EXCL)` 会在 SELinux 禁止硬链接的设备上多一次文件复制开销，但仅发生在首次排他创建且目标通常很小，换取了并发正确性。
- **说明**：`lib/common.sh` 等模块的进一步拆分保留为后续按需演进选项（届时可通过过渡版本扩展更新器文件列表平滑迁移）。
