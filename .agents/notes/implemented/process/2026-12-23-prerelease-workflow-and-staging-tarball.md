# Agent Note: 重构 pre-release.yml 与增强 staging.sh 离线/预发布安装

Status: implemented

## Problem

在为 `dsh-v0.4.0-alpha.1` 触发 `pre-release.yml` 源码构建与真机测试时，暴露出以下体验与安全缺陷：

1. **误读正式版说明**：`pre-release.yml` 在 `notes` 为空时会回退读取 `RELEASE_NOTES.md`，把正式版历史条目和“内置 `0.3.0-rc.4`”文案混入预发布说明页。
2. **缺少可下载的 dry-run 产物**：`dry_run=true` 或 PR 触发时不会上传 Artifact，且仍受同名 tag 已存在门禁影响，无法在不公开发布 Release 的情况下拉取产物做真机测试。
3. **迭代效率与参数能力不足**：缺少 `force`（覆盖重建同名预发布）、`tag` 与 `node_version` 覆盖输入；`setup-node` 写死 `node-version-file` 导致无法覆盖 Node 版本；`build-runtime.sh` 未透传 `DSH_NODE_VERSION`；上游 `pnpm install` 缺少 store 缓存。
4. **`staging.sh` 缺少包/Release 安装入口**：`scripts/staging.sh install` 仅支持从 npm 安装（`-t`/`-v`），测试预发布版或本地 tarball 时必须手工解包、跑 `patchelf` 和写 wrapper。
5. **源码打包安装 `EBADPLATFORM` 失败**：在 `pre-release.yml` 运行 `51355811506` 中，上游 `release:pack` 产出了 460 个 tarball，但 `packaging/build-runtime.sh` 的 `stage_from_source()` 将所有包无条件写入 `dependencies`，导致 `@deepseek-ai/dsh-cua-macos`（`"os": ["darwin"]`）在 `linux-arm64` 上触发 `npm error code EBADPLATFORM`。

## Decision

1. **重构 [.github/workflows/pre-release.yml](../../../../.github/workflows/pre-release.yml)**：
   - 新增 `tag`、`node_version`、`force` 输入，所有输入统一通过 job `env` 传递。
   - 移除读取 `RELEASE_NOTES.md` 的回退逻辑；未传 `notes` 时自动生成干净的预发布说明（附上游 commit 链接、构建信息表及 `staging.sh install -r` / 安装 / 回退命令）。
   - `dry_run=true` 与 PR 触发跳过 tag 门禁，并通过 `actions/upload-artifact@v7` 上传 `dsh-termux-runtime.tar.gz` 与 `install.sh`（保留 7 天）。
   - `Check release gate` 对 HTTP 200 的既有 release 检查 `prerelease` 字段：拒绝覆盖任何正式 Release（即使 `force=true`）；仅在 `prerelease=true && force=true` 时通过 `gh api` 将 tag 强制移至当前 `github.sha` 后重建覆盖。
   - 在 `Compute pre-release identity` 中校验 `node_ver`（复用 `lib/common.sh` 的 `validate_node_version`），将 `node_ver` 传给 `actions/setup-node@v7` 与 `build-runtime.sh`。
   - `Install pnpm` 输出 `store_path` 并配合 `actions/cache@v6` 缓存 `upstream/pnpm-lock.yaml` 对应的 pnpm store。
   - 发布步骤显式设置 `make_latest: false`，`Summary` 输出完整模式、上游 ref/SHA、Node 版本及 dry-run Artifact 名称。
2. **增强 [scripts/staging.sh](../../../../scripts/staging.sh)**：
   - `install` 新增 `-p/--package <tarball>` 与 `-r/--release <tag>`，强制 `-t`/`-v`/`-p`/`-r` 四选一互斥（冲突返回退出码 `2`）。
   - 从本地包或 GitHub Release 下载后，解压到同级临时目录、校验 `node/bin/node` 与 `@deepseek-ai/dsh/lib/bin.js`、调用 `configure_glibc_node` 与 `configure_glibc_app_binaries`，再原子交换到 `$STAGING_DIR`（失败自动回滚）。
   - 保持严格隔离（不触碰 `~/.local/opt/dsh-termux`、`~/.local/bin/dsh`、`~/.bashrc` 或写入 `~/.dsh`），并在完成后执行只读 `dsh_warn_v04_migrations`。
3. **修复 [packaging/build-runtime.sh](../../../../packaging/build-runtime.sh) 的 `stage_from_source()` 平台过滤**：
   - 参照上游 `scripts/release/verify-packed-install.ts` 的 `acceptsNpmPlatform` 逻辑，按各 tarball `package/package.json` 的 `os` / `cpu` 字段与当前宿主平台（`process.platform` / `process.arch`）比对。
   - 兼容当前平台的包写入 `dependencies`，异平台包（如 `dsh-cua-macos`、`dsh-cua-windows`）写入 `optionalDependencies`，并分别统计输出数量。
4. **补充单测与文档**：
   - 在 [tests/unit.sh](../../../../tests/unit.sh) 增加 `10c`（验证 `staging.sh install -p` 隔离安装、`DSH_HOME` 硬绑定、凭据 `0600` 单向拷贝与参数互斥校验）与 `10d`（使用合成的通用包与 `"os": ["plan9"]` 异平台包验证 `stage_from_source()` 分流）。
   - 更新 [CONTRIBUTING.md](../../../../CONTRIBUTING.md) 中的 `dsh-staging` 用法与 CI 工作流表。

## Alternatives considered

1. **继续保留 `RELEASE_NOTES.md` 回退并在每次预发布时手动传 `-f notes=...`**：未采用。容易遗忘并把稳定版说明发布到预览版页面；默认生成干净说明更安全、省心。
2. **在 `pre-release.yml` 中允许 `force=true` 覆盖任意已有 tag**：未采用。必须通过 API 校验 `prerelease == true`，防止误操作覆盖正式版 Release。
3. **直接调用 `packaging/install.sh` 实现 `staging.sh -p/-r`**：未采用。`install.sh` 会写入 `bin/dsh` 并按需修改 shell RC，不满足 `dsh-staging` 严格零重叠的隔离保证。

## Consequences

- 预发布说明页不再被正式版 `RELEASE_NOTES.md` 污染；`dry_run=true` 可直接产出可下载测试包而无需公开发布；同名预发布支持安全 `force` 重建；pnpm store 缓存缩短后续源码构建耗时。
- 本地与真机验收预发布版/离线包只需一条 `bash scripts/staging.sh install -r <tag> -y` 或 `-p <tarball> -y`。
- 约束：`pre-release.yml` 的 `force`、`dry_run` Artifact 与 `actions/cache@v6` 路径需在下一次推送并手动触发 `pre-release.yml` 时在 GitHub Actions 上实跑验证。
