# Agent Note: 重构发版流程、Tag 规范、update/install 脚本与全套用户文档

Status: implemented

## Problem

1. **Tag 命名与 Release 文案不佳**：
   - 旧 Tag `dsh-<dsh版本>-<VERSION>` 主次倒置、含多重 `-` 歧义、无法按项目版本排序，且导致 `update.sh` 在用户切换 `alpha` 通道时每次误判补丁集落后。
   - `release.yml` 与 `pre-release.yml` 均内联了 60 行重复说明书式固定文案，难以快速阅读，且 `push` 到 `release` 分支缺少由维护者或 Agent 插入多行 Markdown Release Notes 的机制；`pre-release.yml` 还重复实现了 70 行打包逻辑。
2. **`scripts/update.sh` 语义混乱且冗长（~700 行）**：
   - `--self` / `--patch-set` / `--force` 参数语义耦合，存在多层环境变量哨兵与递归 exec 剥参逻辑；保留大量 pre-1.2.1 兼容死分支；用 `sed`/`tr` 拆 npm 人类文本；菜单选完后二次确认；未校验本地 Node 版本。
3. **`packaging/install.sh` 存在静默劫持暗坑与冗余代码**：
   - 未传 `-p` 时静默优先解包当前目录残留的 `*-runtime.tar.gz`，覆盖 `DSH_RELEASE`；缺少 `-r/--release` 参数与安装后自检；残留 pre-1.2.0 tag 反推死分支。
4. **文档冗长且默认入口为英文**：
   - `README.md`、`CONTRIBUTING.md`、`PATCHES.md`（约 800 行）充斥 0.1.x 历史考古，不够简洁易读，且默认 README 为英文。

## Decision

1. **统一采用纯 SemVer Tag 与 `RELEASE_NOTES.md`**：
   - `release.yml`：Tag 改为 `v<VERSION>`，Release 标题为 `v<VERSION> (dsh <dsh版本>)`；`pre-release.yml`：Tag 改为 `v<VERSION>-pre.<sha7>`，标题为 `v<VERSION>-pre.<sha7> (dsh <ver> source)`。
   - 新增仓库根 `RELEASE_NOTES.md`，CI 自动剥离注释并嵌入 Release 顶部（`workflow_dispatch` 的 `notes` 参数可覆盖），配合精简构建信息表与 2 行安装/更新命令，方便维护者与 Agent 共同撰写高质量发版说明。
   - 扩展 `packaging/package-runtime.sh` 支持 `--no-patchset` 与 `--hard-dereference` 硬链接守卫，`pre-release.yml` 全面复用之。
2. **重写 `scripts/update.sh`（正交子命令，~340 行）**：
   - 拆分为清晰的 `dsh update`（默认更新 `dsh`，按 `v<VERSION>` 比对 `releases/latest`、JSON 解析 npm `dist-tags`、单步菜单、校验 Node 版本与支持下限、自动跑 `configure_glibc_app_binaries`）、`dsh update patches [--from PATH] [--force]`（替代 `--self`）与 `dsh update check`（只读查看版本）。
   - 删除所有 pre-1.2.1 历史兼容分支与 `dsh-<dsh>-<VERSION>` 误判比对。
3. **重写 `packaging/install.sh`**：
   - 移除 `$PWD/*-runtime.tar.gz` 静默劫持，仅显式 `-p` 使用本地包；新增 `-r/--release <tag>`；前置校验 `arm64`/`grun`/`patchelf`/`tar`；结尾执行 `bin/dsh --version` 自检并输出实装版本摘要。
4. **全面重写用户与贡献者文档**：
   - 将默认 `README.md` 改为简体中文，新建 `README.en.md` 并移除旧 `README.zh-CN.md`。
   - 精简重写 `CONTRIBUTING.md` 与 `PATCHES.md`，剔除过时历史编年史，聚焦当前生效的 14 条补丁、环境修复、测试与 `release` 分支发版流程。
5. **同步更新 `tests/static.sh` 与 `tests/unit.sh`**，守卫新 `update.sh` 帮助契约与 `install.sh` 禁止静默劫持规则。

## Alternatives considered

1. **保留 `dsh-<dsh>-<VERSION>` 或 `v<VERSION>_dsh-<dsh>` 复合 Tag**：
   - 未采用。复合 Tag 仍会让 `update.sh` 承担字符串剥离负担且不如 `v<VERSION>` 简洁直观；内置 `dsh` 版本放在 Release 标题与表格中已足够醒目。
2. **用 `docs/releases/v<VERSION>.md` 逐版本归档说明文件**：
   - 未采用。GitHub Release 页面本身就是按版本归档的权威载体，单文件 `RELEASE_NOTES.md` 对维护者和 Agent 编辑更直接、零冗余目录。

## Consequences

- **直接收益**：发版流程、Tag、更新器、安装器与全套文档在语义和体验上彻底统一精简；Agent 发版时可直接编辑 `RELEASE_NOTES.md` 生成清晰美观的 Release 正文；`dsh update` 彻底消除 `alpha` 通道误刷新，并支持只读 `check` 与语义化的 `patches` 子命令。
- **约束**：不保留对 pre-1.2.x 旧运行时的在线兼容路径，存量旧布局用户统一通过一行 `install.sh` 重装迁移（`~/.dsh` 数据不受影响）。
