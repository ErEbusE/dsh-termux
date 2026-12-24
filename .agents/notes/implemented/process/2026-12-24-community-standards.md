# Agent Note: 补齐 GitHub 社区标准文件与协作模板

Status: implemented

## Problem
仓库的 GitHub Community Profile 健康度停留在 57%（4/7），已具备 Description、`README.md`、`CONTRIBUTING.md` 和 `LICENSE`，但缺少 `CODE_OF_CONDUCT.md`、`SECURITY.md`、Issue 模板（`.github/ISSUE_TEMPLATE/`）以及 PR 模板（`.github/PULL_REQUEST_TEMPLATE.md`）。缺少这些文件不仅影响仓库在 `/community` 页面的完整度，也让外部用户反馈问题和贡献者提 PR 时缺乏统一指引（如环境版本收集命令、`dsh-staging` 真机验证及凭据脱敏提醒）。

## Decision
保留实用协作模板并在 `CONTRIBUTING.md` 补充 PR 模板指引，同时移除独立的 `CODE_OF_CONDUCT.md` 与 `SECURITY.md`（不改动 `README.md` / `README.en.md`，也不开启 GitHub 私有漏洞报告在线设置）：

- 新增 `.github/ISSUE_TEMPLATE/config.yml`：保持 `blank_issues_enabled: true`，并配置指向置顶反馈帖 #41、`README` 常见问题与 GitHub Discussions 的 `contact_links`。
- 新增 `.github/ISSUE_TEMPLATE/bug_report.yml` 与 `feature_request.yml`：采用现代 YAML Issue Forms，Bug 表单包含发生阶段下拉框、一键收集环境版本信息（含 `dsh update check`）的必填项、复现步骤、日志截图与敏感信息脱敏勾选确认。
- 新增 `.github/PULL_REQUEST_TEMPLATE.md`：与 `CONTRIBUTING.md` 对齐，覆盖变更摘要、conventional 变更类型、`tests/run.sh` 验证、`dsh-staging` 真机验收、`.agents/notes/` 记录与 `dsh-ui-embed` 同步检查。
- 更新 `CONTRIBUTING.md`：在 `## 提交规范` 下补充指向 `.github/PULL_REQUEST_TEMPLATE.md` 的说明。

## Alternatives considered
- **保留独立的 `CODE_OF_CONDUCT.md` 与 `SECURITY.md`**：已移除。`dsh-termux` 为轻量级个人 Termux 封装项目，不需要单独维护行为准则与安全策略文件（常规问题与安全隐患统一通过 Issue 反馈，凭据脱敏提醒已内置在 Bug 报告表单与置顶反馈帖 #41 中）。
- **在 `SECURITY.md` 中引导使用 GitHub 私有漏洞报告并调用 API 开启**：未采用。`dsh-termux` 无服务端凭据与公网攻击面，直接引导报告者开公开 Issue 流程更轻量、低摩擦。
- **将 `config.yml` 中 `blank_issues_enabled` 设为 `false`**：未采用。保留空白 Issue 入口可避免拦截无法完全归入预定义表单的边缘反馈。
- **使用传统 Markdown Issue 模板而非 YAML Issue Forms**：未采用。YAML 表单支持必填字段校验与结构化下拉选择，能稳定收集 Termux/Android/`dsh-termux`/`dsh`/`Node.js` 版本信息并强制脱敏确认。

## Consequences
- 仓库保留了面向实际协作的 Issue 表单与 PR 模板，与 `tests/run.sh`、`dsh-staging` 和置顶反馈帖 #41 保持一致，减少来回追问版本信息与凭据误传风险。
- 移除了 `CODE_OF_CONDUCT.md` 与 `SECURITY.md`，避免为轻量个人项目维护不必要的治理文档；GitHub `/community` 健康度将相应不含行为准则项。
- 不影响任何运行时代码、补丁逻辑或发布打包产物。
