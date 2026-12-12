# Agent Note: 适配 dsh 0.3.0-rc.1、补全 next 测试矩阵并修复 ShellCheck 0.12 告警

Status: implemented

## Problem

1. 上游 `@deepseek-ai/dsh` 发布至 `0.3.0-rc.1`（发布在 npm `next` dist-tag，而 `latest` 仍为 `0.2.2-rc.5`、`alpha` 仍为 `0.3.0-alpha.1`），仓库发版基线文件 `DSH_VERSION` 与 `RELEASE_NOTES.md` 仍停留在 `0.3.0-alpha.1`。
2. `tests/patch-matrix.sh` 仅拉取 `latest` 与 `alpha` 两个 dist-tag，导致 `bash tests/run.sh matrix` 与 CI `verify.yml` 漏测发布在 `next` 通道上的 `0.3.0-rc.1`。
3. Termux 本机 ShellCheck 升级至 `0.12.0` 后，新增的 `SC2336`（`cp -r` 行为未定义，建议 `cp -R`）与 `SC2337`（`pipefail` 下管道 `grep -q` 存在 SIGPIPE 竞态）规则导致 7 个脚本共出现 8 处 warning，`bash tests/run.sh static --require-shellcheck` 在本机失败。

## Decision

1. **上游源码审计与补丁基线确认**：
   - 核查上游 `dsh-v0.3.0-alpha.1..dsh-v0.3.0-rc.1`（20 个提交）：19 个补丁对应子包中仅 `packages/experimental/liveshare/src/endpoint-classification.ts` 新增 1 行；`vendor/*` 仅 bump 版本号；`engines.node`（`^24.22.3 || >=26.13.1`）、内置原生二进制（`dsoffice`、`landlock-run`、`rg`、`node-pty`）及 CLI 子命令无变化；`@deepseek-ai/dsh` 依赖闭包内未引入新的 `link()`/`linkSync()`、`SameSite=Strict`、`/bin/bash` 或 `/tmp` 风险点。因此无需新增或修改 `patches/*.patch`。
2. **更新发版基线与发布说明**：
   - 将根目录 `DSH_VERSION` 切换为 `@deepseek-ai/dsh@0.3.0-rc.1`（保留 `VERSION` 为 `2.0.2`，由后续发版单独 bump）。
   - 更新 `RELEASE_NOTES.md`，说明内置 `0.3.0-rc.1`、保留 `0.2.x → 0.3.0-rc.1` 的 `agent-loop` `config.agents` 迁移提示，并补充 `0.3.0-alpha.1 → 0.3.0-rc.1` 上游移除实验性 bundle `@deepseek-ai/dsh-client-ui-rewind` 的清理指引。
3. **补全补丁矩阵对 `next` 通道的覆盖**：
   - 在 `tests/patch-matrix.sh` 中将默认遍历的 npm dist-tag 扩展为 `for t in latest next alpha;`（利用脚本已有版本去重逻辑，当 `next` 与 `latest` 一致时不增加重复下载），并同步更新 `tests/patch-matrix.sh`、`tests/run.sh` 注释及 `CONTRIBUTING.md`。
4. **修复 ShellCheck 0.12.0 告警**：
   - 将 `packaging/build-patchset.sh`、`packaging/package-runtime.sh`、`scripts/setup.sh`、`scripts/staging.sh`、`scripts/update.sh`（2 处）中的 `cp -r` 统一改为 POSIX `cp -R`（消除 6 处 `SC2336`）。
   - 在 `packaging/require-free-tag.sh` 中先捕获 `git ls-remote` 输出再以 `[ -n "$existing" ]` 判断，在 `tests/static.sh` 中先提取 `lib/common.sh` 非注释行再以 here-string 传给 `grep -qF`（消除 2 处 `SC2337`）。
5. **实测验证**：
   - `bash tests/run.sh all --require-shellcheck` 全绿：`static`（ShellCheck 0.12.0 19 脚本 0 warning）、`unit`（含 `DSH_VERSION=@deepseek-ai/dsh@0.3.0-rc.1`）、`matrix`（`0.2.2-rc.5` `npm-latest`、`0.3.0-rc.1` `npm-next`、`0.3.0-alpha.1` `npm-alpha` 共 3 个版本 × 19 项补丁均 apply + markers + 幂等重打 + reverse 通过）、`docs` 全部通过。
   - 在隔离环境执行 `bash scripts/staging.sh install -v 0.3.0-rc.1 -y` 并运行 `bash tests/run.sh probe ~/.local/opt/dsh-termux-staging/app ~/.local/opt/dsh-termux-staging/node/bin/node`，全部 11 项真机行为探针通过（含 16 项适用补丁落盘校验、`dsoffice` 直执、Landlock `$TMPDIR` + `HISTFILE`、附件 0311 祖先目录保存、`node-pty`、以及 `dsh web` 跨站导航 200 + `SameSite=Lax` 与跨站 CORS 403 拦截）。

## Alternatives considered

- **在 `lib/common.sh` / `scripts/update.sh` 新增 `@deepseek-ai/dsh-client-ui-rewind` 移除的只读配置检测**：与 `agent-loop` 的 `agents: []`（旧版设置页自动写入、波及几乎所有 `0.2.x` 用户且导致启动直接失败）不同，`dsh-client-ui-rewind` 仅在短暂存在的 `0.3.0-alpha.1` 中作为手动 `dsh plugin add` 启用的实验包提供，未安装用户完全不受影响；维护额外运行时探测代码收益过低，因此改由 `RELEASE_NOTES.md` 提供明确升级指引。
- **在 `tests/patch-matrix.sh` 中用 `next` 替换 `alpha`**：`alpha` 通道仍可能承载领先于 `next` 的实验版本，保留 `latest next alpha` 并依赖现有版本去重逻辑可同时覆盖全部三个官方 npm 通道且避免重复拉取。
- **忽略 ShellCheck `0.12.0` 的 `SC2336`/`SC2337` 告警（加 `# shellcheck disable`）**：`cp -R` 为标准 POSIX 写法，消除 `pipefail` 管道 `grep -q` 竞态本身也能防止真实 SIGPIPE 误判，直接修复比局部屏蔽更干净。

## Consequences

- `patch-check.yml`、`candidate-artifact.yml`、`release.yml` 与 `packaging/build-runtime.sh` 默认解析至 `@deepseek-ai/dsh@0.3.0-rc.1`；待发版时仅需单独提交 `VERSION` bump 并快进推送 `release` 分支即可。
- 本地与 CI `verify.yml` 的 `matrix` 任务持续覆盖 `latest`、`next`、`alpha` 三通道，在未来 RC 发布时可第一时间捕获补丁漂移。
- 全部 19 个跟踪脚本在 ShellCheck `0.12.0` 下无告警，Termux 本机与 GitHub Actions 环境测试结果保持一致。
