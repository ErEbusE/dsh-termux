# Agent Note: 新增手动原地替换 Release 资产工作流 update-release-assets.yml

Status: implemented

## Problem

在仅需原地替换已有 GitHub Release 的运行时附件（例如将刚发布的 `v2.0.2` 内置 `@deepseek-ai/dsh` 从 `0.3.0-alpha.1` 升级为 `0.3.0-rc.1`，同时保持 `v2.0.2` Git Tag 不变且不新发版本）时，虽然 `candidate-artifact.yml` 已在 `ubuntu-24.04-arm` 上构建了约 `285 MB` 的验证产物，但在 Termux 移动端经代理把 `285 MB` 下载到本地再上传回 GitHub Releases 存在严重带宽瓶颈（实测约 `33 KB/s`，往返需数小时）。

## Decision

新增仅手动触发（`workflow_dispatch`）的运维工作流 `.github/workflows/update-release-assets.yml`，并同步登记至 `CONTRIBUTING.md`：

1. **严格限定职责与安全边界**：
   - 仅支持 `workflow_dispatch` 手动触发，不挂载任何 `push` / `pull_request` / `schedule` 事件。
   - 接收 `release_tag`、`candidate_run_id` 与可选 `update_title`（默认 `true`），全部通过 `env:` 传入脚本，避免表达式注入。
   - 启动前先校验 `gh release view "$RELEASE_TAG"` 已存在（绝不新建 Release 或创建/移动 Git Tag），并校验 `candidate_run_id` 确为已成功完成的 `candidate-artifact` 运行。
2. **GitHub 机房内高速中转与完整性复验**：
   - 在 `ubuntu-latest` 上通过 `gh run download` 拉取候选产物与证据包，核验 `sha256sum -c checksums.txt`、tarball 内 `@deepseek-ai/dsh` 与 `VERSION` 文本、`dsh-termux-patches.tar.gz` 完整性及 `install.sh` 语法后，执行 `gh release upload ... --clobber` 原地覆盖同名附件，并按需更新 Release 标题。
   - 作业无需检出仓库代码，仅申请 `contents: write` 与 `actions: read` 最小权限。

## Alternatives considered

- **在 Termux 本机下载再上传**：需往返传输约 `570 MB`，受代理与移动网络限速影响耗时数小时，极易中断。
- **在 `release.yml` 中增加覆盖已有 Release 的开关**：会削弱 `release.yml` 通过 `packaging/require-free-tag.sh` 防止误覆盖既有发版的核心安全不变量，且把“构建发版”和“资产原地替换”两种语义耦合在一起。
- **使用一次性临时 workflow 后立即删除**：需要两次无意义的提交/回退噪声，且下次遇到同类小版本原地替换仍需重新编写。

## Consequences

- `release.yml` 继续保持不可覆盖既有 Tag 的强安全约束，不增加复杂度。
- 维护者可在任何时候先通过 `candidate-artifact.yml` 构建并验证候选包，再通过 `update-release-assets.yml` 在约半分钟内完成 GitHub 机房内的原地资产替换，不消耗本机带宽。
- 该工作流只负责替换资产与标题，Release 正文仍由维护者或 `gh release edit --notes-file` 精确控制。
