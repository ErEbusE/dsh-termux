# Agent Note: 修复 v2.2.1 升级 v3 后执行 `dsh update -y` 报无 manifest 已打补丁错误

Status: implemented

## Problem

`v2.2.1`（旧版 `git apply` 补丁体系，无 `app/.dsh-termux-patches/manifest.json`）用户在升级到 `v3.1.0` 后执行 `dsh update -y` 时，`auto_refresh_machinery` 会先把脚本和补丁引擎更新到 `v3` 并重启 `update.sh`。当 npm `latest` 与本地已装版本相同（如均为 `0.3.0-rc.4`）或任意子包版本未发生变化时，`npm install` 会跳过重新解包已有 `@deepseek-ai/*` 目录，导致 `patches/apply.mjs` 检测到残留的 `dsh-termux-*` / `platformLinkDenied` 标记但缺少匹配的 `manifest.json` 而报错中止：

```text
!! dsh-api-terminal-controller/lib/index.js appears already patched without a matching manifest.
```

## Decision

1. **在 `patches/apply.mjs` 增加无 manifest 遗留包检测（`unmanifested`）**：
   - 抽出 `hasLegacyPatchMarkers(text)`（同时覆盖 `dsh-termux-` 与 `platformLinkDenied`），供 `applyAll()` Phase 1 与 `listUnmanifested()` 共用。
   - 新增 `node patches/apply.mjs unmanifested <work_dir>` 子命令：扫描 `uniqueTargets()`，找出所有“磁盘存在但缺少有效 `manifest.json` 校验项（缺失/SHA-256 不匹配/备份缺失或损坏）且包含遗留补丁标记”的目标文件，去重排序输出对应 `@deepseek-ai/<pkg>` 包目录名。
2. **在 `lib/patches.sh` 暴露 `dsh_list_unmanifested_packages`** 薄封装。
3. **在 `scripts/update.sh` 定向备份、重拉并支持失败回滚**：
   - `cmd_dsh` 在执行 `npm install "@deepseek-ai/dsh@${target_ver}"` 之前调用 `dsh_list_unmanifested_packages`。若检测到遗留包，仅将这些小体积 JS 包移入临时备份目录 `$work/unmanifested-bak/`，迫使 npm Arborist 重新解包原始纯净源码（不触碰 `libreoffice-kit`、`sharp`、`sherpa-onnx` 等大型原生依赖包）。
   - 若 `npm install` 失败，立即将 `$work/unmanifested-bak/*` 原样恢复回 `$APP_DIR/node_modules/@deepseek-ai/`，保证原运行时仍可启动。
   - `cmd_patches` 若因 `appears already patched without a matching manifest` 失败，输出明确的可操作提示，引导用户执行 `dsh update -v <installed> -y`（或 `-t alpha -y`）完成纯净重拉与清单建立。
4. **补充回归测试（`tests/unit.sh` `11j(h)`）**：验证 `unmanifested` 检测、成功迁移生成 `manifest.json`、以及 `npm install` 失败时遗留包完整回滚。

## Alternatives considered

- **始终传递 `npm install --force`**：未采用。会强制重下并覆盖全部大型预编译原生依赖，在移动端弱网和低内存环境下耗时且易触发超时/OOM。
- **通过正则直接剥离文件中的旧补丁标记或回退代码**：未采用。旧版 `git apply` 补丁形态随版本变化，正则反向剥离极易引入语法错误或静默遗漏，远不如让 npm 重新解包纯净上游文件安全。

## Consequences

- **收益**：`v2.2.1` 老用户升级到 `v3.1.1+` 后，即使目标版本仍是已安装的 `0.3.0-rc.4` 或存在未升版的子包，`dsh update -y` 也能自动、安全、仅针对受影响的 `@deepseek-ai/*` 小包完成纯净重拉、补丁重打与 `manifest.json` 建立；网络异常失败时会回滚原包。
- **权衡**：首次从 `v2` 迁移时会多一次少量 `@deepseek-ai/*` 包的 npm 下载；完成一次后即拥有完整 `v3` `manifest.json`，后续更新不再触发备份重拉。
