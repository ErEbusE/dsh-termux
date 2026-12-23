# Agent Note: 架构重构——零依赖 Node.js 声明式补丁引擎、外围脚本收口与 CI 优化（v3.0.0）

Status: implemented

## Problem

在完成 `0.4.0-alpha.1` 适配与 `pre-release.yml` 重构后，从第一性原理审视全仓（核心补丁管线、外围脚本与 6 个 GitHub Actions 工作流）暴露出以下结构性问题：

1. **核心补丁管线依赖 `git` 且脆弱**：19 个统一 diff 文件通过 `git apply` 执行，导致 Termux 运行时隐式依赖 `git`（但 `install.sh` 预检并不检查 `git`）；需维护 worktree prefix 绕过逻辑；同语义改动被迫拆成多份跨代 `.patch`（如 4 份 `SameSite=Lax`）；`dsh update patches` 依赖 `sed` 抓取 bash 数组回退旧补丁；应用阶段缺少 `node --check` 与全局不变量校验。
2. **外围脚本重复与安全缺口**：
   - Node.js 下载在 `scripts/update.sh` 具备 SHA-256 校验、镜像支持与原子替换，但 `scripts/install-node.sh` 与 `packaging/build-runtime.sh` 既无 SHA-256 校验也无原子替换。
   - `scripts/staging.sh` 复制维护了一套 `write_staging_wrapper`。
   - `configure_glibc_node` 与 `configure_glibc_app_binaries` 重复了 `patchelf` 暂存与原子替换流程。
   - `scripts/update.sh` 缺少防降级保护：处于 `0.4.0-alpha.1`（v3 存储）或 `0.3.0-rc.5` 的用户执行 `dsh update -y` 会被静默降级至 `latest`（`0.3.0-rc.4`），进而触发 `version-mismatch`。
   - `packaging/install.sh` 在用户确认前先向 `$PREFIX` 写入 `lib/common.sh`，且解包过程原地删除顶层目录。
   - `scripts/install-node.sh` 单次执行 `pkg install -y glibc-repo glibc glibc-runner`，未先装完 repo。
3. **CI 存在冗余与盲区**：
   - `patch-check.yml` 运行在 `ubuntu-latest`（x86_64）且只跑简化版启动冒烟，未覆盖 `tests/probes.sh` 的 arm64/Landlock/`SameSite=Lax`/Fetch Metadata 检查。
   - `candidate-artifact.yml` 在 PR 上无条件触发 60 分钟 arm64 构建。
   - `release.yml`、`candidate-artifact.yml`、`pre-release.yml` 重复了同一套构建/打包/冒烟步骤；`release.yml` 不支持基于官方 npm 包发布预发布版（`prerelease=true`）。
   - `tests/patch-matrix.sh` 串行执行约 45 次 `curl`，耗时超过 2.5 分钟。

## Decision

1. **以零依赖 Node.js 声明式补丁引擎替代 `git apply` + 19 个 `.patch` 文件**：
   - 新增 [patches/rules.mjs](../../../../patches/rules.mjs)（13 条声明式规则 + `replaceExact` 严格命中数断言 + `GLOBAL_INVARIANTS`）与 [patches/apply.mjs](../../../../patches/apply.mjs)（支持 `apply`/`reverse`/`verify`/`list`/`check-rules`）。
   - 保留原有全部 `dsh-termux-*` 标记；`attachment-local` 的 `publishImmutableAlias` 改进为 `writeFile(..., { flag: "wx" })` 避免已 `chmod(0400)` 竞态目标报 `EACCES`。
   - 引入 `app/.dsh-termux-patches/manifest.json` 与 `pristine/` 原始字节备份，写入后自动执行 `node --check` 语法检查，失败自动回滚；回退可逐字节还原原始 SHA-256。
   - **单跳兼容桥（无需额外中间发版）**：将引擎放在 `patches/` 目录内，保留 [patches/compat-v2.patch](../../../../patches/compat-v2.patch) 与 [lib/patches.sh](../../../../lib/patches.sh) 中单条 `DSH_PATCH_SET` 兼容存根，并保持 `dsh_summarize_patch_log` 的日志特征串不变。`v2.2.1` 老用户运行 `dsh update` 或 `dsh update patches` 时可先由旧版回退旧 19 个 `.patch` 到原始态，再直接调用新引擎完成单跳升级。
2. **外围脚本收口与加固（保持 `lib/common.sh` 单文件以兼容 `v2.2.1` 与 `install.sh`）**：
   - 在 [lib/common.sh](../../../../lib/common.sh) 收口 `_dsh_patchelf_set_interpreter`、`dsh_sha256_file`、`dsh_extract_node_archive`、`dsh_download_and_verify_node`、`dsh_stage_and_swap_node`（支持 `skip_configure=1` 供 Linux CI 使用），并通过可选环境变量参数化 `write_dsh_wrapper`。
   - [scripts/update.sh](../../../../scripts/update.sh) 复用统一 Node 下载/校验/替换助手，移除 `sed` 抓取旧补丁逻辑，并新增防降级保护（`-y` 默认拒绝，`>= 0.4.0-alpha.1 -> < 0.4.0-alpha.1` 额外警告 v3 存储风险，需 `--force` 显式允许）。
   - [scripts/install-node.sh](../../../../scripts/install-node.sh) 拆分两步 `pkg install` 并复用 SHA-256 校验安装；[scripts/staging.sh](../../../../scripts/staging.sh) 复用 `write_dsh_wrapper`；[packaging/install.sh](../../../../packaging/install.sh) 改为临时目录加载 `lib/common.sh` 并在同级目录完整解包、配置 ELF 后原子替换 `$PREFIX`（失败自动回滚）；`npm install` 统一加 `--no-audit --no-fund`。
3. **CI 工作流与测试重构**：
   - 新增复合动作 [.github/actions/build-and-package/action.yml](../../../../.github/actions/build-and-package/action.yml) 统一 `release.yml`、`candidate-artifact.yml`、`pre-release.yml` 的构建、探针、打包、校验与冒烟路径。
   - `verify.yml` 保持必需检查名 `verify / static` 不变并加 `persist-credentials: false`；`patch-check.yml` 切至 `ubuntu-24.04-arm` 并直接执行 `tests/run.sh probe`；`candidate-artifact.yml` 收敛为仅 `workflow_dispatch`（保留 14 天）；`release.yml` 新增 `prerelease` 布尔输入以支持发布官方 npm 预发布版且不影响 `releases/latest`；`pre-release.yml` 收窄 PR 触发路径。
   - [tests/patch-matrix.sh](../../../../tests/patch-matrix.sh) 改为 Node 并发下载并验证 `apply + verify + idempotent re-apply + exact reverse SHA-256`（4 个版本由数分钟降至约 39 秒）；[tests/static.sh](../../../../tests/static.sh) 增加全部工作流/动作 YAML 校验与 Node 补丁引擎校验。

## Alternatives considered

1. **运行期 Node `--import` / ESM hook 拦截 `fs.link`**：未采用。`dsh-attachment-local`、`dsh-util-file-operations`、`dsh-session-persistence-jsonl` 需要三种不同的回退语义（`wx` 复制、`rename`+跳过 `unlink`、`COPYFILE_EXCL` 排他复制），且无法触达 `dsh-exec-host-ssh` 远端模板字符串、独立子进程及 CJS worker，还可能污染 Agent 子进程。
2. **拆分 `lib/common.sh` 为多个子文件**：未采用。`v2.2.1` 自更新器仅拷取 `lib/common.sh`、`lib/patches.sh`、`scripts/update.sh` 与 `patches/`，`install.sh` 亦会先单独解压 `lib/common.sh` 加载，拆分会破坏单跳升级与独立安装契约。
3. **额外发布一个中间桥接版本再升级 `v3.0.0`**：未采用。审计 `v2.2.1` 源码后确认 `compat-v2.patch` + 单条 `DSH_PATCH_SET` + `patches/apply.mjs` 即可完成安全单跳升级。

## Consequences

- 彻底移除运行时 `git` 依赖与 worktree prefix 坑，19 份 `.patch` 收敛为 13 条声明式规则与 1 份兼容存根；所有安装路径（`install-node.sh`、`update.sh`、`build-runtime.sh`）均享有一致的 SHA-256 校验与原子替换；`dsh update -y` 不再意外把 `0.4.x`/`next` 降级回 `0.3.x`。
- `patch-matrix` 覆盖 `0.2.2-rc.5`、`0.3.0-rc.4`、`0.3.0-rc.5`、`0.4.0-alpha.1` 四代 npm 包且速度提升约 4–5 倍；`patch-check` 直接在 arm64 runner 执行完整探针。
- 已知约束：`v3.0.0` 涉及核心补丁引擎替换，`DSH_VERSION` 维持 `@deepseek-ai/dsh@0.3.0-rc.4` 以匹配 npm `latest`，避免默认稳定通道用户遭遇不可逆 v3 存储升级；同时通过 `release.yml` 的 `prerelease=true` 发布基于官方 npm 包的 `v3.0.0-alpha.1` 供尝鲜。
