# Agent Note: 最小在线安装模式（`install.sh --minimal`）与 Node `.tar.gz` 自动回退

Status: implemented

## Problem

1. 预构建安装包 `dsh-termux-runtime.tar.gz` 体积约 275 MiB。当上游 `@deepseek-ai/dsh` 发布新版本（如 `0.4.0-alpha.2`）而本项目尚未发新 Release 时，新用户若走默认一键安装，必须先下载 275 MiB 旧版全量包，再通过 `dsh update` 重新下载一次新版 `dsh`，造成重复下载；而仓库克隆路径（`scripts/setup.sh`）又要求额外安装 `git` 并保留本地源码目录。
2. 现有 `dsh_download_and_verify_node()` 硬编码下载 `node-v<ver>-linux-arm64.tar.xz`，未安装 `xz-utils` 的 Termux 环境在完整下载 ~28 MiB 并校验 SHA-256 后，才在解压阶段报错要求手动安装 `xz-utils` 重试。
3. `scripts/install-dsh.sh` 此前默认写死 `@deepseek-ai/dsh@latest`，未像 `scripts/install-node.sh` 和 `packaging/build-runtime.sh` 那样优先读取仓库根目录的 `DSH_VERSION` 单一事实源。

## Decision

1. **Node.js `.tar.gz` 自动回退（零新增依赖）**：
   - 在 `lib/common.sh` 新增 `dsh_node_archive_name()`：检测到 `xz` 时返回 `.tar.xz`（更小），缺失 `xz` 时自动回退为 `.tar.gz`（官方与主流镜像均同时提供并记录于 `SHASUMS256.txt`），由内置 `tar -xzf` 解压。
   - 更新 `dsh_download_and_verify_node()`、`packaging/build-runtime.sh`、`scripts/install-node.sh`、`scripts/update.sh` 共用该助手，并在触发 `.tar.gz` 回退时输出单行友好提示（提示安装 `xz-utils` 可减小下载体积），不维护额外状态或计数器。
2. **`patch-check.yml` 产出已验证通道清单 `VERIFIED_CHANNELS`**：
   - 让 `sync-upstream-notes` 依赖 `matrix`（`if: always()` 保证上游更新日志始终同步），仅当 `matrix` 补丁矩阵全部通过时，生成 `VERIFIED_CHANNELS`（包含 `DSH_LATEST`、`DSH_NEXT`、`DSH_ALPHA` 与按 SemVer 最高版本计算出的 `DSH_RECOMMENDED`）并随更新日志一起提交到 `upstream-notes` 孤儿分支。
3. **复用 `scripts/update.sh` 实现薄引导安装（`install.sh --minimal`）**：
   - 在 `scripts/update.sh` 增加内部引导模式（`DSH_BOOTSTRAP_INSTALL=1` + `DSH_DEFAULT_SPEC`），允许对空 `app/` 目录首次安装并跳过自更新/重复横幅，同时完整复用既有 dist-tags 交互菜单、floor 校验、4GB V8 堆、补丁引擎、`dsoffice` patchelf、迁移提示与 `.update-check` 快照写入（原生兼容 `DSH_NODE_MIRROR` 与 `npm_config_registry`）。
   - 在 `packaging/install.sh` 新增 `--minimal`、`--dsh <TAG|VER>` 与 `-i/--interactive`：
     - 仅从 GitHub Release 下载既有的 ~61 KB `dsh-termux-patches.tar.gz` 并按 `SHA256SUMS` 校验（零新增 Release 资产）；
     - 复用 `lib/common.sh` 下载校验并配置 Node.js；
     - 未传 `--dsh` 时读取 `upstream-notes/VERIFIED_CHANNELS` 中的 `DSH_RECOMMENDED`（拉取失败自动回退为 npm `dist-tags` 中最高 SemVer）；
     - 委托 `scripts/update.sh` 完成 `dsh` 安装与补丁；在 `curl | bash` 管道调用且传入 `-i/--interactive` 时，通过 `< /dev/tty` 直接进入 `update.sh` 原生通道选择菜单；
     - 收尾完全复用现有原子 swap、回滚、`write_dsh_wrapper`、软链、Shell PATH 注入与完成横幅。
4. **统一 `scripts/install-dsh.sh` 默认值**：优先读取 `DSH_VERSION` 环境变量，其次读取仓库根目录 `DSH_VERSION`，最后回退 `@deepseek-ai/dsh@latest`。
5. **文档与单测**：在 `README.md` / `README.en.md` 中将 `--minimal` 作为进阶轻量选项简洁注明（保持预构建一键安装为默认主推路径，不内置第三方镜像列表）；在 `tests/unit/install.sh` 补齐离线 mock E2E（含无 `xz` 的 `.tar.gz` 回退、`VERIFIED_CHANNELS`、`--dsh` 覆写、404 最高 SemVer 回退、以及真实 PTY 管道 `-i` 交互选版测试）。

## Alternatives considered

1. **在 GitHub Releases 额外打包发布 `dsh-termux-node-only.tar.gz`**：
   - 未采用。会增加 CI 构建与存储产物，而复用现有 61 KB `dsh-termux-patches.tar.gz` + 官方/镜像 Node 包即可零新增资产达成同样目标。
2. **在 `packaging/install.sh` 中直接调用 `lib/patches.sh` 并自写 `npm install` 流程，而不对接 `scripts/update.sh`**：
   - 未采用。会复制 `update.sh` 的核心业务流程（dist-tags 解析、floor 校验、补丁摘要、迁移提示、`.update-check` 播种与交互菜单），提高双份维护成本；通过内部 `DSH_BOOTSTRAP_INSTALL=1` 委托 `update.sh` 保持了单一事实源。
3. **在安装器中内置第三方镜像站交互选择菜单**：
   - 未采用。第三方镜像同步延迟与可用性波动会给小型项目引入持续维护负担；遵循标准环境变量 `DSH_NODE_MIRROR` 与 `npm_config_registry` 更克制可靠。

## Consequences

- **直接收益**：新用户可通过 `curl ... | bash -s -- --minimal`（或加 `-i` 交互选版、`--dsh <tag|ver>` 指定版本）仅从 GitHub 下载 ~96 KB 即一步装上最新已验证版 `dsh`，且无需 `git` 与 `xz-utils`。
- **兼容与安全**：默认无参数安装路径（预构建全量包）行为完全不变，继续照顾低内存设备与离线场景；`VERIFIED_CHANNELS` 仅在 `patch-check` 补丁矩阵通过后更新，防止上游破坏补丁的新版影响首次安装体验。
- **已知边界**：`--minimal` 仍需端侧执行 `npm install`（建议 8GB+ 内存）且依赖 Node/npm 源可达性。
