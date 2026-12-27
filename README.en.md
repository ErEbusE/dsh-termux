<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/logo-dark.svg">
    <source media="(prefers-color-scheme: light)" srcset="assets/logo-light.svg">
    <img alt="dsh-termux" src="assets/logo-dark.svg" width="540">
  </picture>

  <p>Run <a href="https://github.com/deepseek-ai/deepseek-harness">DeepSeek Harness</a> (<code>dsh</code>) on Termux (Android arm64), <strong>no root required</strong>.</p>

  <p>
    <a href="https://github.com/ErEbusE/dsh-termux/releases/latest"><img alt="Latest Release" src="https://img.shields.io/github/v/release/ErEbusE/dsh-termux?style=flat-square&color=3964fe&label=release"></a>
    <a href="https://github.com/ErEbusE/dsh-termux/actions/workflows/verify.yml"><img alt="Verify CI" src="https://img.shields.io/github/actions/workflow/status/ErEbusE/dsh-termux/verify.yml?branch=main&style=flat-square&label=verify"></a>
    <a href="LICENSE"><img alt="MIT License" src="https://img.shields.io/github/license/ErEbusE/dsh-termux?style=flat-square&color=5686fe&label=license"></a>
  </p>

  <p><a href="README.md">中文</a> | <strong>English</strong></p>
</div>

`dsh-termux` runs `dsh` on Termux's `glibc` runtime with a bundled official Linux `arm64` Node.js binary (**no need** to `pkg install nodejs`), reusing upstream npm prebuilt native addons with zero on-device compilation and a small patch set for Android-specific differences (see [PATCHES.md](PATCHES.md)).

## Quick Install

> **arm64** Android devices only. Use Termux from [F-Droid](https://f-droid.org/packages/com.termux/) or [GitHub](https://github.com/termux/termux-app/releases) (the legacy Google Play build is unmaintained and lacks `glibc-repo`).

### 1. Install Termux glibc runtime (first time only)

```sh
pkg install glibc-repo
pkg install glibc glibc-runner
```

### 2. Install dsh-termux

**Option A: Prebuilt one-liner (recommended — fast, low memory)**

```sh
curl -fsSL https://github.com/ErEbusE/dsh-termux/releases/latest/download/install.sh | bash
```

> Common flags: pin a release `-r <tag>`, offline tarball `-p <tarball>`, custom dirs `--prefix <dir>` / `--bin <dir>`, skip shell RC edits `--no-modify-path` (pass via `curl ... | bash -s -- <flags>`; see `install.sh -h`).
>
> Lightweight install (8GB+ RAM recommended): pass `--minimal` to skip the bundled runtime and install Node.js and `dsh` online. The default is the version recommended by the patch matrix. If the list is unavailable, the installer prefers the `dsh` version bundled with that release. You can use `--dsh <tag|ver>`, `-i` for interactive selection even when piped, and `DSH_NODE_MIRROR` / `npm_config_registry`.

![dsh-termux installer terminal output](assets/demo-install.svg)

**Option B: Local install from repo (requires `git`; 8GB+ RAM recommended for on-device `npm install`)**

```sh
git clone https://github.com/ErEbusE/dsh-termux.git
cd dsh-termux
bash scripts/setup.sh -y   # pass --interaction to customize paths or Node.js version
```

### 3. Verify

Open a new shell (or run `exec $SHELL`), then run:

```sh
dsh --version
dsh web --port 3080
```

> Keep Termux in the **foreground** when starting `dsh web` so Android allows the browser intent launch. For model setup and usage, see [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness).

## Updating

Use `dsh update` to update `dsh`, the bundled Node.js runtime, or the patch set:

```sh
dsh update                   # interactive npm version menu (auto-refreshes patches)
dsh update -y                # update to npm latest (or -t alpha / -v VER)
dsh update node              # update bundled Node.js (supports DSH_NODE_MIRROR or --from)
dsh update patches           # refresh and re-apply patches only (no npm download)
dsh update check             # check versions & local Node.js compatibility (read-only)
dsh update notes             # view release notes (supports notes dsh / --since / --all / --lang)
```

Interactive launches check for updates every 6 hours by default. Set `DSH_NO_UPDATE_CHECK=1` to disable startup checks or `DSH_UPDATE_CHECK_TTL=0` to check on every launch. Neither setting affects `dsh update check`.

> Run `dsh update -h` or subcommand help (e.g. `dsh update notes -h`) for all flags and examples. `dsh update` never restarts a running `dsh web` — restart it yourself afterwards.

<p align="center">
  <img alt="dsh update terminal output" src="assets/demo-update.svg" width="49%" valign="top">
  <img alt="dsh update notes -h terminal output" src="assets/demo-help.svg" width="49%" valign="top">
</p>

## Files & Uninstall

Installation touches three places and never modifies `~/.dsh/`:

- `~/.local/opt/dsh-termux/`: self-contained runtime (`bin/`, `node/`, `app/`, `lib/`, `scripts/`, `patches/`)
- `~/.local/bin/dsh`: command symlink
- Detected shell RC (`~/.bashrc`, `~/.zshrc`, `~/.config/fish/config.fish`, or `~/.profile`): a `# dsh-termux` tagged conditional `PATH` guard (only prepends `~/.local/bin` at shell startup when not already on `PATH`)

To uninstall:

```sh
rm -f ~/.local/bin/dsh
rm -rf ~/.local/opt/dsh-termux
# Optional — only if you also want to delete dsh sessions & config:
# rm -rf ~/.dsh
```

Then remove the `# dsh-termux` conditional `PATH` block from your shell RC file.

## FAQ

- **Slow 5–15s DNS timeouts or requests bypassing Android VPN / FakeIP?**
  Termux's `glibc` bypasses Android `netd` and sends raw UDP 53 queries to `resolv.conf` (`8.8.8.8`). Installing the companion [termux-glibc-nss-netd](https://github.com/ErEbusE/termux-glibc-nss-netd) module is recommended (no root, no `LD_PRELOAD`, bridges glibc DNS to Android `netd` with native VPN FakeIP and network-switch support):
  ```sh
  curl -fsSL https://github.com/ErEbusE/termux-glibc-nss-netd/releases/latest/download/install.sh | bash
  ```
- **`dsh web` doesn't open the browser?**
  Keep Termux in the foreground when launching, or open the printed URL manually (you can also pass `dsh web --no-open`).
- **Opening files or folders externally from `dsh web` does nothing, or fails with `TermuxContentProvider requires allow-external-apps`?**
  Two Termux opt-ins are required (this project never edits them automatically): (1) grant Termux **"Display over other apps"** (`SYSTEM_ALERT_WINDOW`) in Android Settings so Android 10+ allows background Activity launches; (2) uncomment `allow-external-apps = true` in `~/.termux/termux.properties` and run `termux-reload-settings` so external apps can read files served via `TermuxContentProvider` and hand back to Termux directory sessions via `RunCommandService`. Optionally, install any of the 15 supported Termux TUI file managers (e.g. `pkg install yazi`, see [PATCHES.md](PATCHES.md); restart `dsh web` afterwards; override or disable with `DSH_TERMUX_FILEMANAGER`) to show the **"Files"** entry in "Open in" and highlight the exact target file on **"Show file location"**; pressing `q` to exit cleanly automatically switches back to your browser tab (`DSH_TERMUX_RETURN_BROWSER` overrides the browser package or `none` disables it).
- **`npm` timeout or patch drift during `dsh update`?**
  On unstable mobile networks (`EIDLETIMEOUT` / `ETIMEDOUT`), retry with throttled sockets: `npm_config_maxsockets=6 dsh update -y`. If a patch fails to apply (version drift), upstream changed a patched file — please open an [issue](https://github.com/ErEbusE/dsh-termux/issues) or regenerate it per [PATCHES.md](PATCHES.md).
- **Bundled Node.js reported as unsupported?**
  Run `dsh update node -y` to upgrade the bundled Node.js in place (supports `DSH_NODE_MIRROR` or offline `--from <tarball>`); `~/.dsh/` is untouched.
- **Upgrading from legacy `~/.local/opt/dsh-termux-runtime/`?**
  Re-run the one-liner above to install into `~/.local/opt/dsh-termux/`, verify it works, then clean up with `rm -rf ~/.local/opt/dsh-termux-runtime`.

## Documentation

- [CHANGELOG.en.md](CHANGELOG.en.md) ([中文](CHANGELOG.md)): cumulative `dsh-termux` release notes
- [PATCHES.md](PATCHES.md) *(Chinese)*: Android adaptations, patch index, and regeneration guide
- [CONTRIBUTING.md](CONTRIBUTING.md) *(Chinese)*: local development, `dsh-staging`, testing, and releases
- [termux-glibc-nss-netd](https://github.com/ErEbusE/termux-glibc-nss-netd): recommended companion glibc NSS module bridging DNS to Android `netd`
- [LICENSE](LICENSE): MIT License
