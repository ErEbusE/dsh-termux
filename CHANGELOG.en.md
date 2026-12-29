<!--
dsh-termux cumulative changelog (English mirror of CHANGELOG.md; user-facing prose, technical details live in PATCHES.md):
- Prepend a `## vX.Y.Z (YYYY-MM-DD)` section at the top before every release (newest first).
- Keep top-level `- ` bullets concise (shown in cross-version update summaries); indented `  - ` bullets appear in `dsh update notes`.
- Top-level bullets under `### Upgrade Notes` are prioritized and highlighted in cross-version summaries.
-->

## v3.3.3 (2026-12-30)

### Version Update

- **The prebuilt runtime now bundles `dsh 0.4.1-alpha.1`, up from `0.4.0-rc.1`.**
  - Upstream improved automatic permission review, simplified session modes, and fixed migration failures affecting some older sessions.

### Upgrade Notes

- Run `dsh update -v 0.4.1-alpha.1` to upgrade an existing installation without reinstalling. Running `dsh update patches` alone does not change your `dsh` version.

## v3.3.2 (2026-12-29)

### Fixes

- **Fixed a file creation patch that failed to apply when upgrading to `dsh 0.4.1-alpha.1`.**
  - When Android blocks hard links, both local file operations and the execution daemon can still create files without overwriting existing ones.

### Upgrade Notes

- Run `dsh update patches` to update the patches without changing your dsh version. If an earlier upgrade to `0.4.1-alpha.1` failed, retry `dsh update -v 0.4.1-alpha.1` after updating the patches.

## v3.3.1 (2026-12-27)

### Fixes & Improvements

- **The installer refuses to replace unrecognized nonempty directories.** If the new launcher fails `dsh --version` during a reinstall, the installer restores the previous runtime.
- **`dsh update patches` now checks that patches are actually in effect.** After an interrupted update or a target file replacement, retry without `--force`.
  - A corrupt manifest stops the operation and leaves backups intact. When a rule is retired, the patcher restores the original file only if it has not been modified independently.
- **The prebuilt runtime now bundles `@deepseek-ai/dsh@0.4.0-rc.1`.** If the recommended version list is unavailable, `--minimal` prefers the version bundled with the release.
- **Launch-time update checks now run every six hours by default.** After a failure, launching again after five minutes triggers a retry. Manual `dsh update check` calls bypass the cache.
- **Wrapped links no longer leave stray underlines in narrow Termux windows.** Links remain clickable. The post-update hint for `dsh-staging` now shows the correct port.

### Upgrade Notes

- Run `dsh update patches` to update the Termux adapter. To match the bundled upstream version, then run `dsh update -v 0.4.0-rc.1 -y`. Restart any running `dsh web` instance after upgrading.

## v3.3.0 (2026-12-26)

### Features & Improvements

- **Lightweight online install mode (`install.sh --minimal`)**:
  - Pass `curl ... | bash -s -- --minimal` to skip the 275 MiB bundled tarball, fetch only the ~61 KB skeleton from GitHub (verified against `SHA256SUMS`), and install Node.js plus the latest verified `@deepseek-ai/dsh` directly via npm without `git`.
  - Added `--dsh <tag|ver>` to target a specific dist-tag or exact version, and `-i/--interactive` to reuse `dsh update`'s channel selection menu over `/dev/tty` even when piped; honors standard `DSH_NODE_MIRROR` and `npm_config_registry` environment variables.
  - `patch-check.yml` now publishes `VERIFIED_CHANNELS` to `upstream-notes` after the patch matrix passes, providing a verified default recommendation (falling back to the highest SemVer in npm `dist-tags` if unreachable).
- **Automatic Node.js `.tar.gz` fallback (zero `xz` dependency)**:
  - `dsh_download_and_verify_node` automatically falls back to `.tar.gz` (verified against `SHASUMS256.txt`) with a single-line hint when `xz` is absent, benefiting `install.sh --minimal`, `dsh update node`, and `scripts/install-node.sh`.
- **Bundle `@deepseek-ai/dsh@0.4.0-alpha.2` and tooling cleanup**:
  - Updated default bundled `dsh` to `0.4.0-alpha.2` (all 17 patch targets and arm64 behavior probes verified, including SQLite FTS5/zstd session full-text search) and aligned `scripts/install-dsh.sh` with the root `DSH_VERSION` source of truth.
  - Decoupled version files from README demo SVG drift checks in `tests/doc-sync.mjs` so routine version bumps no longer force SVG regeneration.

### Upgrade Notes

- Existing `v3.x` users can run `dsh update patches` to pick up the updated scripts and `.tar.gz` fallback; run `dsh update -t alpha` to upgrade `dsh` to `0.4.0-alpha.2`.
- The default prebuilt installer remains recommended for low-RAM devices and offline installs; `--minimal` runs `npm install` on-device and works best with 8GB+ RAM.

## v3.2.0 (2026-12-26)

### Features

- **Bilingual cumulative changelogs and `dsh update notes [dsh]`**:
  - `dsh update patches` and `dsh update` now print cross-version `What's New` highlights and upgrade notices, and `dsh update notes [--since VER] [--all] [--lang zh|en]` lets you browse bundled release history offline.
  - Added `dsh update notes dsh`, reading CI-compiled bilingual upstream `@deepseek-ai/dsh` changelogs without GitHub API rate limits (gracefully falling back to GitHub Release/Compare links offline).
  - Added dual-language CJK/English hanging-indent wrapping, higher-contrast bullet hierarchy, underlined OSC 8 links for narrow Termux screens, and Android-first locale detection (`--lang` > `DSH_LANG` > `getprop` > `LANG`).
- **Synchronous launch-time update reminders (zero background processes)**:
  - Interactive `dsh` launches briefly check for new `dsh-termux` and upstream `@deepseek-ai/dsh` (`latest`/`next`/`alpha`) publishes via local snapshot diffing, reminding once per new version (`DSH_NO_UPDATE_CHECK=1` disables).
- **Focused subcommand help and narrow-screen layout polish**:
  - Added `dsh update <node|patches|check|notes> -h` (and `dsh update help <subcmd>`) showing only relevant flags and examples, plus cleaner narrow-screen spacing in `update.sh`, `install.sh`, and `setup.sh`.

### Upgrade Notes

- Existing `v3.x` users can run `dsh update patches` to upgrade in a single hop and automatically install bundled bilingual changelogs and launch update checks.
- Set `DSH_NO_UPDATE_CHECK=1` to disable launch reminders, or `DSH_LANG=zh|en` to pin the changelog language.

## v3.1.3 (2026-12-24)

### Features & Fixes

- **Fix "Show file location" and "Files" errors, and rework Termux directory handoff**:
  - Removed implicit `ACTION_VIEW` calls that crashed on third-party file managers, and fixed opening `$HOME` subdirectories.
  - Added a native **"Terminal"** entry under "Open in" to jump straight to a new Termux session in the target folder.
  - **Support 15 Termux TUI file managers** ("Files" appears only when one is installed; override or disable with `DSH_TERMUX_FILEMANAGER`):
    - File focus & highlight (7): `yazi`, `lf`, `ranger`, `vifm`, `nnn`, `joshuto`, `xplr`.
    - Folder open (8): `mc`, `spf`, `broot`, `clifm`, `walk`, `fff`, `fm`, `cfm`.
  - **Auto-return to the original browser tab on clean TUI exit (`q`)**, staying in Termux on errors (`DSH_TERMUX_RETURN_BROWSER` overrides browser or `none` disables).
  - **"Show file location" works without any TUI installed**: `/sdcard` opens system `DocumentsUI`, and `$HOME` falls back to a Termux session.

### Upgrade Notes

- Existing `v3.x` users can run `dsh update patches` and restart `dsh web`.
- For the "Files" entry and file highlight positioning, install a supported TUI (e.g. `pkg install yazi`) and restart `dsh web`.
- Permissions unchanged: grant Termux "Display over other apps" and enable `allow-external-apps = true` in `~/.termux/termux.properties`.

## v3.1.2 (2026-12-23)

### Fixes

- **Fix UTC timezone display in `dsh web` and sidebar terminals**:
  - Appended `glibc/bin` to the end of `PATH` so `date`, `bash`, and `curl` use Termux bionic with Android tzdata and `netd`.
  - Auto-exported the Android IANA timezone (`persist.sys.timezone`) when `$TZ` is unset, fixing Node `Date`/`Intl` and scheduled tasks.

### Upgrade Notes

- Existing `v3.x` users can run `dsh update patches` and restart `dsh web`.

## v3.1.1 (2026-12-23)

### Fixes

- **Fix missing `manifest.json` errors when running `dsh update -y` after upgrading from `v2.2.1` to `v3`**:
  - `dsh update` now detects legacy `v2` patch markers and cleanly refreshes only affected `@deepseek-ai/*` packages (with rollback on error).
  - `dsh update patches` prints a clear migration hint when encountering legacy unmanifested patches.

### Upgrade Notes

- If you hit `appears already patched without a matching manifest` on `v3.1.0`, re-run `dsh update -y` or `dsh update -t alpha -y` to migrate automatically.

## v3.1.0 (2026-12-23)

### Highlights

- **Default bundled runtime upgrades**:
  - Bundled `@deepseek-ai/dsh@0.4.0-alpha.1` and Node.js LTS `24.24.0` (with security fixes).
- **Android / Termux desktop file opening and folder reveal**:
  - Restored external open actions on delivery cards and previews with zero-dep `Android`, `Choose app`, and `Share` targets.
  - Automatically passes `text/plain` for common config/code files (`.yml`, `.json`, `.ts`, `.sh`, etc.) so Android launches text editors cleanly.
- **Narrow-screen UX improvements**:
  - Reworked `dsh update -h` and `install.sh -h` layouts for narrow Termux screens.
  - Silenced repeated v3 storage migration warnings during `0.4.x -> 0.4.x` updates.

### Upgrade Notes

- **External file open permissions** (never edited automatically): grant Termux "Display over other apps", enable `allow-external-apps = true` in `~/.termux/termux.properties`, and run `termux-reload-settings`.
- **Upgrading from `0.3.x` to `0.4.0-alpha.1`**: first launch upgrades `workspace.json` and `schedule.json` to v3 (`0.3.x` cannot read v3 — back up first); auxiliary tasks default to your DeepSeek account and can be customized via `auxiliary-model` in `cordis.patch.yml`.

## v3.0.0 (2026-12-23)

### Highlights

- **Zero-dependency Node.js declarative patch engine (drops runtime `git` dependency)**:
  - Replaced `git apply` with `patches/apply.mjs` + `patches/rules.mjs`, adding pristine backups, syntax/invariant checks, and automatic rollback.
  - Preserved single-hop migration for existing `v2.2.1` installations.
- **Downgrade protection and security hardening**:
  - `dsh update -y` now refuses silent downgrades unless `--force` is passed, and warns on `0.4.0+ -> 0.3.x` storage incompatibility.
  - Unified Node.js SHA-256 verification, atomic installer replacement, and offline/Release modes in `scripts/staging.sh`.
- **Defaults and CI improvements**:
  - Kept bundled `dsh@0.3.0-rc.4` and Node.js `24.23.0`; sped up patch-matrix and pre-release workflows.

### Upgrade Notes

- **Upgrading from `v2.2.x`**: run `dsh update patches` or `dsh update -y` for a single-hop upgrade.
- **Trying `dsh 0.4.0-alpha.1+`**: first launch upgrades local storage to v3 (back up before trying if you may roll back to `0.3.x`) and requires migrating legacy `auxiliary-model` config fields.
