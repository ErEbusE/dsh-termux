# 贡献与维护指南

本文档面向参与开发、测试与发版的贡献者；用户安装与使用见 [README.md](README.md)，Android 适配原理见 [PATCHES.md](PATCHES.md)。

## 项目结构

```text
dsh-termux/
├─ assets/          README 矢量 Logo、终端演示 SVG 及生成脚本（generate.py）
├─ lib/             共享 Shell 库（common.sh：UI/ELF/Node SHA-256 校验与包装器；patches.sh：Node 补丁引擎薄封装）
├─ scripts/         Termux 安装、更新与 staging 脚本（setup.sh、update.sh、staging.sh 等）
├─ packaging/       Release 安装器与打包脚本（install.sh、build-runtime.sh、package-runtime.sh 等）
├─ patches/         零依赖 Node.js 声明式补丁引擎（apply.mjs、rules.mjs、compat-v2.patch）
├─ tests/           轻量化测试套件（run.sh：static / unit / matrix / docs / probe）
├─ VERSION          项目 SemVer 版本号（发版 tag 为 v<VERSION>）
├─ DSH_VERSION      Release 默认内置的 @deepseek-ai/dsh npm spec
├─ NODE_VERSION     运行时内置的 Node.js LTS 版本
└─ RELEASE_NOTES.md 待发版说明（CI 自动嵌入 GitHub Release 正文顶部）
```

## 本地隔离试用（`dsh-staging`）

在 Termux 真机验收新版本或新补丁时，使用 [scripts/staging.sh](scripts/staging.sh) 构建独立环境，不触碰主运行时（`~/.local/opt/dsh-termux`、`~/.local/bin/dsh`、`~/.bashrc`），对 `~/.dsh` 仅只读拷贝凭据、绝不写入：

```sh
bash scripts/staging.sh install -t alpha -y        # 安装 npm dist-tag 到 ~/.local/opt/dsh-termux-staging
bash scripts/staging.sh install -r <tag> -y        # 直接安装 GitHub Release / pre-release 运行时包
bash scripts/staging.sh install -p <tarball> -y    # 安装本地 dsh-termux-runtime.tar.gz 离线包
dsh-staging --version                              # 数据目录固定为 ~/.dsh-staging
dsh-staging web --port 3180                        # 与主环境并行运行
bash scripts/staging.sh status                     # 查看版本与凭据状态
bash scripts/staging.sh sync-creds [--force]       # 单向安全拷贝 .credentials.yaml / .env（0600）
bash scripts/staging.sh clean [--all]              # 清理运行时（--all 连同 ~/.dsh-staging 一并删除）
```

## 测试体系

统一入口为 [tests/run.sh](tests/run.sh)（与 CI `verify.yml` 完全同源）：

```sh
bash tests/run.sh                             # 全套快速验证（static + unit + matrix + docs）
bash tests/run.sh static --require-shellcheck # bash -n、ShellCheck、补丁注册表与脚本契约
bash tests/run.sh unit                        # 包装器、opener、SemVer/Node 基线、staging 及离线 mock E2E/PTY 单测
bash tests/run.sh matrix                      # 拉取 npm latest/next/alpha 子包 tarball 校验打补丁与回退
bash tests/run.sh docs                        # 校验所有 Markdown 相对链接与锚点
bash tests/run.sh probe <app_dir> [node_bin]  # 对隔离树跑真机行为探针（拒绝指向主运行时）
```

> CLI 视觉样式统一维护在 [lib/common.sh](lib/common.sh) 的 `dsh-ui-embed` 区块；[packaging/install.sh](packaging/install.sh) 因需独立执行而内嵌同一区块，`tests/static.sh` 会校验两者字节一致。`scripts/` 下开发脚本统一通过共享 `ui_*` 组件输出。

> 任何落到真机行为的改动（安装、更新、补丁、浏览器跳转），均需在真机 Termux 上通过 `dsh-staging` 实测确认后再合入发版。

## CI 工作流

| 工作流 | 触发时机 | 作用 |
|---|---|---|
| `verify.yml` | 每次 PR / push 到 `main` | 调用 `tests/run.sh` 执行 `static`、`unit`、`matrix`（Node 并发拉取）、`docs` |
| `patch-check.yml` | `patches/`、`lib/patches.sh`、`tests/probes.sh`、`DSH_VERSION`、`NODE_VERSION` 变更或手动触发 | 在 `ubuntu-24.04-arm` 上完整 `npm install` + Node 补丁引擎 + `tests/run.sh probe` 真机级探针 |
| `candidate-artifact.yml` | 手动触发（`workflow_dispatch`） | 复用 `.github/actions/build-and-package` 构建 arm64 候选产物并上传 14 天 Artifact（不发布） |
| `update-release-assets.yml` | 手动触发（`workflow_dispatch`） | 将已验证的 `candidate-artifact` 产物在 GitHub 机房内原地覆盖到已有 Release（不新建发版、不改 Tag） |
| `release.yml` | push 到 `release` 分支或手动触发 | 复用 `.github/actions/build-and-package` 发布正式 Release（支持 `prerelease=true` 发布官方 npm 预发布版且不影响 `releases/latest`） |
| `pre-release.yml` | 手动触发（PR 变更时仅 dry-run） | 从上游源码构建预发布版（支持 `ref`、`tag`、`node_version`、`force`、`dry_run`；自动生成正文不读取 `RELEASE_NOTES.md`，缓存 pnpm store，`dry_run`/PR 上传 7 天 Artifact，发布时强制 `make_latest: false` 不影响 `releases/latest`） |

## 发版流程

`main` 仅做开发集成，**不会触发发版**；正式发版由专用 `release` 分支驱动：

1. 在 `main` 上确认 `bash tests/run.sh` 全绿并在真机通过 `dsh-staging` 验收。
2. 更新 [RELEASE_NOTES.md](RELEASE_NOTES.md) 写明本次增量变更（支持完整 Markdown，维护者或 Agent 均可编辑）；如需切换内置上游版本，同步更新根目录 `DSH_VERSION`（如 `@deepseek-ai/dsh@0.3.0-rc.4` 或 `@deepseek-ai/dsh@latest`）；如终端 UI 或版本号有变，可运行 `python3 assets/generate.py` 刷新 README 演示 SVG。
3. 如本次包含本项目代码/补丁变更，单独提交一次 `VERSION` bump（如 `2.1.2`）。
4. 将 `release` 分支快进到目标提交并推送，即自动触发 `release.yml` 按 `DSH_VERSION` 构建发布：
   ```sh
   git checkout -B release main
   git push origin release
   ```
5. 若需临时覆盖构建参数，也可在 GitHub Actions 手动 dispatch `release.yml`（可指定 `dsh_version`、`node_version`、`tag`、`notes`）；发布成功后 CI 会通过 `GITHUB_TOKEN` 自动将 `release` 分支快进到本次发布提交，不再与 `main` / Tag 脱节。此外，若将 `release` 分支补推到已发布相同 Tag 的提交，`release.yml` 会幂等跳过而不报红。

## 提交规范

- 提交信息使用英文 conventional 前缀（`feat` / `fix` / `refactor` / `docs` / `ci`）。
- 非平凡的代码/架构/流程变更须同步在 `.agents/notes/` 记录决策笔记（规范见 `.agents/notes/README.md`）。
- 修改 `scripts/update.sh` 帮助文案时保持 `# help-begin` / `# help-end` 哨兵区块完整。
- 提交 Pull Request 时请按 [.github/PULL_REQUEST_TEMPLATE.md](.github/PULL_REQUEST_TEMPLATE.md) 填写变更摘要、变更类型与验证清单，并在社区协作中遵守 [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md)。
