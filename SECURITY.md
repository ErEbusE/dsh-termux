# Security Policy / 安全策略

## Supported Versions / 支持版本

仅针对最新发布的 `dsh-termux` 版本提供修复；建议通过 `dsh update` 或重新运行最新安装脚本保持更新。

Fixes are provided for the latest released version of `dsh-termux` only.

| Version / 版本 | Supported / 是否支持 |
| --- | --- |
| Latest release (`3.x`) | :white_check_mark: Yes |
| `< 3.0` | :x: No |

## Reporting an Issue / 问题报告方式

本项目为 Termux 本地封装与补丁适配工具。如果你在使用过程中发现潜在的安全隐患或异常行为（如安装/更新脚本、校验逻辑、Android Intent / `dsh-open` 行为问题等），请直接提交一个 [GitHub Issue](https://github.com/ErEbusE/dsh-termux/issues/new) 说明情况。

If you encounter a potential security issue or unexpected behavior in `dsh-termux` (such as installer/updater scripts, verification logic, or Android Intent / `dsh-open` handling), please open a [GitHub Issue](https://github.com/ErEbusE/dsh-termux/issues/new).

提交时请尽量附带：
- 受影响的 `dsh-termux` / `dsh` / `Node.js` / Termux 版本（可通过 `dsh update check` 获取）
- 复现步骤与预期/实际行为
- 脱敏后的相关日志与（可选）修复建议

## Scope / 责任边界

- **本项目范围**：`dsh-termux` 仓库中的安装器、更新器、校验逻辑、包装脚本与 Android 适配补丁。
- **上游项目**：若安全问题属于 [DeepSeek Harness (`dsh`)](https://github.com/deepseek-ai/deepseek-harness)、[Termux](https://github.com/termux/termux-app) 或 [Node.js](https://nodejs.org/en/security) 本体，请直接向对应上游项目的安全渠道报告。

## Credential Safety Reminder / 凭据安全提醒

由于 GitHub Issue 为公开内容，提交日志或截图前请务必移除或打码 `~/.dsh/.credentials.yaml`、`.env`、API Key、Token 及代理密码等个人敏感信息。
