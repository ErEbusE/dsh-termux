<!--
发版说明（Release Notes）：
- 推送 `release` 分支或手动触发 `release.yml` 时，CI 会自动剥离本注释块并将正文置于 GitHub Release 顶部。
- `workflow_dispatch` 传入 `notes` 时会优先覆盖本文件。
- 每次发版前由维护者或 Agent 更新本文件即可。
-->

### 主要变更

- **帮助文档视觉化与窄屏适配**：`dsh update help` / `-h` 与 `install.sh -h` 在交互终端（TTY）下统一渲染 DeepSeek Harness 风格页眉、分节标题（`▸`）及语法高亮，`< 68` 列手机竖屏自动折行；管道或 `NO_COLOR` 下仍保持纯文本（`update.sh` 严格复用 `# help-begin`..`# help-end` 单一文案源）。
- **错误输出、左轨日志与交互提示统一**：
  - 统一 `ui_err <Label> <Message>` 11 字符标签对齐、`│` 左轨日志回显（剥离底层 `!! ` 前缀并高亮关键错误行）与 `╰` 修复提示。
  - `dsh update` 的版本下限拒绝与旧配置迁移提醒统一接入红/琥珀色左轨块；`npm install` 遇 `EIDLETIMEOUT` / `ETIMEDOUT` / `ECONNRESET` 自动提示 `npm_config_maxsockets=6` 重试方案；修复 `update.sh` 未知参数误返回退出码 `0` 的问题（改为返回 `1`）。
  - `lib/common.sh` 的 `ask_yes_no` 新增可选 `DSH_UI_STYLE=1` 模式，安装器与更新器中的交互 `?` 提示与 `Auto-yes` 行与主界面完全对齐。
- **CI 稳定性修复**：补齐 `tests/unit.sh` 在 `x86_64` CI 运行器上的 `uname -m` mock stub，并补充 TrueColor PTY 帮助与错误路径回归测试。
- 内置 `@deepseek-ai/dsh` 维持 `0.3.0-rc.4`。

### 升级注意

- **`0.3.0-rc.2` → `0.3.0-rc.4`**：上游自 `0.3.0-rc.3` 起调整内置 `chat` 预设为仅开放 `web_search` / `web_fetch` 并省略常规工作目录提示（若需文件或终端等完整工具，请使用标准模式新建会话；自定义 `preset-chat.config.plugins` 的 profile 仍沿用自定义列表）；默认开启的 Computer Use 与 `computer-use` skill 仅限 macOS / Windows，Android / Termux（`linux`）不加载且不受影响；`0.3.0-rc.4` 无额外破坏性变更。
- **`0.2.x` → `0.3.0-rc.4`**：上游自 `0.3.0-rc.2` 起已原生兼容旧版 `cordis.patch.yml` 中残留的 `agent-loop.agents`（含旧设置页写入的 `agents: []`），无需手工编辑配置即可平滑升级启动。
- **`0.3.0-alpha.1` → `0.3.0-rc.4`**：上游自 `0.3.0-rc.1` 起移除了实验性 bundle `@deepseek-ai/dsh-client-ui-rewind`。未安装该插件的用户不受影响；若曾在 `0.3.0-alpha.1` 通过 `dsh plugin --profile <name> add @deepseek-ai/dsh-client-ui-rewind` 启用过它，升级后请执行 `dsh plugin --profile <name> remove @deepseek-ai/dsh-client-ui-rewind`，并清理 `cordis.patch.yml` 中的 `id: rewind` / `@deepseek-ai/dsh-client-ui-rewind` 条目及 `compatibility.json` 中对应项（已生成的 `origin: 'rewind'` 历史会话仍可正常读取）。
