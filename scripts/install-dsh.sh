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
# dsh 目标 spec 单一事实源: 仓库根 DSH_VERSION 文件 (DSH_VERSION 环境变量仍可覆盖)。
DSH_VERSION_FILE="$(tr -d '[:space:]' < "$BASE_DIR/DSH_VERSION" 2>/dev/null || true)"
DSH_VERSION="${DSH_VERSION:-${DSH_VERSION_FILE:-@deepseek-ai/dsh@latest}}"

# dsh ships ~60 dependencies; npm's arborist needs more than the ~2GB default
# V8 heap when resolving that tree on a fresh install (verified: it OOMs with
# "JavaScript heap out of memory" at the default on arm64). 4GB is safe on
# 8GB+ devices; keep it off everything else so only the heavy npm install
# pays for it.
export NODE_OPTIONS="${NODE_OPTIONS:+$NODE_OPTIONS }--max-old-space-size=4096"

ui_stage_header "dsh Install"
ui_info "Runtime" "$(dsh_display_path "$RUNTIME_DIR")"
ui_info "App dir" "$(dsh_display_path "$APP_DIR")"

LOG_ROOT="${TMPDIR:-$HOME/.cache/dsh-termux}"
mkdir -p "$LOG_ROOT"
LOG_DIR="$(mktemp -d "$LOG_ROOT/dsh-install-dsh.XXXXXXXX")"
trap 'rm -rf "$LOG_DIR"' EXIT

if [ ! -x "$NODE_BIN" ]; then
  ui_err "Runtime" "glibc Node not found at $(dsh_display_path "$NODE_BIN")."
  ui_hint "Run: bash scripts/install-node.sh"
  exit 1
fi

# Idempotent: 01 normally did this, but this script is runnable on its own.
if ! configure_glibc_node "$NODE_BIN" >"$LOG_DIR/node.log" 2>&1; then
  ui_err "Runtime" "Failed to configure glibc Node."
  dump_log_on_error "$LOG_DIR/node.log"
  exit 1
fi
ui_ok "Runtime" "glibc Node ready"

# --- Support floor (ADR-001) -------------------------------------------------
# Same contract as the updater: turn the requested spec into ONE exact version
# and refuse anything below the floor before npm touches the tree. A dist-tag
# costs one registry query here (this script has no dist-tags list of its own);
# an exact version is compared locally. Unresolvable input is refused — handing
# the spec to npm unchecked is exactly what this guard exists to prevent.
if ! DSH_TARGET_VERSION="$(dsh_resolve_target_version "$DSH_VERSION" "$NODE_BIN" "$NPM_CLI")"; then
  ui_err "Version" "Cannot resolve DSH_VERSION='$DSH_VERSION' to a single @deepseek-ai/dsh version."
  ui_hint "Use '@deepseek-ai/dsh@<version|dist-tag>'; ranges and other npm specs are refused rather than guessed."
  ui_hint "Leave DSH_VERSION unset for the default target."
  exit 1
fi
FLOOR_RC=0; dsh_version_below_floor "$DSH_TARGET_VERSION" || FLOOR_RC=$?
case "$FLOOR_RC" in
  0)
    dsh_floor_refusal "$DSH_TARGET_VERSION" "install" >"$LOG_DIR/floor.log" 2>&1 || true
    ui_err "Version" "Refusing to install dsh ${DSH_TARGET_VERSION} (below floor ${DSH_NPM_SUPPORT_FLOOR})."
    dump_log_on_error "$LOG_DIR/floor.log"
    exit 1 ;;
  1) ;;
  *)
    ui_err "Version" "Resolved target '$DSH_TARGET_VERSION' is not a dsh version I can compare."
    exit 1 ;;
esac
DSH_VERSION="@deepseek-ai/dsh@$DSH_TARGET_VERSION"
ui_info "Target" "$DSH_VERSION"

mkdir -p "$APP_DIR"
cd "$APP_DIR"

if [ ! -f package.json ]; then
  ui_step "Init" "Initializing $(dsh_display_path "$APP_DIR")"
  run_glibc_node "$NODE_BIN" "$NPM_CLI" init -y >/dev/null 2>&1
fi

if [ -d node_modules/@deepseek-ai/dsh ]; then
  ui_info "Installed" "dsh already installed in $(dsh_display_path "$APP_DIR")"
  if ask_yes_no "Reinstall / update dsh (npm install $DSH_VERSION)?"; then
    ui_step "Install" "$DSH_VERSION (--ignore-scripts)"
    run_glibc_node "$NODE_BIN" "$NPM_CLI" install "$DSH_VERSION" --ignore-scripts --no-audit --no-fund
    ui_ok "Installed" "$DSH_VERSION"
  else
    ui_info "Status" "Keeping existing install."
  fi
else
  if ask_yes_no "Install dsh now?"; then
    ui_step "Install" "$DSH_VERSION (--ignore-scripts)"
    run_glibc_node "$NODE_BIN" "$NPM_CLI" install "$DSH_VERSION" --ignore-scripts --no-audit --no-fund
    ui_ok "Installed" "$DSH_VERSION"
  else
    ui_err "dsh" "dsh is required. Aborting."
    exit 1
  fi
fi

ui_ok "dsh" "install complete"
if [ "${DSH_SUBSTAGE:-0}" != "1" ]; then
  ui_info "Next" "bash scripts/apply-patches.sh"
fi
