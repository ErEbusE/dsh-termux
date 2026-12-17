# dsh-termux

在 Android Termux 上**免 root** 运行 [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness)（`dsh`）。

**中文** | [English](README.en.md)

基于 Termux 的 `glibc` 运行时直接运行官方 Linux `arm64` Node.js，完整复用 npm 预编译原生模块（无需在手机端编译），仅通过少量精准补丁适配 Android 特有限制（详见 [PATCHES.md](PATCHES.md)）。

## 快速安装

> 仅支持 **arm64** Android 设备。

### 1. 安装 Termux glibc 依赖（仅首次）

```sh
pkg install glibc-repo
pkg install glibc glibc-runner
```

### 2. 安装 dsh-termux

**方式 A：从 GitHub Release 一键安装（推荐）**

```sh
curl -fsSL https://github.com/ErEbusE/dsh-termux/releases/latest/download/install.sh | bash
```

> 安装指定版本：`curl -fsSL https://github.com/ErEbusE/dsh-termux/releases/download/<tag>/install.sh | bash -s -- -r <tag>`（也支持 `--no-modify-path` 跳过 Shell RC 写入，`-y` 参数保持兼容）

**方式 B：克隆仓库本地安装**

```sh
git clone https://github.com/ErEbusE/dsh-termux.git
cd dsh-termux
bash scripts/setup.sh -y
```

### 3. 启动验证

重开终端（或执行 `exec $SHELL`）后运行：

```sh
dsh --version
dsh web --port 3080
```

> 启动 `dsh web` 时请保持 Termux 处于**前台**，以便自动拉起手机浏览器（Android 10+ 会静默丢弃后台应用的跳转）。

## 日常更新

安装后自带 `dsh update` 命令，无需克隆仓库：

```sh
dsh update              # 交互选择 npm 版本（同步自动刷新补丁集）
dsh update -y           # 直接更新到 npm latest
dsh update -t alpha -y  # 切换到 npm alpha 通道
dsh update -v 0.2.2-rc.5 -y  # 安装指定版本
dsh update patches      # 仅刷新并重打补丁集（不下载 npm 包）
dsh update check        # 查看本地与远程版本状态（只读）
```

| 命令 / 参数 | 说明 |
|---|---|
| `dsh update` | 检查并刷新补丁集，再从 npm 更新 `@deepseek-ai/dsh` |
| `dsh update patches` | 从最新 Release 刷新 `lib/`、`scripts/update.sh` 与 `patches/` 并重打补丁 |
| `dsh update check` | 只读查看 `dsh-termux`、`Node.js`、`dsh` 的本地与远程版本 |
| `-t, --tag TAG` | 安装指定 npm dist-tag（如 `latest`、`next`、`alpha`） |
| `-v, --version VER` | 安装指定精确版本 |
| `-y, --yes` | 自动确认提示 |
| `--from PATH` | 配合 `patches` 使用本地目录或 `.tar.gz` 补丁包（可离线） |
| `--force` | 配合 `patches` 强制重打补丁 |

> `dsh update` 不会自动重启正在运行的 `dsh web`，更新后手动重启即可。

## 安装位置与卸载

安装仅涉及三处，**不会改动 `~/.dsh/` 中的配置与会话数据**：

- `~/.local/opt/dsh-termux/`：自包含运行时（`bin/`、`node/`、`app/`、`lib/`、`scripts/`、`patches/`）
- `~/.local/bin/dsh`：命令软链接
- 当前 Shell 配置文件（`~/.bashrc`、`~/.zshrc`、`~/.config/fish/config.fish` 或 `~/.profile`）：末尾一段带 `# dsh-termux` 标记的条件 `PATH` 判断块（仅当 `~/.local/bin` 不在 `PATH` 中时才追加，避免重复）

卸载命令：

```sh
rm -f ~/.local/bin/dsh
rm -rf ~/.local/opt/dsh-termux
# 如需同时清除 dsh 自身配置与聊天记录，请确认后再执行：
# rm -rf ~/.dsh
```

随后手动删除对应 Shell 配置文件中带 `# dsh-termux` 标记的 `PATH` 判断块即可。

## 常见问题

- **启动 `dsh web` 没自动打开浏览器？**
  请确保启动时 Termux 处于前台，或直接手动打开终端打印的 URL；也可使用 `dsh web --no-open`。
- **更新时报补丁无法应用（version drift）？**
  说明上游新版改动了被补丁的文件，更新器已主动中止以避免运行异常。可提交 [Issue](https://github.com/ErEbusE/dsh-termux/issues)，或参考 [PATCHES.md](PATCHES.md) 再生补丁。
- **网络请求偶发 5~15 秒 DNS 超时或无法走 Android VPN / FakeIP？**
  Termux `glibc` 默认绕过 Android `netd`、直接向 `resolv.conf`（`8.8.8.8`）发裸 UDP 53 查询。推荐安装配套的 [termux-glibc-nss-netd](https://github.com/ErEbusE/termux-glibc-nss-netd)（免 root、无 `LD_PRELOAD`、直连 Android `netd`，原生兼容 VPN FakeIP 与网络切换）：
  ```sh
  curl -fsSL https://github.com/ErEbusE/termux-glibc-nss-netd/releases/latest/download/install.sh | bash
  ```
- **从旧版 `~/.local/opt/dsh-termux-runtime/` 升级？**
  直接使用上方一行安装命令重装到新目录 `~/.local/opt/dsh-termux/` 即可，`~/.dsh/` 会话与配置完全保留；确认无误后执行 `rm -rf ~/.local/opt/dsh-termux-runtime` 清理旧目录。

## 相关文档

- [PATCHES.md](PATCHES.md)：Android 适配原理、补丁清单与再生方式
- [CONTRIBUTING.md](CONTRIBUTING.md)：本地开发、`dsh-staging` 隔离试用、测试与发版指南
- [termux-glibc-nss-netd](https://github.com/ErEbusE/termux-glibc-nss-netd)：推荐搭配的 Termux glibc NSS 模块，将域名解析接入 Android `netd`，修复 VPN FakeIP 与 DNS 超时问题
- [LICENSE](LICENSE)：MIT 协议
