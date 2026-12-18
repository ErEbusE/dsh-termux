# Agent Note: 移除 wire-launcher.sh 自动启动 dsh web 修复 setup.sh -y 阻塞

Status: implemented

## Problem

`scripts/wire-launcher.sh` 末尾残留了历史上交互脚本时代的 `if ask_yes_no "Start dsh web now on ${HOST}:${PORT}?"; then cd "$APP_DIR"; exec "$WRAPPER" web ...; fi` 逻辑，导致三个层面的违约与缺陷：

1. **破坏 `-y` 非交互安装终止契约**：`bash scripts/setup.sh -y`（导出 `DSH_ASSUME_YES=1`）会触发该处默认 `yes`，直接 `exec` 进入前台长驻服务 `dsh web` 阻塞终端；`setup.sh -y && ...` 无法继续执行，用户按 `Ctrl+C` 退出时以 `130` 非零返回码中止 `setup.sh`，导致 `setup.sh` 自身的 `==> Install complete.` 收尾提示沦为不可达死代码。
2. **违背仓库统一的“安装 ≠ 启动服务”边界**：`packaging/install.sh`、`scripts/update.sh` 与 `scripts/staging.sh` 均只负责安装/更新并正常以 `0` 退出，绝不代为启动 `dsh web`。
3. **运行上下文不合理**：自动启动前执行了 `cd "$APP_DIR"`（内部运行时目录 `~/.local/opt/dsh-termux/app`），且 `setup.sh` 端侧 `npm install` 耗时较长，Android 用户等待期间切至后台会导致 Android 10+ 丢弃浏览器 Intent 跳转。

## Decision

1. **移除自动启动逻辑**：删除 `scripts/wire-launcher.sh` 末尾的 `Start dsh web now?` 启动区块以及随之无用的 `PORT` / `HOST` 变量，使其回归单一职责——配置 glibc ELF、写入 `bin/dsh` 与 `bin/dsh-open`、创建软链接并写入 Shell `PATH` 条件保护块，然后以 `0` 退出交由 `scripts/setup.sh` 打印安装完成提示。
2. **补充离线回归测试**：在 `tests/unit.sh` 新增 Section 10b，使用遇调用即以 `exit 99` 失败的 mock `node` 在 `DSH_ASSUME_YES=1` 下执行 `scripts/wire-launcher.sh`，验证其正常退出 `0`、绝不调用 `node`/`dsh web`，且正确生成包装器、软链接与 `.bashrc` 条件 `PATH` 块。
3. **同步精修文档与发版说明**：同步更新 `README.md`、`README.en.md`（修正 `PATH` 与 `dsh update check` 表述、补齐前置条件与更新边界、保持双语精炼自明）与 `RELEASE_NOTES.md`。

## Alternatives considered

1. **仅在交互且非 `-y` 时以 `y/N` 询问启动（并修复 `ask_yes_no` 在 `default=no` 时误打印 `[auto-yes]`）**：虽可解决 `-y` 阻塞，但仍保留“安装脚本内以 `$APP_DIR` 为工作目录 `exec` 长驻服务”的职责混杂，与 `packaging/install.sh`、`scripts/staging.sh`、`scripts/update.sh` 行为不统一，因此否决。
2. **不改脚本，仅在 README 说明 `setup.sh -y` 会自动启动 `dsh web`**：掩盖了 `setup.sh` 收尾提示不可达与 `-y` 无法组合脚本的真实 Bug，违背安装器基本契约，因此否决。

## Consequences

- **直接收益**：`bash scripts/setup.sh -y` 与 `bash scripts/wire-launcher.sh` 均稳定收敛退出 `0`；`setup.sh` 的完成提示恢复可达；Option A 与 Option B 彻底统一为“安装完成由用户按需启动 `dsh web` 或 CLI”。
- **兼容性影响**：独立运行 `scripts/wire-launcher.sh` 的开发者不再看到“是否立即启动 `dsh web`”询问，需自行执行 `dsh web`，但脚本最后已明确提示常用启动命令，行为更可预期。
