# Agent Note: 新增隔离试用环境管理脚本 scripts/staging.sh（dsh-staging）

Status: implemented

## Problem

在真机 Termux 上试用新版本 `dsh`（如 `alpha`/`rc` 通道）或验收新补丁时，直接覆盖主运行时（`~/.local/opt/dsh-termux` / 旧 `~/.local/opt/dsh-termux-runtime`）或共用 `~/.dsh` 存在破坏日常环境与迁移污染会话数据的风险；而每次手拼环境变量搭建临时环境又需要重复配置 LLM API Key。

## Decision

1. **新增仓库脚本 `scripts/staging.sh`**：
   - 采用与正式环境镜像对称的双层隔离结构：
     - 可随时重建的运行时目录：`~/.local/opt/dsh-termux-staging/`（`bin/dsh-staging`、`bin/dsh-open`、`node/`、`app/`、`lib/`、`scripts/update.sh`、`patches/`、`VERSION`）。
     - 独立长期保留的数据目录：`~/.dsh-staging/`（在 `bin/dsh-staging` 包装器中固化 `export DSH_HOME="${DSH_HOME:-$HOME/.dsh-staging}"`）。
     - 独立命令软链：`~/.local/bin/dsh-staging`（绝不触碰 `~/.local/bin/dsh`、`~/.bashrc`、主运行时目录及 `~/.dsh` 写操作）。
   - 提供 `install [-t TAG | -v VER] [-y]`、`sync-creds [--force]`、`status`、`clean [--all]` 四个子命令。
2. **凭据单向安全初始化（`sync-creds`）**：
   - 仅单向拷贝 `~/.dsh/.credentials.yaml` 与 `~/.dsh/.env` 到 `~/.dsh-staging/` 并强制设为 `0600` 权限，绝不创建符号链接；不拷贝 `settings.yaml` 与 `sessions/` 以避免跨版本配置/数据库迁移干扰；已存在时默认保留，仅 `--force` 覆盖。
3. **补充自动化单测**：在 `tests/unit.sh` 新增 `scripts/staging.sh` 离线隔离测试，验证单向拷贝（非软链）、`0600` 权限、不拷贝 `settings.yaml`/`sessions/`、默认不覆盖已有凭据，以及 `clean` 不触碰主 `bin/dsh` 与 `--all` 行为。

## Alternatives considered

1. **将试用环境放在项目文件夹内（gitignored）**：
   - 未采用。体积约 1GB 易拖慢索引，且位于 git worktree 内与真实用户环境存在差异。
2. **运行时与数据合在单目录、每次重装整体清空并自动复制全部 `~/.dsh/`**：
   - 未采用。复制 `sessions/` 与 `settings.yaml` 可能把旧版或主环境状态带入测试版引发迁移问题；独立长期保留 `~/.dsh-staging/` 只需首配一次凭据，后续反复重装运行时零额外配置。

## Consequences

- **直接收益**：维护者可一键通过 `bash scripts/staging.sh install -t alpha -y` 搭建/重装独立试用环境，使用 `dsh-staging web --port 3180` 与主环境并行运行互不干扰。
- **权衡**：`dsh-staging` 不修改 `~/.bashrc`（默认 `~/.local/bin` 已在 PATH 中）；升级 staging 运行时通过 `bash scripts/staging.sh install ...` 执行，而非调用主环境 `dsh update`。
