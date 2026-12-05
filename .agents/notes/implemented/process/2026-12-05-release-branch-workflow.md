# Agent Note: 引入独立 release 分支发版并与 VERSION 语义职责解耦

Status: implemented

## Problem

此前 `.github/workflows/release.yml` 监听 `push` 到 `main` 分支，并通过「比对 `VERSION` 文件是否变化」来阻止普通合入 `main` 时误发版。这种设计将「发版时机控制」与「项目语义版本号」耦合在同一文件上，导致每次 push `main` 都要空跑一次 `release.yml` 门控步骤，且维护者无法在 `main` 上自由迭代多次后再统一决定发版时机。

## Decision

1. **发版触发迁移至专用 `release` 分支**：
   - 将 `.github/workflows/release.yml` 的 `on.push.branches` 从 `[main]` 改为 `[release]`（同时保留 `workflow_dispatch` 手动触发）。
   - `main` 作为纯粹的开发集成分支，合入与推送绝不触发发布。
2. **保留 `VERSION` 作为纯 SemVer 标识，移除冗余门控**：
   - 删除 `release.yml` 中因监听 `main` 而存在的 `Skip release when nothing changed`（`VERSION`-unchanged 跳过）逻辑；推送至 `release` 分支即明确表示发版意图。
   - 保留构建前的 `Pre-resolve dsh version & reject existing tag` 步骤与 `packaging/require-free-tag.sh` 守卫：若同 `dsh` 版本下忘记 bump `VERSION`，在秒级内提前拒绝，避免浪费约 15 分钟构建。
   - 保留 `VERSION` 文件用于表达项目 SemVer（`dsh-<dsh版本>-<VERSION>`）以及 `scripts/update.sh` / `dsh update --self` 的补丁集新鲜度比对，确保 Release 安装与本地 `scripts/setup.sh` 安装身份一致。
3. **同步更新 `CONTRIBUTING.md`** 中 CI 触发条件与发版规范说明。

## Alternatives considered

1. **彻底移除 `VERSION` 文件，改为按 `dsh-<dsh版本>-g<sha7>` 自动打标并在构建期写入 `RELEASE`**：
   - 未采用。失去对用户的 SemVer 语义传达（难以从 SHA 区分 `2.0.0` 破坏性重构与 `2.0.1` 小修复），且本地源码安装与 Release 安装需要额外分叉处理。
2. **继续由 `main` 分支 + `VERSION` 变化门控触发发版**：
   - 未采用。每次向 `main` 推送都会产生冗余的 `release` workflow 跳过记录，无法做到开发集成与发布节奏分离。

## Consequences

- **直接收益**：`main` 与 `release` 职责彻底分离，`release.yml` 逻辑大幅精简；只有推送/快进到 `release` 分支（或手动触发）才会构建发布。
- **操作纪律**：合并到 `main` 不会发版；准备发版时再确认 `VERSION` 并更新推送 `release` 分支。
