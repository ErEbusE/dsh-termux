<!--
发版说明（Release Notes）：
- 推送 `release` 分支或手动触发 `release.yml` 时，CI 会自动剥离本注释块并将正文置于 GitHub Release 顶部。
- `workflow_dispatch` 传入 `notes` 时会优先覆盖本文件。
- 每次发版前由维护者或 Agent 更新本文件即可（仅记录自上一正式版以来的增量变更）。
-->

### 修复（v3.1.1）

- **修复 `v2.2.1` 升级 `v3` 后执行 `dsh update -y` 报无 `manifest.json` 错误**：
  - 根因：旧版 `v2.2.1`（`git apply` 补丁体系）没有 `app/.dsh-termux-patches/manifest.json`；升到 `v3` 后若目标版本仍是已安装的 `0.3.0-rc.4`（或存在未升版的子包），`npm install` 会跳过重新解包已有 `@deepseek-ai/*` 目录，导致 `patches/apply.mjs` 检测到残留标记后报错中止（`appears already patched without a matching manifest`）。
  - 修复：`patches/apply.mjs` 新增 `unmanifested` 检测子命令（同时识别 `dsh-termux-` 与 `platformLinkDenied` 标记），`lib/patches.sh` 暴露 `dsh_list_unmanifested_packages`；`dsh update` 在 `npm install` 前仅将检测到遗留补丁的 `@deepseek-ai/*` 小包移入临时备份目录迫使 npm 重新解包纯净文件（不触碰大型原生依赖），若 `npm install` 失败则自动原样回滚。
  - `dsh update patches` 遇无 `manifest` 遗留补丁时给出明确提示，引导执行 `dsh update -v <installed> -y` 或 `-t alpha -y` 完成迁移。

### 升级提示

- 若你在 `v3.1.0` 上遇到了 `appears already patched without a matching manifest`，直接重新运行 `dsh update -y`（或 `dsh update -t alpha -y` 升级至 `0.4.0-alpha.1`）即可自动完成迁移并建立 `v3` 补丁清单。
