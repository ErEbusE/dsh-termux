#!/data/data/com.termux/files/usr/bin/bash
# install-dsh.sh — install dsh from npm under the glibc Node.
#
# dsh is installed from the npm registry with --ignore-scripts so koffi's
# build script never runs; linux-arm64 prebuilt native modules are resolved
# automatically by npm under glibc Node.
set -euo pipefail

BASE_DIR="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=../lib/common.sh
source "$BASE_DIR/lib/common.sh"

RUNTIME_DIR="${DSH_RUNTIME_DIR:-$HOME/.local/opt/dsh-termux}"
NODE_BIN="$RUNTIME_DIR/node/bin/node"
NPM_CLI="$RUNTIME_DIR/node/lib/node_modules/npm/bin/npm-cli.js"
APP_DIR="${DSH_APP_DIR:-$RUNTIME_DIR/app}"
DSH_VERSION="${DSH_VERSION:-@deepseek-ai/dsh@latest}"

# dsh ships ~60 dependencies; npm's arborist needs more than the ~2GB default
# V8 heap when resolving that tree on a fresh install (verified: it OOMs with
# "JavaScript heap out of memory" at the default on arm64). 4GB is safe on
# 8GB+ devices; keep it off everything else so only the heavy npm install
# pays for it.
export NODE_OPTIONS="${NODE_OPTIONS:+$NODE_OPTIONS }--max-old-space-size=4096"

echo "==> [install-dsh] Installing dsh"

if [ ! -x "$NODE_BIN" ]; then
  echo "!! glibc Node not found. Run: bash scripts/install-node.sh" >&2
  exit 1
fi

# Idempotent: 01 normally did this, but this script is runnable on its own.
configure_glibc_node "$NODE_BIN"

# --- Support floor (ADR-001) -------------------------------------------------
# Same contract as the updater: turn the requested spec into ONE exact version
# and refuse anything below the floor before npm touches the tree. A dist-tag
# costs one registry query here (this script has no dist-tags list of its own);
# an exact version is compared locally. Unresolvable input is refused — handing
# the spec to npm unchecked is exactly what this guard exists to prevent.
DSH_TARGET_VERSION="$(dsh_resolve_target_version "$DSH_VERSION" "$NODE_BIN" "$NPM_CLI")" || {
  echo "!! Cannot resolve DSH_VERSION='$DSH_VERSION' to a single @deepseek-ai/dsh version." >&2
  echo "   Use '@deepseek-ai/dsh@<version|dist-tag>'; ranges and other npm specs are" >&2
  echo "   refused rather than guessed (leave DSH_VERSION unset for the default target)." >&2
  exit 1
}
FLOOR_RC=0; dsh_version_below_floor "$DSH_TARGET_VERSION" || FLOOR_RC=$?
case "$FLOOR_RC" in
  0) dsh_floor_refusal "$DSH_TARGET_VERSION" "install"; exit 1 ;;
  1) ;;
  *) echo "!! Resolved target '$DSH_TARGET_VERSION' is not a dsh version I can compare." >&2
     exit 1 ;;
esac
DSH_VERSION="@deepseek-ai/dsh@$DSH_TARGET_VERSION"
echo "    target resolved: $DSH_VERSION"

mkdir -p "$APP_DIR"
cd "$APP_DIR"

if [ ! -f package.json ]; then
  echo "==> Initializing $APP_DIR ..."
  run_glibc_node "$NODE_BIN" "$NPM_CLI" init -y >/dev/null 2>&1
fi

if [ -d node_modules/@deepseek-ai/dsh ]; then
  echo "    dsh already installed in $APP_DIR"
  if ask_yes_no "Reinstall / update dsh (npm install $DSH_VERSION)?"; then
    echo "==> Installing $DSH_VERSION (--ignore-scripts) ..."
    run_glibc_node "$NODE_BIN" "$NPM_CLI" install "$DSH_VERSION" --ignore-scripts
  else
    echo "    Keeping existing install."
  fi
else
  echo "    Will install: $DSH_VERSION"
  if ask_yes_no "Install dsh now?"; then
    echo "==> Installing $DSH_VERSION (--ignore-scripts) ..."
    run_glibc_node "$NODE_BIN" "$NPM_CLI" install "$DSH_VERSION" --ignore-scripts
  else
    echo "!! dsh is required. Aborting." >&2
    exit 1
  fi
fi

echo "==> [install-dsh] Done. Next: scripts/apply-patches.sh"