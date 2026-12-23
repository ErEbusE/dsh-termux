# Agent Note: 修正 `dsh` 启动器 `glibc/bin` 的 `PATH` 顺序并注入 Android 时区 `$TZ`

Status: implemented

## Problem

在 `dsh web` 中，无论是 Agent 直接执行 `date` 还是用户在侧边栏终端中执行 `date`，均输出 UTC 时间，而在 Termux 原生终端中显示 `CST`（`Asia/Shanghai`）。排查确认并非上游 `dsh` 刻意设计，而是两层 Termux/glibc 环境叠加导致的适配问题：

1. `write_dsh_wrapper()`（`lib/common.sh`）沿袭 `grun` 习惯将 `/data/data/com.termux/files/usr/glibc/bin` **前置**在 `PATH` 首位，导致子进程执行的是 glibc 版 `date`（以及 glibc 版 `bash`）。而 Termux `glibc` 环境未安装 `/usr/glibc/etc/localtime` 与 `/usr/glibc/share/zoneinfo`，即使传入 `TZ=Asia/Shanghai`，glibc `date` 仍退化为 `UTC`。
2. glibc Node.js 在 `$TZ` 未设置时不会读取 Android 系统属性 `persist.sys.timezone`，`Intl.DateTimeFormat().resolvedOptions().timeZone` 返回 `'UTC'`（`getTimezoneOffset() === 0`），导致 Node 侧 `Date`/`Intl` 及定时任务调度也偏移 8 小时。

## Decision

1. **调整 `PATH` 顺序（`lib/common.sh`）**：
   - 将 `write_dsh_wrapper()` 与 `run_glibc_node()` 中的 `glibc/bin` 从前置（`glibc/bin:$PATH`）改为**追加**（`$PATH:glibc/bin`），保留 glibc 专属工具兜底可用，同时让 `date`、`bash` 等日常命令优先命中 Termux bionic 版本。`node` 与 `dsoffice` 已通过 `patchelf --set-interpreter` 直接加载 glibc 库，不依赖 `glibc/bin` 前置。
2. **传播 Android 系统时区到 `$TZ`（`lib/common.sh`）**：
   - 在 `write_dsh_wrapper()` 生成的启动脚本中，仅当 `$TZ` 未设置时调用 `getprop persist.sys.timezone`（回退 `/system/bin/getprop`），剥离尾部 `\r` 后非空即 `export TZ="$_dsh_tz"`（外部显式传入 `$TZ` 始终优先）。
   - 实测在 `TZ=Asia/Shanghai` 且 `PATH` 后置 `glibc/bin` 时：bionic `date` 输出 `CST`，glibc Node 内置 ICU 正确解析为 `Asia/Shanghai`（`GMT+0800`），`dsoffice` 正常执行。
3. **补充单元测试与文档**：
   - 在 `tests/unit.sh` 第 1 节新增断言：`wrapper` 必须追加而非前置 `glibc/bin`，并通过桩 `getprop` 验证 `$TZ` 自动注入与已有 `$TZ` 保留。
   - 更新 `PATCHES.md` 总览表与 Part II 说明。

## Alternatives considered

- **在 glibc 目录安装或软链 `tzdata`**：未采用。会额外引入安装包与维护成本，且用户改变手机系统时区时仍需额外同步逻辑；Termux bionic 工具与 Node.js 自带 ICU 已完整支持 IANA 时区。
- **使用 POSIX 格式 `TZ=CST-8`**：未采用。虽然 glibc `date` 可识别 `CST-8`，但 Node.js 的 `Intl.DateTimeFormat().resolvedOptions().timeZone` 会返回 `undefined`（显示 `GMT+08:00`），且无法正确表达带夏令时的地区。

## Consequences

- **收益**：`dsh web` 中的 Agent shell、侧边栏终端 `date` 与 glibc Node.js `Date`/`Intl`/定时任务全部自动对齐手机系统时区，无需安装额外 `tzdata`，且不破坏既有显式 `$TZ` 设置。
- **权衡与发布节奏**：按用户要求，本次仅推送到 `main` 分支并通过 `verify.yml` 验证，不提升 `VERSION`、不更新 `RELEASE_NOTES.md`、不触发新 Release（待后续版本一并发布；已有用户若需提前生效可重跑安装或等待下次发版更新）。
