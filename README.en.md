# dsh-termux

Run [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness) (`dsh`) on Termux (Android arm64), **no root required**.

[中文](README.md) | **English**

Instead of recompiling native addons against Termux's bionic toolchain or running inside proot, `dsh-termux` runs the official Linux `arm64` Node.js binary on Termux's `glibc` runtime. Upstream npm prebuilds load unmodified, and a small patch set handles the remaining Android-specific differences (see [PATCHES.md](PATCHES.md)).

## Quick Install

> **arm64** Android devices only.

### 1. Install Termux glibc runtime (first time only)

```sh
pkg install glibc-repo
pkg install glibc glibc-runner
```

### 2. Install dsh-termux

**Option A: One-liner from GitHub Releases (recommended)**

```sh
curl -fsSL https://github.com/ErEbusE/dsh-termux/releases/latest/download/install.sh | bash
```

> Pin a specific release: `curl -fsSL https://github.com/ErEbusE/dsh-termux/releases/download/<tag>/install.sh | bash -s -- -r <tag>` (also supports `--no-modify-path` to skip shell RC edits; `-y` remains supported).

**Option B: Clone and install locally**

```sh
git clone https://github.com/ErEbusE/dsh-termux.git
cd dsh-termux
bash scripts/setup.sh -y
```

### 3. Verify

Open a new shell (or run `exec $SHELL`), then run:

```sh
dsh --version
dsh web --port 3080
```

> Keep Termux in the **foreground** when starting `dsh web` so Android allows the browser intent launch.

## Updating

`dsh update` is bundled inside the runtime (no repo clone needed):

```sh
dsh update                    # interactive npm version menu (auto-refreshes patches)
dsh update -y                 # update straight to npm latest
dsh update -t alpha -y        # switch to npm alpha channel
dsh update -v 0.2.2-rc.5 -y   # install an exact version
dsh update patches            # refresh and re-apply patches only (no npm download)
dsh update check              # show installed vs remote versions (read-only)
```

| Command / Flag | Effect |
|---|---|
| `dsh update` | Refresh patch set if behind, then update `@deepseek-ai/dsh` from npm |
| `dsh update patches` | Refresh `lib/`, `scripts/update.sh`, and `patches/` and re-apply without touching npm |
| `dsh update check` | Read-only check of local vs remote `dsh-termux`, `Node.js`, and `dsh` versions |
| `-t, --tag TAG` | Install a specific npm dist-tag (`latest`, `next`, `alpha`) |
| `-v, --version VER` | Install an exact version |
| `-y, --yes` | Auto-accept prompts |
| `--from PATH` | With `patches`: use a local directory or `.tar.gz` patch set (offline) |
| `--force` | With `patches`: force re-apply even when unchanged |

> `dsh update` never restarts a running `dsh web` — restart it yourself afterwards.

## Files & Uninstall

Installation touches three places and never modifies `~/.dsh/`:

- `~/.local/opt/dsh-termux/`: self-contained runtime (`bin/`, `node/`, `app/`, `lib/`, `scripts/`, `patches/`)
- `~/.local/bin/dsh`: command symlink
- Detected shell RC (`~/.bashrc`, `~/.zshrc`, `~/.config/fish/config.fish`, or `~/.profile`): a `# dsh-termux` tagged conditional `PATH` guard (only prepends `~/.local/bin` at runtime when not already on `PATH`)

To uninstall:

```sh
rm -f ~/.local/bin/dsh
rm -rf ~/.local/opt/dsh-termux
# Optional — only if you also want to delete dsh sessions & config:
# rm -rf ~/.dsh
```

Then remove the `# dsh-termux` conditional `PATH` block from your shell RC file.

## FAQ

- **`dsh web` doesn't open the browser?**
  Keep Termux in the foreground when launching, or open the printed URL manually (you can also pass `dsh web --no-open`).
- **Update stopped with a patch drift error?**
  Upstream changed a patched file and the updater stopped safely. File an [issue](https://github.com/ErEbusE/dsh-termux/issues) or regenerate the patch per [PATCHES.md](PATCHES.md).
- **Slow 5–15s DNS timeouts or requests bypassing Android VPN / FakeIP?**
  Termux's `glibc` bypasses Android `netd` and sends raw UDP 53 queries to `resolv.conf` (`8.8.8.8`). Installing the companion [termux-glibc-nss-netd](https://github.com/ErEbusE/termux-glibc-nss-netd) module is recommended (no root, no `LD_PRELOAD`, bridges glibc DNS to Android `netd` with native VPN FakeIP and network-switch support):
  ```sh
  curl -fsSL https://github.com/ErEbusE/termux-glibc-nss-netd/releases/latest/download/install.sh | bash
  ```
- **Upgrading from legacy `~/.local/opt/dsh-termux-runtime/`?**
  Re-run the one-liner above to install into `~/.local/opt/dsh-termux/` (`~/.dsh/` is untouched), then remove the old directory with `rm -rf ~/.local/opt/dsh-termux-runtime`.

## Documentation

- [PATCHES.md](PATCHES.md): Android adaptations, patch index, and regeneration guide
- [CONTRIBUTING.md](CONTRIBUTING.md): local development, `dsh-staging`, testing, and releases
- [termux-glibc-nss-netd](https://github.com/ErEbusE/termux-glibc-nss-netd): recommended companion glibc NSS module bridging DNS to Android `netd` (fixes VPN FakeIP & DNS timeouts)
- [LICENSE](LICENSE): MIT License
