# Agent Note: 运行时与仓库目录语义化重构及轻量化测试体系

Status: implemented

## Problem

1. **安装后运行时目录语义不清且职责混杂**：原 `~/.local/opt/dsh-termux-runtime/` 下，`work/` 命名含糊且同时混放 npm 依赖（`node_modules/`、`package.json`）与可执行包装脚本（`work/dsh`、`work/dsh-termux-open`）；`scripts/` 混放公共库（`common.sh`、`patch-lib.sh`）与更新器（`update-dsh.sh`）；临时下载目录叫 `downloads/`；根部还遗留空的 `bin/` 目录。
2. **仓库内目录分层混乱**：`scripts/` 混放编号安装脚本（`00-setup.sh`..`04-run-web.sh`）、公共库和更新器；`build/` 混放构建工具与面向用户的 `install.sh`；`.github/scripts/` 混放发布打包脚本与测试脚本；`patches/` 残留历史 `npm-` 前缀与 `-015` 版本后缀。
3. **测试体系与 CI 失效**：前序清理提交移除了重型沙箱框架 `.test-install/`（约 1.2 万行），导致 `.github/workflows/verify.yml`、`.github/scripts/patch-matrix.sh`、`.github/workflows/candidate-artifact.yml` 与 `CONTRIBUTING.md` 均存在失效引用。

## Decision

1. **重构安装后运行时目录为语义化扁平布局（`~/.local/opt/dsh-termux/`）**：
   - `bin/`：`dsh`（直执包装器，`~/.local/bin/dsh` 软链指向此处）与 `dsh-open`（Android Intent `$BROWSER` 打开器）。
   - `node/`：官方 Node.js `linux-arm64`（ELF interpreter 指向 Termux glibc）。
   - `app/`：npm 安装的 `@deepseek-ai/dsh`（`package.json` 与 `node_modules/`，替代原 `work/`）。
   - `lib/`：共享 Shell 库（`common.sh`、`patches.sh`）。
   - `scripts/`：维护脚本（`update.sh`）。
   - `patches/`：Android 补丁集（`*.patch`）。
   - `cache/`：本地下载缓存（替代原 `downloads/`，不打入 release tarball）。
   - `VERSION`：项目版本标识。
   - `packaging/install.sh` 检测到旧版 `~/.local/opt/dsh-termux-runtime` 时打印清理提示，不背负旧布局迁移包袱。
2. **仓库按职责清晰分层**：
   - `lib/`：`common.sh`、`patches.sh`。
   - `scripts/`：`setup.sh`、`install-node.sh`、`install-dsh.sh`、`apply-patches.sh`、`wire-launcher.sh`、`update.sh`。
   - `packaging/`：`install.sh`、`build-runtime.sh`、`build-patchset.sh`、`package-runtime.sh`、`require-free-tag.sh`（移除旧 `build/` 与 `.github/scripts/`）。
   - `patches/`：统一去掉历史 `npm-` 与 `-015` 后缀，使用语义化命名（如 `dsh-fs-local-link-fallback.patch`、`dsh-session-persistence-jsonl-migration-link-fallback.patch`、`dsh-terminal-bash-default-shell.patch`）。
   - `tests/`：新建轻量化测试套件，单入口 `tests/run.sh`，包含 `static.sh`、`unit.sh`、`patch-matrix.sh`、`check-doc-links.py` 与 `probes.sh`（隔离真机行为探针，禁止触碰 `~/.local/opt/dsh-termux` 与旧 `~/.local/opt/dsh-termux-runtime`）。
3. **精简并同步全部 CI 工作流与文档**：
   - `verify.yml` 直接调用 `tests/run.sh`（`static --require-shellcheck`、`unit`、`matrix`、`docs`），消除 YAML 内联脚本与本地脚本重复。
   - 同步更新 `patch-check.yml`、`candidate-artifact.yml`、`release.yml`、`pre-release.yml`、`.gitignore`、`README.md`、`README.zh-CN.md`、`CONTRIBUTING.md` 与 `PATCHES.md`。

## Alternatives considered

1. **保留外层目录 `~/.local/opt/dsh-termux-runtime/` 并为 v1.x `dsh update --self` 提供在线自动迁移**：
   - 未采用。需要长期维护双路径兼容层（`work/` vs `app/`、`scripts/update-dsh.sh` vs `scripts/update.sh`），增加复杂度；本次已升至新架构与 `0.2.x` 支持下限，采用干净切换并由 `install.sh` 提示清理旧目录更清晰可靠。
2. **仅在原 `scripts/`、`build/` 目录下改文件名，不新增 `lib/` 与 `packaging/`**：
   - 未采用。公共库与入口脚本、打包工具与测试脚本依然混杂，无法清晰映射到运行时目录结构。

## Consequences

- **直接收益**：仓库结构与安装后运行时布局一一对应、职责一目了然；测试代码从约 1.2 万行收敛为 5 个轻量化脚本，`tests/run.sh` 同时服务本地验证与 `verify.yml` CI；新增 `tests/run.sh probe` 支持在完全隔离环境中对真实打完补丁的 `dsh` 树执行端到端行为探针。
- **约束与影响**：存量 v1.x 用户升级至该布局时需通过一行安装脚本重装（`~/.dsh` 会话与配置不受影响）；旧目录 `~/.local/opt/dsh-termux-runtime` 会在安装完成时提示用户按需删除。
