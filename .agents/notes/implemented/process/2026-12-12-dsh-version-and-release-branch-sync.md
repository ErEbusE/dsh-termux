# Agent Note: 引入 `DSH_VERSION` 单一事实源并自动同步 `release` 分支

Status: implemented

## Problem

在发布 `v2.0.2`（需打包 `@deepseek-ai/dsh@0.3.0-alpha.1` 而非 npm `latest` 的 `0.2.2-rc.5`）时，暴露出两处发版流程脱节：

1. **打包目标不在 Git 树中**：`VERSION` 与 `NODE_VERSION` 均由仓库根文件声明，但打包的上游 `dsh` 版本只能依赖 `workflow_dispatch` 手动传参或 GitHub 仓库变量 `vars.DSH_RELEASE_SPEC`（未配置时回退 `@deepseek-ai/dsh@latest`）。导致发非 `latest` 版本时不能直接推送 `release` 分支。
2. **`workflow_dispatch` 发版后 `release` 分支滞后**：通过 `workflow_dispatch` 在 `main` 上发版后，`origin/release` 停留在旧提交；若事后手动补推 `release` 分支到同一已发提交，又会再次触发 `release.yml` 并在 `packaging/require-free-tag.sh` 因 Tag 已存在而报红。

## Decision

采用「`DSH_VERSION` 单一事实源 + `workflow_dispatch` 自动快进 `release` + `push` 同提交已发 Tag 幂等跳过」组合方案：

1. **新增仓库根文件 `DSH_VERSION`**：初始值为 `@deepseek-ai/dsh@0.3.0-alpha.1`，与 `VERSION`、`NODE_VERSION` 并列成为发版构建的 Git 原生声明。
2. **统一解析优先级**：在 `packaging/build-runtime.sh`、`.github/workflows/release.yml`、`.github/workflows/candidate-artifact.yml` 与 `.github/workflows/patch-check.yml` 中统一采用 `手动输入 / 环境变量 → DSH_VERSION 文件 → vars.DSH_RELEASE_SPEC（如有）→ @deepseek-ai/dsh@latest`，并将 `DSH_VERSION` 加入 `candidate-artifact.yml` 与 `patch-check.yml` 的路径触发列表。
3. **`release.yml` 自动同步 `release` 分支**：在 `Create GitHub Release` 之后新增 `Sync release branch (workflow_dispatch)` 步骤，通过 `GITHUB_TOKEN` 调用 GitHub Git Refs API 将 `refs/heads/release` 快进（`force=false`）到本次发布提交；由于使用 `GITHUB_TOKEN`，GitHub Actions 保证不会递归触发 `release.yml`。若目标非快进则打印 `::warning::` 而不使已成功发布的 Release 失败。
4. **`push` 同提交已发 Tag 幂等跳过**：在 `release.yml` 的 `Resolve inputs & guard tag` 步骤中，仅当 `event_name == push` 且远端 `refs/tags/<TAG>`（含 annotated tag 解引用）已精确指向当前 `HEAD` 时置 `skip=true` 并优雅跳过后续步骤；若 Tag 指向其他提交（忘记 bump `VERSION`），仍由 `packaging/require-free-tag.sh` 秒级拦截报错。
5. **测试与文档**：在 `tests/unit.sh` 新增 `DSH_VERSION` 格式与支持下限（`DSH_NPM_SUPPORT_FLOOR`）校验，更新 `CONTRIBUTING.md`。

## Alternatives considered

1. **仅使用 GitHub 仓库变量 `vars.DSH_RELEASE_SPEC`**
   - 否决原因：状态游离在 Git 历史之外，变更无提交审计，且下次切回 `latest` 时容易遗忘导致误打旧通道。
2. **废弃 `release` 分支，改用纯 `workflow_dispatch` 或推 Tag 触发**
   - 否决原因：项目既有文档与维护习惯围绕 `release` 分支建立；引入 `DSH_VERSION` + 自动快进同步即可在保留 `release` 分支语义的同时彻底消除脱节问题。
3. **在 `Sync release branch` 中使用 `git push --force`**
   - 否决原因：若维护者偶发对历史提交手动补发，强推会覆盖更新的 `release` 指针；使用 `force=false` 仅允许快进更安全。

## Consequences

- 每次发版的 `VERSION`、`NODE_VERSION`、`DSH_VERSION` 与 `RELEASE_NOTES.md` 均完整收敛在 Git 树内，推送 `release` 分支即可复现精确目标版本。
- 无论通过推送 `release` 还是 `workflow_dispatch` 发版，`origin/release` 均与最新正式 Release 保持一致，且补推已发提交不再产生红叉。
