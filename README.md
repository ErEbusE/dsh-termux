<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/logo-dark.svg">
    <source media="(prefers-color-scheme: light)" srcset="assets/logo-light.svg">
    <img alt="dsh-termux" src="assets/logo-dark.svg" width="540">
  </picture>

  <p>在 Android Termux 上<strong>免 root</strong> 运行 <a href="https://github.com/deepseek-ai/deepseek-harness">DeepSeek Harness</a>（<code>dsh</code>）。</p>

  <p>
    <a href="https://github.com/ErEbusE/dsh-termux/releases/latest"><img alt="Latest Release" src="https://img.shields.io/github/v/release/ErEbusE/dsh-termux?style=flat-square&color=3964fe&label=release"></a>
    <a href="https://github.com/ErEbusE/dsh-termux/actions/workflows/verify.yml"><img alt="Verify CI" src="https://img.shields.io/github/actions/workflow/status/ErEbusE/dsh-termux/verify.yml?branch=main&style=flat-square&label=verify"></a>
    <a href="LICENSE"><img alt="MIT License" src="https://img.shields.io/github/license/ErEbusE/dsh-termux?style=flat-square&color=5686fe&label=license"></a>
  </p>

  <p><strong>中文</strong> | <a href="README.en.md">English</a></p>
</div>

`dsh-termux` 在 Termux 的 `glibc` 运行时上打包并运行 `dsh`，自带官方 Linux `arm64` Node.js 二进制（**无需**额外执行 `pkg install nodejs`），直接复用 npm 预编译原生模块、无需端侧编译，仅通过少量精准补丁适配 Android 限制（详见 [PATCHES.md](PATCHES.md)）。

## 快速安装

> 仅支持 **arm64** Android 设备，请使用 [F-Droid](https://f-droid.org/packages/com.termux/) 或 [GitHub](https://github.com/termux/termux-app/releases) 版 Termux（Google Play 旧版已停更，无 `glibc-repo` 源）。

### 1. 安装 Termux glibc 依赖（仅首次）

```sh
pkg install glibc-repo
pkg install glibc glibc-runner
```

### 2. 安装 dsh-termux

**方式 A：预构建一键安装（推荐，免编译、省内存）**

```sh
curl -fsSL https://github.com/ErEbusE/dsh-termux/releases/latest/download/install.sh | bash
```

> 常用参数：指定版本 `-r <tag>`、离线安装 `-p <tarball>`、自定义目录 `--prefix <dir>` / `--bin <dir>`、不改 Shell 配置 `--no-modify-path`（通过 `curl ... | bash -s -- <参数>` 传递，完整说明见 `install.sh -h`）。

![dsh-termux 安装运行画面](assets/demo-install.svg)

**方式 B：从仓库本地安装（需 `git`，端侧 `npm install` 建议 8GB+ 内存）**

```sh
git clone https://github.com/ErEbusE/dsh-termux.git
cd dsh-termux
bash scripts/setup.sh -y   # 如需交互自定义路径或 Node.js 版本，改为 --interaction
```

### 3. 启动验证

重开终端（或执行 `exec $SHELL`）后运行：

```sh
dsh --version
dsh web --port 3080
```

> 启动 `dsh web` 时请保持 Termux 处于**前台**，以便自动拉起手机浏览器（Android 10+ 会静默丢弃后台应用的跳转）。模型配置与使用说明见 [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness)。

## 日常更新

安装完成后可直接使用 `dsh update` 更新 `dsh`、内置 Node.js 与补丁集：

```sh
dsh update                   # 交互选择 npm 版本（自动同步补丁集）
dsh update -y                # 直接更新到 npm latest
dsh update -t alpha -y       # 切换到 npm alpha 通道
dsh update -v 0.4.0-alpha.1 -y  # 安装指定版本（仅支持 >= 0.2.2-rc.5）
dsh update node              # 更新内置 Node.js 二进制（默认同步项目推荐版本）
dsh update patches           # 仅刷新并重打补丁集（不下载 npm 包）
dsh update check             # 查看版本与 Node.js 合规状态（只读）
```

| 命令 / 参数 | 说明 |
|---|---|
| `dsh update` | 检查并刷新补丁集，再从 npm 更新 `@deepseek-ai/dsh` |
| `dsh update node` | 下载并校验官方 glibc Node.js 后原子替换 `node/`（可用 `DSH_NODE_MIRROR` 指定镜像） |
| `dsh update patches` | 从最新 Release 刷新 `lib/`、`scripts/update.sh` 与 `patches/` 并重打补丁 |
| `dsh update check` | 只读查看 `dsh-termux` / `dsh` 的本地与远程版本，以及本地 `Node.js` 合规状态 |
| `-t, --tag TAG` | 安装指定 npm dist-tag（如 `latest`、`next`、`alpha`） |
| `-v, --version VER` | 指定精确的 `dsh` 或 `Node.js` 版本 |
| `-y, --yes` | 自动确认提示 |
| `--from PATH` | 配合 `node` 或 `patches` 使用本地目录或归档包（可离线） |
| `--force` | 配合 `node`/`patches` 强制重装/重打；配合 `dsh` 允许降级 |

> `dsh update` 不会自动重启正在运行的 `dsh web`，更新后手动重启即可；若本地 Node.js 低于最低要求，`dsh update` 会提示先升级 Node.js 再继续更新（也可随时执行 `dsh update node`）。

![dsh update 运行画面](assets/demo-update.svg)

## 安装位置与卸载

安装仅涉及三处，**不会改动 `~/.dsh/` 中的配置与会话数据**：

- `~/.local/opt/dsh-termux/`：自包含运行时（`bin/`、`node/`、`app/`、`lib/`、`scripts/`、`patches/`）
- `~/.local/bin/dsh`：命令软链接
- 当前 Shell 配置文件（`~/.bashrc`、`~/.zshrc`、`~/.config/fish/config.fish` 或 `~/.profile`）：末尾一段带 `# dsh-termux` 标记的条件 `PATH` 保护块（Shell 启动时若 `~/.local/bin` 不在 `PATH` 中则前置加入，避免重复）

卸载命令：

```sh
rm -f ~/.local/bin/dsh
rm -rf ~/.local/opt/dsh-termux
# 如需同时清除 dsh 自身配置与聊天记录，请确认后再执行：
# rm -rf ~/.dsh
```

随后手动删除对应 Shell 配置文件中带 `# dsh-termux` 标记的 `PATH` 保护块即可。

## 常见问题

- **网络请求偶发 5~15 秒 DNS 超时或无法走 Android VPN / FakeIP？**
  Termux `glibc` 默认绕过 Android `netd`、直接向 `resolv.conf`（`8.8.8.8`）发裸 UDP 53 查询。推荐安装配套的 [termux-glibc-nss-netd](https://github.com/ErEbusE/termux-glibc-nss-netd)（免 root、无 `LD_PRELOAD`、直连 Android `netd`，原生兼容 VPN FakeIP 与网络切换）：
  ```sh
  curl -fsSL https://github.com/ErEbusE/termux-glibc-nss-netd/releases/latest/download/install.sh | bash
  ```
- **启动 `dsh web` 没自动打开浏览器？**
  请确保启动时 Termux 处于前台，或手动打开终端打印的 URL；也可使用 `dsh web --no-open`。
- **在浏览器中点击外部打开文件/文件夹没反应，或提示 `TermuxContentProvider requires allow-external-apps`？**
  需要两项 Termux 授权（本项目不会自动修改你的系统配置）：① 在系统设置中为 Termux 开启「**显示在其他应用上层（悬浮窗）**」（`SYSTEM_ALERT_WINDOW`），否则 Android 10+ 会拦截后台拉起外部 App；② 在 `~/.termux/termux.properties` 中取消注释 `allow-external-apps = true` 并执行 `termux-reload-settings`，允许外部应用读取 Termux 分享出的文件内容以及通过 `RunCommandService` 跳回 Termux 目标目录会话。此外，安装任意支持的终端文件管理器（如 `pkg install yazi`，共适配 15 款，详见 [PATCHES.md](PATCHES.md)；重启 `dsh web` 后生效，可用 `DSH_TERMUX_FILEMANAGER` 指定偏好或设为 `none` 禁用）即可启用「文件管理器」入口并精准高亮选中目标文件，按 `q` 正常退出后会自动切回浏览器原标签页（可用 `DSH_TERMUX_RETURN_BROWSER` 指定浏览器包名或设为 `none` 关闭）。
- **更新时 `npm` 超时或报补丁无法应用？**
  弱网下遇 `EIDLETIMEOUT` / `ETIMEDOUT` 可限流并发重试：`npm_config_maxsockets=6 dsh update -y`；若提示补丁无法应用（version drift），说明上游新版改动了被补丁文件，请提交 [Issue](https://github.com/ErEbusE/dsh-termux/issues) 或参考 [PATCHES.md](PATCHES.md) 再生补丁。
- **提示内置 Node.js 版本不满足要求？**
  执行 `dsh update node -y` 即可原地升级内置 Node.js（支持 `DSH_NODE_MIRROR` 自定义镜像或 `--from <tarball>` 离线包），`~/.dsh/` 会话与配置完全保留。
- **从旧版 `~/.local/opt/dsh-termux-runtime/` 升级？**
  直接用上方一键安装命令重装到新目录，确认正常后执行 `rm -rf ~/.local/opt/dsh-termux-runtime` 清理旧目录即可。

## 相关文档

- [PATCHES.md](PATCHES.md)：Android 适配原理、补丁清单与再生方式
- [CONTRIBUTING.md](CONTRIBUTING.md)：本地开发、`dsh-staging` 隔离试用、测试与发版指南
- [termux-glibc-nss-netd](https://github.com/ErEbusE/termux-glibc-nss-netd)：推荐搭配的 Termux glibc NSS 模块（接入 Android `netd`）
- [LICENSE](LICENSE)：MIT 协议
