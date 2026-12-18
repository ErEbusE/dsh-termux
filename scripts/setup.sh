#!/data/data/com.termux/files/usr/bin/bash
# setup.sh — entry point: configure environment and drive the install pipeline
# (install-node -> install-dsh -> apply-patches -> wire-launcher).
#
# Usage:
#   bash scripts/setup.sh                     # default values + asks
#   bash scripts/setup.sh --interaction       # interactively set env values + asks
#   bash scripts/setup.sh -y                  # default values, auto-accept all prompts
#   bash scripts/setup.sh --interaction -y    # interactive env, auto-accept installs
#
# Flags:
#   -y, --yes           auto-accept every prompt
#   --interaction       interactively set environment values (default: use defaults)
set -euo pipefail

BASE_DIR="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=../lib/common.sh
source "$BASE_DIR/lib/common.sh"

MODE="default"          # default | interaction
DSH_ASSUME_YES=0

while [ $# -gt 0 ]; do
  case "${1,,}" in
    -y|--yes) DSH_ASSUME_YES=1 ;;
    --interaction|--interactive) MODE="interaction" ;;
    -h|--help)
      sed -n '2,13p' "$0" >&2; exit 0 ;;
    *)
      echo "setup.sh: unknown option: $1" >&2
      echo "Usage: bash scripts/setup.sh [--interaction] [-y]" >&2
      exit 2 ;;
  esac
  shift
done

echo "==> dsh-termux installer"
echo "    mode: ${MODE}   assume-yes: ${DSH_ASSUME_YES}"

# --- Environment configuration --------------------------------------------
# Node 版本单一事实源: 仓库根 NODE_VERSION 文件 (DSH_NODE_VERSION 仍可覆盖)。
node_version_from_file() {
  local v
  v="$(tr -d '[:space:]' < "$BASE_DIR/NODE_VERSION" 2>/dev/null || true)"
  [ -n "$v" ] || { echo "!! NODE_VERSION file missing/empty at $BASE_DIR/NODE_VERSION" >&2; return 1; }
  printf '%s' "$v"
}
DEF_NODE_VERSION="${DSH_NODE_VERSION:-$(node_version_from_file)}"
DEF_RUNTIME_DIR="${DSH_RUNTIME_DIR:-$HOME/.local/opt/dsh-termux}"
DEF_APP_DIR="${DSH_APP_DIR:-}"
DEF_PORT="${DSH_WEB_PORT:-3080}"
DEF_BIN_DIR="${DSH_BIN_DIR:-$HOME/.local/bin}"

if [ "$MODE" = "interaction" ]; then
  echo
  echo "==> Configure environment (Enter accepts the default)"
  ask_input DSH_RUNTIME_DIR "Runtime dir (space-free absolute path)" \
    "$DEF_RUNTIME_DIR" validate_abs_path
  ask_input DSH_NODE_VERSION "Node.js version (${DSH_NODE_VERSION_REQ})" \
    "$DEF_NODE_VERSION" validate_node_version
  ask_input DSH_APP_DIR "App dir (empty = \$DSH_RUNTIME_DIR/app)" \
    "$DEF_APP_DIR" validate_abs_path
  ask_input DSH_WEB_PORT "Default web port" "$DEF_PORT" validate_port
  ask_input DSH_BIN_DIR "Where to symlink the dsh command" \
    "$DEF_BIN_DIR" validate_abs_path
else
  DSH_RUNTIME_DIR="$DEF_RUNTIME_DIR"
  DSH_NODE_VERSION="$DEF_NODE_VERSION"
  DSH_APP_DIR="$DEF_APP_DIR"
  DSH_WEB_PORT="$DEF_PORT"
  DSH_BIN_DIR="$DEF_BIN_DIR"
fi

if ! node_ver_err="$(validate_node_version "$DSH_NODE_VERSION")"; then
  echo "!! Unsupported DSH_NODE_VERSION '${DSH_NODE_VERSION}' (required: ${DSH_NODE_VERSION_REQ})." >&2
  [ -n "$node_ver_err" ] && echo "$node_ver_err" >&2
  exit 1
fi
DSH_NODE_VERSION="${DSH_NODE_VERSION#v}"

# Normalize empty app dir to <runtime>/app.
DSH_APP_DIR="${DSH_APP_DIR:-$DSH_RUNTIME_DIR/app}"

export DSH_RUNTIME_DIR DSH_NODE_VERSION DSH_APP_DIR DSH_WEB_PORT DSH_BIN_DIR
export DSH_ASSUME_YES
echo "==> Using:"
echo "    DSH_RUNTIME_DIR  = $DSH_RUNTIME_DIR"
echo "    DSH_NODE_VERSION = $DSH_NODE_VERSION"
echo "    DSH_APP_DIR      = $DSH_APP_DIR"
echo "    DSH_WEB_PORT     = $DSH_WEB_PORT"
echo "    DSH_BIN_DIR      = $DSH_BIN_DIR"

# --- Pipeline --------------------------------------------------------------
if ! ask_yes_no "Proceed with installation?"; then
  echo "Aborted."; exit 1
fi

bash "$BASE_DIR/scripts/install-node.sh" || exit $?
bash "$BASE_DIR/scripts/install-dsh.sh" || exit $?
bash "$BASE_DIR/scripts/apply-patches.sh" || exit $?

# --- Make the runtime self-contained (Option A parity) ----------------------
# Copy the updater, its helper libs and the patch set INTO the runtime dir
# BEFORE wire-launcher runs: the wrapper's `dsh update` shortcut then resolves
# the runtime-bundled copy and keeps working even if this repo checkout is
# later moved or deleted. Option A release installs ship this exact layout in
# their tarball; this brings Option B installs to the same shape.
echo "==> Bundling updater + libs + patches into the runtime dir"
mkdir -p "$DSH_RUNTIME_DIR/lib" "$DSH_RUNTIME_DIR/scripts"
cp "$BASE_DIR/lib/common.sh" "$BASE_DIR/lib/patches.sh" "$DSH_RUNTIME_DIR/lib/"
cp "$BASE_DIR/scripts/update.sh" "$DSH_RUNTIME_DIR/scripts/"
rm -rf "$DSH_RUNTIME_DIR/patches"
cp -R "$BASE_DIR/patches" "$DSH_RUNTIME_DIR/patches"
cp "$BASE_DIR/VERSION" "$BASE_DIR/NODE_VERSION" "$DSH_RUNTIME_DIR/"
echo "    Updater bundled: $DSH_RUNTIME_DIR/scripts/update.sh"
echo "    Patch set:       $DSH_RUNTIME_DIR/patches ($(set -- "$DSH_RUNTIME_DIR"/patches/*.patch; [ -e "$1" ] && echo "$#" || echo 0) patches, project $(cat "$DSH_RUNTIME_DIR/VERSION"))"

bash "$BASE_DIR/scripts/wire-launcher.sh" || exit $?

echo
echo "==> Install complete."
echo "    Start dsh web anytime with:  dsh web --port ${DSH_WEB_PORT}"
echo "    Update dsh anytime with:     dsh update -t next -y"