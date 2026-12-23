<!--
发版说明（Release Notes）：
- 推送 `release` 分支或手动触发 `release.yml` 时，CI 会自动剥离本注释块并将正文置于 GitHub Release 顶部。
- `workflow_dispatch` 传入 `notes` 时会优先覆盖本文件。
- 每次发版前由维护者或 Agent 更新本文件即可（仅记录自上一正式版以来的增量变更）。
-->

### 主要变更

- **更新器自更新防自覆写与可靠性加固**：
  - 运行时组件（`lib/`、`scripts/update.sh`、`patches/`、`VERSION`、`NODE_VERSION`）改为经同目录暂存原子换新 inode 替换，并在 `scripts/update.sh` 末尾收口为复合块执行，消除 `dsh update patches` 自覆写脚本引发的末尾语法报错；TTY 模式下重写启动器前会重载新版 `lib/common.sh`。
  - 修复错误传播被吞掉导致的假成功：`_apply_refreshed_patch_set`、`_reverse_old_patch_set`、`configure_glibc_node`、`configure_glibc_app_binaries` 与 `dsh_install_machinery` 全部显式返回失败状态并清理暂存文件。
  - 自定义 `--prefix` / `--bin` 安装路径显式绑定到 `dsh update`（通过 wrapper 导出 `DSH_RUNTIME_DIR`、`DSH_APP_DIR` 及 `DSH_BIN_DIR`），避免误操作默认运行时。
  - `dsh update check` 收紧为严格只读（不再改写 Node ELF）；`dsh update node` 不再在未重打补丁的情况下静默刷新 `VERSION`/`patches/`，并增加内置 `npm-cli.js` 完整性校验；`dsh-staging` wrapper 固定 `DSH_HOME`，防止继承生产环境变量。
- **修复 `createIfAbsent` 在 Android SELinux 下的并发排他创建竞态**：
  - `dsh-util-file-operations-link-fallback.patch` 与 `dsh-exec-host-daemon-link-fallback.patch` 在 `link(2)` 被拒绝时改用 `fs.copyFile(..., COPYFILE_EXCL)`（内核 `O_CREAT | O_EXCL`），保留并发排他创建与 `EEXIST` 语义。
- **统一共享 CLI 视觉组件**：
  - 共享终端 UI 收口到 `lib/common.sh` 的最小 `dsh-ui-embed` 核心块（`packaging/install.sh` 内嵌同步并由静态测试校验零漂移），`scripts/` 下本地安装与 `staging.sh` 脚本统一使用共享 `ui_*` 组件。
  - `USE_COLOR` 判定收紧为 `[ -t 1 ]` 防止管道输出混入 ANSI 转义码；通过 `DSH_SUBSTAGE=1` 避免 `setup.sh` / `staging.sh` 嵌套调用重复打印完整横幅与误导性 `Next` 提示；补齐 `ui_rail` 无末尾换行及 `staging.sh <subcmd> -h` 输出边界。
- **文档、资源与 CI 改进**：
  - 修复 README Logo SVG 在部分字体下截断 `zero root` 的问题（`viewBox` 扩至 `540x104`），同步更新双语 README 与演示 SVG。
  - `release.yml` 与 `pre-release.yml` 显式绑定 `target_commitish` 并开启 `fail_on_unmatched_files: true`；修正 `dsh_floor_refusal` 与 `packaging/build-patchset.sh` 中过时的 `-p` / `--self` 说明。
- **`dsh 0.4.0-alpha.1` 兼容性核查与只读迁移提示**：
  - 已拉取并审计上游 `dsh-v0.4.0-alpha.1`（`e018ed8b99`）源码：全部 19 个补丁位点与前提条件无漂移，未发现新增硬链接、`SameSite=Strict`、`Sec-Fetch-Site`、`/bin/bash`、`/tmp/` 或 glibc ELF 兼容破坏，Node `engines` 与 `pre-release.yml` 源码打包流程保持兼容。
  - 在 `lib/common.sh` 新增只读检测 `dsh_warn_v04_migrations` 并接入 `scripts/update.sh`：升级到 `>= 0.4.0-alpha.1` 时检测未升至 v3 的 `storages/{workspace,schedule}.json` 以及 `cordis.patch.yml` / `cordis.yml` 中旧版 `auxiliary-model` 相关配置字段（`timeline-experimental`、`translator`/`cot-translation`、`session-title-llm`），仅提示不自动修改用户文件。
- 内置 `@deepseek-ai/dsh` 维持 `0.3.0-rc.4`（npm 暂未发布 `0.4.0-alpha.1`），内置 Node.js 维持 LTS `24.23.0`。

### 升级注意

- **Node.js `26.x < 26.15.1` 用户**：受 CVE-2026-143945 影响，请执行 `dsh update node -y`（或 `-v 26.15.1`）升级后重启正在运行的 `dsh web`；使用内置 LTS `24.23.0` 的用户不受影响。
- **升级或尝鲜 `dsh 0.4.0-alpha.1+`**：首次启动会将 `<DSH_HOME>/storages/workspace.json` 与 `schedule.json` 升级至 v3 并写入 `environment/change` 会话事件（旧版 `0.3.x` 会以 `version-mismatch` 拒绝加载）；如需回退请在首次启动前备份这两个文件。若配置了旧版 `timeline-experimental`、`translator`/`cot-translation` 或 `session-title-llm` 模型/推理字段，请按提示迁移至 `auxiliary-model-*` 与 `provider: llm`（参考上游 `docs/upgrade-guide/v0.4.0-alpha.1/auxiliary-models`）。
- **从 `v2.1.x` 通过 `dsh update patches` 升级**：因旧版 `update.sh` 存在原地覆写缺陷，本次升级完成提示后末尾仍可能出现一次无害的语法报错（升级本身已完成；也可改用 `dsh update` 更新）。升级至本版本（或从 `v2.2.0` 升级）后该问题彻底消除。
