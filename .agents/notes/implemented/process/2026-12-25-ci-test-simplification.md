# Agent Note: 收敛 CI/CD 工作流并拆分单元测试套件

Status: implemented

## Problem

从项目规模（单人维护、生产代码约 6.6k 行）、真实运行数据与维护成本审视，原有测试与 CI/CD 体系出现三处明显失衡：

1. **工作流过度碎片化**：`candidate-artifact.yml` 与 `update-release-assets.yml`（共 327 行）占全部 CI 代码约 26%，但近期仅使用过 1 次，且原地 `--clobber` 替换 Release 资产破坏不可变性与 `SHA256SUMS` 一致性。正式发版 `release.yml` 实测仅约 2.2 分钟，已不需要额外的候选包回写链路。
2. **必选门禁受外部网络影响且存在 x86_64 架构失配**：`verify.yml`（`ubuntu-latest`）在必选 job `verify / static` 中同步执行依赖公网 npm 的 `tests/run.sh matrix`，同时缺乏对上游发版的定时巡检；此外 `tests/unit.sh` 第 14d 段直接调用 `packaging/build-runtime.sh` 未 mock `uname`，导致在 `x86_64` runner 上触发架构拒绝、使 `main` CI 失败。
3. **单文件测试巨石与低 ROI 断言**：`tests/unit.sh` 增长至 2,008 行，模块间共享全局夹具无法单跑或并行；同时包含多列宽 TrueColor RGB 像素级 PTY 断言与冗余 `sed | eval` 抽取测试。此外 `tests/check-doc-links.py` 扫描了 `.agents/notes/archived/` 与 `rejected/` 下的历史文档。

## Decision

围绕“最小维护成本换取最高真实故障拦截率”执行收敛重构：

1. **CI/CD 从 6 个工作流收敛至 4 个**：
   - 删除 `.github/workflows/candidate-artifact.yml` 与 `.github/workflows/update-release-assets.yml`。
   - 在 `.github/workflows/release.yml` 增加 `dry_run: boolean` 输入；dry-run 模式下跳过 `require-free-tag.sh` 与 `publish` job，改为上传 14 天构建 Artifact（`dsh-termux-dryrun-<sha>-<run_id>`），并在并发组中区分 `dryrun` 与 `pub`。
   - 将 `tests/run.sh matrix` 从 `.github/workflows/verify.yml` 移至 `.github/workflows/patch-check.yml`，使 `verify / static` 成为纯离线确定性门禁（保留 job 名称以兼容分支保护）。
   - 在 `.github/workflows/patch-check.yml` 中并行运行 `matrix`（`ubuntu-latest`）与 `patches`（`ubuntu-24.04-arm` 探针），增加 `tests/patch-matrix.sh` 路径触发与每日定时巡检（`17 2 * * *`）。

```mermaid
flowchart LR
  subgraph Verify["verify.yml (离线确定性 · ubuntu-latest)"]
    VS["static + 并行 unit + docs"]
  end
  subgraph PatchCheck["patch-check.yml (路径触发 + 每日定时)"]
    PM["matrix (npm latest/next/alpha)"]
    PP["patches (arm64 行为探针)"]
  end
  subgraph Release["release.yml (release 分支 / 手动)"]
    RB["build-and-package"]
    RP["publish (dry_run=false)"]
    RD["dry-run artifact (dry_run=true)"]
    RB --> RP
    RB --> RD
  end
  subgraph PreRelease["pre-release.yml (上游源码预发布)"]
    PR["build + publish / dry-run"]
  end
```

2. **将 `tests/unit.sh` 拆分为 `tests/unit/` 模块并瘦身**：
   - 新增共享夹具 `tests/unit/helpers.sh`（独立 `TMP`、mock `glibc`/`tools`/`uname`、最小 runtime tarball）。
   - 拆分为 4 个独立可执行模块：`tests/unit/common.sh`、`tests/unit/patches.sh`、`tests/unit/install.sh`、`tests/unit/updater.sh`。
   - 在 `tests/unit/install.sh` 调用 `packaging/build-runtime.sh` 检查 floor guard 时注入 `PATH="$M_TOOLS:$PATH"`，修复 `x86_64` runner 上的架构拒绝问题。
   - 删除 `tests/unit/install.sh` 中冗余的 `write_staging_wrapper` `sed | eval` 抽取（已由真实 CLI 路径验证生成的 wrapper）。
   - 将 `tests/unit/updater.sh` 中的多列宽/TrueColor RGB PTY 像素断言精简为 80 列行为级 smoke（校验帮助页标题、关键选项、不泄漏原始 `# ` 注释及未知参数错误提示）。
   - 更新 `tests/run.sh`，默认并行运行全部 4 个单测模块并按固定顺序输出日志，同时支持 `bash tests/run.sh unit <module...>` 定向运行。
   - 保留 `tests/probes.sh` 的 Probe 6 不变，因其直接 `import` 打补丁后的真实上游包。

3. **文档校验与说明同步**：
   - `tests/check-doc-links.py` 的默认扫描排除 `.agents/notes/{archived,rejected,implemented,proposed}/`（保留 `.agents/notes/README.md` 与仓库其余文档；显式传入文件路径时仍可校验）。
   - `tests/static.sh` 改为基于 `git ls-files --cached --others --exclude-standard '*.sh'` 并过滤已删除文件，确保未暂存的新增/删除脚本也能直接通过本地静态检查。
   - 清理 `packaging/package-runtime.sh` 与 `packaging/require-free-tag.sh` 的陈旧注释，并同步更新 `CONTRIBUTING.md`。

## Alternatives considered

- **仅修复 `verify.yml` 红灯或将 `verify.yml` 切换至 `ubuntu-24.04-arm`**：未解决工作流碎片化、外部 npm 阻断 PR 以及单文件测试巨石问题；保留 `ubuntu-latest` 还能持续防止单测隐式依赖本机 `arm64`。
- **仅退役 `update-release-assets.yml` 而保留 `candidate-artifact.yml`**：两者高度耦合，保留单独的 `candidate-artifact.yml` 仍需同步维护重复的构建输入解析与产物打包逻辑，而 `release.yml` 增加 `dry_run` 仅需少量声明即可替代。
- **将 `tests/probes.sh` 中的 Probe 6 改写为脱离上游源码的独立 JS 单测**：会降低对打补丁后真实 `@deepseek-ai/dsh-native-command` 与 `@deepseek-ai/dsh-host-open-in-app` 的保真度，而 `patch-check.yml` 当前总耗时不足 1 分钟，维护收益不抵重写成本。

## Consequences

- **直接收益**：CI 工作流从 6 个减至 4 个，移除 327 行低频 YAML；`verify / static` 恢复纯离线确定性并修复 `x86_64` CI 红灯；上游 npm 兼容问题由每日定时巡检主动暴露；单元测试支持按模块定向执行和默认并行加速。
- **约束与权衡**：不再支持原地 `--clobber` 覆盖已发布 Release 资产；若发布产物需修正，应推进新 patch tag 重新发布（约 2 分钟）。`.agents/notes/{archived,rejected,implemented,proposed}/` 下的历史决策记录不再被默认文档链接检查覆盖，避免快照笔记因文件重命名/删除误伤 CI。
