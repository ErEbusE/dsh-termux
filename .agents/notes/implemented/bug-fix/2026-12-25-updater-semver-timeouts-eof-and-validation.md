# Agent Note: 加固 updater 版本比较、网络超时、EOF 错误提示、暂存补丁校验与构建下限守卫

Status: implemented

## Problem

1. `scripts/update.sh` 的 `auto_refresh_machinery()` 仅判断 `latest_tag = v${local_ver}` 是否相等；若本地运行的是高于最新 Release 的开发版（如 `9.9.9` vs `v3.1.3`），`dsh update` 会静默用旧版 patch set 覆盖本地 `lib/`、`scripts/update.sh`、`patches/` 与 `VERSION`。
2. `latest_release_tag`、`fetch_dist_tags_json`、`dsh_registry_version`、`stage_patch_set`、`resolve_default_node_version`、`dsh_download_and_verify_node` 以及 `staging.sh -r` 部分请求缺少超时或重试保护，弱网下可能长期挂死。
3. `ask_yes_no`、`ask_input` 与 `pick_target_spec` 的 `read` 在 `set -e` 下遇到 EOF 会静默以非零退出，没有任何提示信息。
4. `validate_patch_set()` 只检查 `patches/apply.mjs` / `patches/rules.mjs` 是否存在，未在落盘覆盖前执行语法和规则校验。
5. `cmd_dsh` 在 `npm install` 后若补丁失败，未给出精确的一键回退命令；`packaging/build-runtime.sh` 在 npm 构建路径缺少 `DSH_NPM_SUPPORT_FLOOR` 守卫。

## Decision

1. **`auto_refresh_machinery()` 改为 SemVer 严格大于才刷新**：使用 `dsh_version_cmp` 比较 `remote_ver="${latest_tag#v}"` 与 `local_ver`，相等返回 `current`，小于返回 `ahead of latest (v<local> > <remote>)` 并跳过；非 SemVer 标签仅在本地为 `unknown` 时刷新。
2. **统一补齐网络超时与重试**：
   - `curl` 请求加上 `--connect-timeout` / `--max-time`（元数据 20s、补丁包 60s、Node/运行时归档 300s）。
   - `npm view`（`dsh_registry_version` 与 `fetch_dist_tags_json`）加上 `--fetch-timeout=15000 --fetch-retries=2`，并在系统存在 `timeout` 时外包 `timeout 30`。
3. **显式处理交互 `read` EOF**：在 `ask_yes_no`、`ask_input` 与 `pick_target_spec` 的两处 `read` 均捕获失败，输出包含 `EOF` 与非交互参数提示的 `ui_err` 并返回/退出 `1`。
4. **增强 `validate_patch_set()`**：在校验文件存在与 compat stub 后，若存在可用 Node，则执行 `apply.mjs` 与 `rules.mjs` 的 `node --check` 以及 `DSH_PATCH_RULES="$dir/patches/rules.mjs" ... apply.mjs check-rules`，任一失败即拒绝覆盖运行时。
5. **补充 `cmd_dsh` 失败回退提示与 `build-runtime.sh` 下限守卫**：
   - `cmd_dsh` 补丁失败时，若 `current_ver` 为合法 SemVer 且不同于 `target_ver`，输出 `dsh update -v <current_ver> -y --force` 回退指引。
   - `packaging/build-runtime.sh` 在 `DSH_SOURCE_TREE` 为空时先在下载 Node 前预检精确版本，再在 Node 就绪后调用 `dsh_resolve_target_version` 并执行 `dsh_version_below_floor` 检查与版本锁定。
6. 在 `tests/unit.sh` 新增上述四组回归测试。

## Alternatives considered

- **为 `dsh update` 改用临时复制整棵 `app/` 再原子切换**：会在 Termux 端侧瞬时翻倍磁盘占用和耗时，按已确认方案保持原地 `npm install` + 精确回退提示。
- **在 `auto_refresh_machinery()` 中对开发版增加强制交互确认**：每次执行 `dsh update` 都会被打断且不利于 `-y` 自动化；本地版本高于 `latest` 时直接保持本地版本更符合预期。

## Consequences

- 开发版或高于 `latest` 的预发布版运行 `dsh update` 不会被隐式降级回旧版 machinery。
- 弱网挂死、EOF 静默失败与损坏的暂存补丁规则都能快速以可读错误信息中止。
- `build-runtime.sh` 与 `install-dsh.sh` / `update.sh` 共享一致的 npm 支持下限防线。
