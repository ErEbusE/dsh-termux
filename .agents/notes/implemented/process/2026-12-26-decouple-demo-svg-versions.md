# Agent Note: 解耦 doc-sync 中版本号文件与演示 SVG 的强校验

Status: implemented

## Problem

在 `tests/doc-sync.mjs` 中，`assets.sources` 原本包含 `versions` 哈希（由 `VERSION`、`NODE_VERSION`、`DSH_VERSION` 拼接生成），并规定当 `assets.sources` 任一项变动而 `assets.svgs` 无变动时直接报错，强制要求重新运行 `python3 assets/generate.py` 生成 README 演示 SVG。

实际维护中（例如仅同步上游 `DSH_VERSION` 到 `0.4.0-alpha.2`）暴露出以下问题：

1. **低价值高噪音**：README 演示 SVG 的核心价值是展示终端 UI 风格、交互流程和子命令帮助，演示文本中的具体 `dsh` / `Node.js` 版本号并不构成需要每次同步的信息增量。
2. **附带无关脏 diff**：`assets/generate.py` 捕获真实 PTY 输出，重跑会同时带入随机临时目录 PID（`.new.<pid>`）与秒级耗时抖动（`(1s)` / `(0s)`），污染提交历史。
3. **跨图不一致**：`demo-install.svg` 与 `demo-update.svg` 读取 `DSH_VERSION`，而 `demo-help.svg` 捕获 `scripts/update.sh notes -h` 中的静态示例版本号，导致只改 `DSH_VERSION` 时各图示例版本割裂。

## Decision

1. 从 `tests/doc-sync.mjs` 的 `assets.sources` 中移除 `versions` 键，仅保留真正影响终端视觉与文案的 3 个源：
   - `generatePy`（`assets/generate.py`）
   - `uiEmbed`（`lib/common.sh` 中的 `dsh-ui-embed` 区块）
   - `updateHelp`（`scripts/update.sh` 中的 `# help-begin`/`# help-end` 区块及 `emit_subcmd_help_lines()`）
2. 同步更新 `CONTRIBUTING.md` 发版流程说明，将刷新演示 SVG 的触发条件收敛为“终端 UI 或帮助文案有变”。
3. 保留本次已生成的 `assets/demo-install.svg` 与 `assets/demo-update.svg`，执行 `node tests/doc-sync.mjs --write` 更新 `tests/doc-sync.json` 清单。

## Alternatives considered

1. **保留 `versions` 监控，但仅跟踪 `VERSION`（去掉 `DSH_VERSION` 与 `NODE_VERSION`）**：
   - 未采用。即便是本项目的补丁版发布（如 `v3.2.0 -> v3.2.1`），若未改动终端 UI 或帮助文案，同样不需要重绘演示 SVG。
2. **改为仅在 `doc-sync.mjs` 中将 `versions` 降级为软警告而非失败**：
   - 未采用。CI 日志里的常驻警告容易造成告警疲劳，且 `doc-sync.mjs` 的定位是确定性门禁，不应保留对日常版本同步持续产生噪声的规则。
3. **在 `assets/generate.py` 中硬编码固定示例版本号，不再读取 `VERSION`/`DSH_VERSION`/`NODE_VERSION`**：
   - 暂未采用。保留 `generate.py` 在人工触发刷新时读取当前版本的能力更直观，本次仅先解除 `doc-sync` 门禁的强制绑定，后续若要彻底消除重跑时的 PID/耗时抖动可单独做确定性清理。

## Consequences

- **直接收益**：日常同步 `DSH_VERSION`、`NODE_VERSION` 或发版 bump `VERSION` 时，不再被迫重生成演示 SVG；`tests/run.sh docs` 与 `verify.yml` 仅在 UI 样式、帮助文案或生成器本身变更时要求刷新演示图。
- **兼容性**：保留了对 `CHANGELOG*.md <-> VERSION` 顶部版本一致性的既有强校验，不影响双语文档同步和 `PATCHES.md` 规则检查。
- **验证基线**：通过 `bash tests/run.sh static --require-shellcheck`、`bash tests/run.sh unit` 与 `bash tests/run.sh docs`。
