<!--
发版说明（Release Notes）：
- 推送 `release` 分支或手动触发 `release.yml` 时，CI 会自动剥离本注释块并将正文置于 GitHub Release 顶部。
- `workflow_dispatch` 传入 `notes` 时会优先覆盖本文件。
- 每次发版前由维护者或 Agent 更新本文件即可（仅记录自上一正式版以来的增量变更）。
-->

### 主要变更

- **Node.js 26.x 安全基线提升至 `26.15.1`（CVE-2026-143945）**：
  - 针对 Node.js 26.x `JSON.parse()` V8 严重内存破坏漏洞（CVE-2026-143945，影响 `26.x < 26.15.1`；内置 LTS `24.23.0` 不受影响），将接受的 Node.js 版本范围统一收口为 `lib/common.sh` 中的 `DSH_NODE_VERSION_REQ="^24.22.3 || >=26.15.1"`。
  - 加固非交互与环境变量覆写入口：`scripts/setup.sh`（默认及 `-y` 模式）、`scripts/install-node.sh`（含 `scripts/staging.sh`）与 `packaging/build-runtime.sh` 均前置校验 `DSH_NODE_VERSION` 并规范化前导 `v`；`dsh update check` 对不合规的已安装 Node.js 版本标红提示（`✕` + `unsupported`）。
- **新增 `dsh update node` 原地升级内置 Node.js 二进制**：
  - 支持从官方（或 `DSH_NODE_MIRROR` 镜像）下载 `linux-arm64` `.tar.xz` 并强制校验 `SHASUMS256.txt`，也支持 `--from` 离线包；经 `validate_node_version`、`patchelf` 与冒烟验证后原子替换 `node/`（失败自动回滚，不中断运行中的 `dsh web`）。
  - 默认 `dsh update` 检测到本地 Node.js 不满足最低要求时，会提示先升级 Node.js（`-y` 自动升级）再继续更新 `dsh`；运行时与补丁包同步内置 `NODE_VERSION` 作为默认目标版本单一事实源（向下兼容不含 `NODE_VERSION` 的旧版补丁包）。
- **本地安装收口与文档升级**：
  - 移除 `scripts/wire-launcher.sh` 末尾自动启动 `dsh web` 的逻辑，修复 `bash scripts/setup.sh -y` 在安装结束前阻塞并跳过完成提示的问题（与 Release 安装器统一“安装不代启服务”边界）。
  - 精修中英文 `README`，新增亮/暗双主题矢量 Logo、基于真实 TrueColor PTY 输出的 CSS 轻动效终端演示 SVG（`assets/generate.py`）与精简项目徽章，并同步修正维护文档。
- 内置 `@deepseek-ai/dsh` 维持 `0.3.0-rc.4`。

### 升级注意

- **Node.js `26.x < 26.15.1` 用户**：受 CVE-2026-143945 影响，请执行 `dsh update node -y`（或 `-v 26.15.1`）升级后重启正在运行的 `dsh web`；使用内置 LTS `24.23.0` 的用户不受影响。
- **`0.3.0-rc.2` → `0.3.0-rc.4`**：上游自 `0.3.0-rc.3` 起调整内置 `chat` 预设为仅开放 `web_search` / `web_fetch` 并省略常规工作目录提示（若需文件或终端等完整工具，请使用标准模式新建会话；自定义 `preset-chat.config.plugins` 的 profile 仍沿用自定义列表）；默认开启的 Computer Use 与 `computer-use` skill 仅限 macOS / Windows，Android / Termux（`linux`）不加载且不受影响；`0.3.0-rc.4` 无额外破坏性变更。
- **`0.2.x` → `0.3.0-rc.4`**：上游自 `0.3.0-rc.2` 起已原生兼容旧版 `cordis.patch.yml` 中残留的 `agent-loop.agents`（含旧设置页写入的 `agents: []`），无需手工编辑配置即可平滑升级启动。
- **`0.3.0-alpha.1` → `0.3.0-rc.4`**：上游自 `0.3.0-rc.1` 起移除了实验性 bundle `@deepseek-ai/dsh-client-ui-rewind`。未安装该插件的用户不受影响；若曾在 `0.3.0-alpha.1` 通过 `dsh plugin --profile <name> add @deepseek-ai/dsh-client-ui-rewind` 启用过它，升级后请执行 `dsh plugin --profile <name> remove @deepseek-ai/dsh-client-ui-rewind`，并清理 `cordis.patch.yml` 中的 `id: rewind` / `@deepseek-ai/dsh-client-ui-rewind` 条目及 `compatibility.json` 中对应项（已生成的 `origin: 'rewind'` 历史会话仍可正常读取）。
