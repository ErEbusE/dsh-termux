# Agent Note: 隔离发布工作流的构建与发布权限并消除输入直接插值

Status: implemented

## Problem

1. `.github/workflows/release.yml` 与 `.github/workflows/pre-release.yml` 的 `build` job 同时拥有 `permissions: contents: write` 和 job 级 `GH_TOKEN: ${{ secrets.GITHUB_TOKEN }}`，而同一 job 随后会运行 `npm install`、`pnpm install --frozen-lockfile`（会执行上游依赖 lifecycle 脚本）、`dsh --version` 及行为探针。一旦上游依赖被投毒，第三方代码可以直接读取具写权限的 Token。
2. 两个工作流的 `actions/checkout@v7` 未设置 `persist-credentials: false`，Git 凭据残留在工作区 `.git/config` 中。
3. `.github/workflows/candidate-artifact.yml` 的 `Write candidate evidence` 步骤将 `${{ steps.resolve.outputs.dsh_spec }}` 等表达式直接拼进双引号 bash 字符串，与 `release.yml` 统一经 `env:` 传递的做法不一致。

## Decision

1. 将 `.github/workflows/release.yml` 拆分为 `build` 与 `publish` 两个 job：
   - `build` 继承顶层 `permissions: contents: read`，移除 job 级 `GH_TOKEN`，为 `actions/checkout@v7` 显式设置 `persist-credentials: false`，完成后通过 `actions/upload-artifact@v7` 上传短期（`retention-days: 1`）`release-payload-${{ github.run_id }}`。
   - `publish` 仅在 `ubuntu-latest` 上申请 `permissions: contents: write`，通过 `actions/download-artifact@v8` 下载构建产物后执行 `softprops/action-gh-release@v3`、仅在 `Sync release branch` 步骤按需注入 `GH_TOKEN`，并输出校验摘要。
2. 将 `.github/workflows/pre-release.yml` 同样拆分为 `build` 与 `publish` 两个 job：
   - `build` 移除 `contents: write` 与 job 级 `GH_TOKEN`，两个 `actions/checkout@v7`（主仓库与上游源码）均设置 `persist-credentials: false`。
   - 仅在 `pnpm install` 之前运行的 `Resolve upstream ref` 与 `Check release gate` 两个只读 API 步骤上按步骤注入 `GH_TOKEN`。
   - `publish` 下载 `prerelease-payload-${{ github.run_id }}` 后，仅在 `Move existing pre-release tag (force)` 步骤按需注入 `GH_TOKEN`，再调用 `softprops/action-gh-release@v3` 发布预发布版本并输出摘要。
3. 将 `.github/workflows/candidate-artifact.yml` 中 `Write candidate evidence` 的所有表达式输出改为通过步骤 `env:` 注入，再在 bash 中引用环境变量。
4. 继续保留 `@v7` / `@v8` / `@v3` 主版本标签，暂不替换为 40 位 commit SHA。

```mermaid
flowchart LR
  subgraph B["build job (contents: read)"]
    C["checkout (persist-credentials: false)"] --> T["install / build / probe"]
    T --> U["upload-artifact (1 day)"]
  end
  subgraph P["publish job (contents: write)"]
    D["download-artifact@v8"] --> R["action-gh-release / step-scoped GH_TOKEN"]
  end
  U --> D
```

## Alternatives considered

- **仅把 `GH_TOKEN` 从 job 级挪到发布步骤，不拆 job**：仍保留 `contents: write` 在 `build` job 上，如果后续引入读环境变量或动作元数据/工作区凭据泄露仍具写权限，隔离不够彻底。
- **同时将所有第三方 Action 固定到 40 位 commit SHA**：维护更新成本较高且本次未要求升级依赖治理方式，按确认保留主版本标签。

## Consequences

- 上游 `npm install`、`pnpm install` 及探针运行时不再拥有写仓库或发版权限，也没有持久化的 `.git` 凭据与可写 `GH_TOKEN`。
- `publish` 阶段运行在轻量 `ubuntu-latest` 上且不执行任何第三方包代码。
- 每次正式/预发布构建会多一次 1 天保留期的临时 artifact 传输（耗时仅增加数秒）。
- 后续若需继续收敛供应链风险，可在单独流程中接入 Action commit SHA 固定与 Renovate/Dependabot。
