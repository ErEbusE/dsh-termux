# Agent Note: 更新器新增 dsh update node 支持与不合规 Node.js 自动升级引导

Status: implemented

## Problem

此前 `scripts/update.sh` 仅支持更新补丁集与 `@deepseek-ai/dsh` npm 包，不具备更新内置 Node.js 二进制（`$RUNTIME_DIR/node/`）的能力。当 Node.js 安全基线提升（例如 CVE-2026-143945 将 26.x 最低版本提高至 `26.15.1`）或未来上游提升 Node.js 引擎要求时，使用 `dsh update` 的用户会被硬阻断，只能重新运行整包 `install.sh` 或手工克隆仓库执行 `scripts/install-node.sh`。

同时，运行时目录与 `dsh-termux-patches.tar.gz` 未随包携带 `NODE_VERSION`，更新器无法在离线或无仓库检出环境下以单一事实源获知项目当前推荐的默认 Node.js 版本。

## Decision

1. **打包链路同步内置 `NODE_VERSION`**：
   - 在 `packaging/build-patchset.sh`、`packaging/package-runtime.sh`、`scripts/setup.sh`、`scripts/staging.sh` 中随 `VERSION` 一并携带 `NODE_VERSION`；更新 `tests/static.sh` 的成员清单断言。
   - 在 `scripts/update.sh` 的 `stage_patch_set`、`validate_patch_set`、`install_machinery_from_stage` 中以**向下兼容（可选）**方式处理 `NODE_VERSION`，确保从旧版（如 `v2.1.1`）补丁包升级时不报错；同时将其纳入 `machinery_signature`，使项目发版升级 `NODE_VERSION` 时可被自动感知。
2. **新增 `dsh update node` 子命令**：
   - 支持 `-v/--version <X.Y.Z>` 指定目标版本、默认解析顺序为 `DSH_NODE_VERSION` → `$RUNTIME_DIR/NODE_VERSION` → `$BASE_DIR/NODE_VERSION` → 远程 `NODE_VERSION`。
   - 在线下载支持 `DSH_NODE_MIRROR`（默认 `https://nodejs.org/dist`），强制下载同目录 `SHASUMS256.txt` 并校验 64 位 SHA-256；离线模式支持 `--from <archive|dir>`。
   - 无论在线还是离线，均在暂存目录 `$RUNTIME_DIR/node.new.$$` 内完成 `configure_glibc_node`、`--version` 探针、`validate_node_version` 校验与 `-e 'process.exit(0)'` 冒烟，全部通过后再通过 `mv node -> node.old.$$` + `mv node.new.$$ -> node` 原子切换（失败自动回滚，且基于 POSIX inode 语义不中断正在运行的 `dsh web`）。
3. **默认 `dsh update` 条件联动**：
   - 在 `cmd_dsh` 中先执行 `auto_refresh_machinery` 以获取最新 `lib/common.sh` 与 `NODE_VERSION`；仅当本地 Node.js 不满足 `DSH_NODE_VERSION_REQ` 时输出警告并询问是否先升级 Node.js 至推荐版本（`-y` 自动执行），升级成功后再无缝继续更新 `dsh`。本地 Node.js 已合规时不额外下载 ~30MB 二进制。
4. **测试与文档闭环**：
   - 在 `tests/static.sh` 与 `tests/unit.sh` 覆盖 `node` 帮助契约、前置漏洞版本拦截、`--from` 离线漏洞包拒绝与正常替换、SHA-256 不匹配回滚保护、`update -y` 自动升级不合规 Node.js 以及已为目标版本时的幂等跳过。
   - 同步更新 `README.md`、`README.en.md`（并移除此前不准确的“同时支持 Web UI 与 CLI”表述）及 `RELEASE_NOTES.md`。

## Alternatives considered

1. **仅提供独立 `dsh update node`，默认 `dsh update` 仍直接报错中止**：实现更简单，但用户在收到安全基线拦截后仍需手动多执行一次命令；采用“仅在不合规时提示/自动升级”既不增加常规更新开销，又打通了升级闭环。
2. **每次默认 `dsh update` 无条件将本地 Node.js 对齐到最新 `NODE_VERSION`**：会在用户每次日常更新 `dsh`（尤其是移动网络下）触发 ~30MB Node.js 压缩包下载，体验过重，因此否决；需要主动升小版本时由用户按需执行 `dsh update node`。
3. **跳过 `SHASUMS256.txt` 校验以简化下载逻辑**：移动网络截断或镜像异常风险高，且 `SHASUMS256.txt` 仅数 KB，保留强制校验成本极低、收益明确，因此坚持校验。

## Consequences

- **直接收益**：无仓库检出的普通用户可通过 `dsh update node`（或在 `dsh update` 遇不合规 Node.js 时一键）安全升级内置 glibc Node.js，且全程受 SHA-256、版本下限与原子回滚保护。
- **兼容性与约束**：在线更新 `.tar.xz` 需设备具备 `xz`（Termux 默认提供，缺失时会给出 `pkg install xz-utils` 提示）；从旧版 `v2.1.1` 首次升级时，旧补丁包不含 `NODE_VERSION`，更新器会自动回退至读取远端 `NODE_VERSION` 或引导用户通过 `-v` 指定。
