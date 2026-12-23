<!--
发版说明（Release Notes）：
- 推送 `release` 分支或手动触发 `release.yml` 时，CI 会自动剥离本注释块并将正文置于 GitHub Release 顶部。
- `workflow_dispatch` 传入 `notes` 时会优先覆盖本文件。
- 每次发版前由维护者或 Agent 更新本文件即可（仅记录自上一正式版以来的增量变更）。
-->

### 主要变更（v3.0.0）

- **零依赖 Node.js 声明式补丁引擎（彻底移除运行时 `git` 依赖）**：
  - 以 `patches/apply.mjs` + `patches/rules.mjs`（13 条声明式规则）替代原有的 `git apply` + 19 份 `.patch` 文件，消除 worktree prefix 隐患与补丁上下文漂移。
  - 新增 `app/.dsh-termux-patches/` 原始文件备份与 SHA-256 清单，支持确定性幂等重打与逐字节回退，写入后内置 `node --check` 语法校验与全局不变量断言（失败自动回滚）。
  - `dsh-attachment-local` 别名复制回退改为 `{ flag: "wx" }`，避免竞态目标已 `chmod(0400)` 时报 `EACCES`。
  - **兼容 `v2.2.1` 老用户单跳无缝升级**：内置 `patches/compat-v2.patch` 与单条 `DSH_PATCH_SET` 兼容存根，现有 `v2.2.1` 直接运行 `dsh update` 或 `dsh update patches` 即可平滑迁移到 `v3.0.0` 新引擎。
- **外围脚本收口、防降级保护与安全性加固**：
  - 统一 Node.js 下载、SHA-256 校验、镜像支持与原子替换到 `lib/common.sh`（覆盖 `install-node.sh`、`update.sh`、`build-runtime.sh`）；统一 `patchelf --set-interpreter` 原子替换逻辑与 `write_dsh_wrapper` 启动器模板。
  - `scripts/update.sh` 新增**防降级保护**：当目标版本低于当前安装版本时，`-y` 模式默认拒绝（需 `--force` 显式放行），跨 `0.4.0+ -> 0.3.x` 额外警示 v3 存储不兼容风险。
  - `packaging/install.sh` 改为临时目录预加载 `lib/common.sh` 并在同级目录完整解包、配置 ELF 后原子替换 `$PREFIX`（失败自动回滚）。
  - `scripts/install-node.sh` 修复为两步 `pkg install`（先 `glibc-repo`，再 `glibc` 与 `glibc-runner`）；`scripts/staging.sh install` 新增互斥的 `-p/--package` 与 `-r/--release` 离线/Release 隔离安装入口。
  - 新增 `dsh_warn_v04_migrations` 只读检测：升级到 `>= 0.4.0-alpha.1` 时提醒备份预 v3 存储文件及迁移旧版 `auxiliary-model` 配置字段。
- **CI/CD 与测试优化**：
  - 提取共享复合动作 `.github/actions/build-and-package`，`release.yml` 新增 `prerelease` 输入支持直接基于官方 npm 包发布预发布版（不影响 `releases/latest`）。
  - `patch-check.yml` 迁至 `ubuntu-24.04-arm` 并直接执行完整 `tests/run.sh probe`；`candidate-artifact.yml` 收敛为按需手动触发；`pre-release.yml` 重构为默认不读 `RELEASE_NOTES.md`、支持 `dry_run` Artifact、`force`/`tag`/`node_version` 与 pnpm store 缓存。
  - `tests/patch-matrix.sh` 改为 Node 并发拉取，全量 `verify` CI 耗时降至 34 秒。
- 内置 `@deepseek-ai/dsh` 维持 `0.3.0-rc.4`（匹配 npm `latest`，避免默认稳定通道用户遭遇不可逆 v3 存储升级）；内置 Node.js 维持 LTS `24.23.0`。官方 npm `@deepseek-ai/dsh@0.4.0-alpha.1` 同步通过预发布版 `v3.0.0-alpha.1` 提供。

### 升级注意

- **从 `v2.2.x` 升级**：直接运行 `dsh update patches` 或 `dsh update -y` 即可单跳无缝升级至 `v3.0.0` 新补丁引擎。
- **尝鲜 `dsh 0.4.0-alpha.1+`（或 `v3.0.0-alpha.1`）**：首次启动会将 `<DSH_HOME>/storages/workspace.json` 与 `schedule.json` 升级至 v3 并写入 `environment/change` 会话事件（旧版 `0.3.x` 会以 `version-mismatch` 拒绝加载）；如需回退请在首次启动前备份这两个文件。若配置了旧版 `timeline-experimental`、`translator`/`cot-translation` 或 `session-title-llm` 字段，请按提示迁移至 `auxiliary-model-*` 与 `provider: llm`。
