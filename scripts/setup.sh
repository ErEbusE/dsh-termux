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

usage() {
  if [ "$USE_COLOR" = "1" ] && [ -t 2 ]; then
    {
      ui_header "Local Installer Help"
      printf '  %s▸%s %s%sUsage%s\n' "$DS_BLUE_450" "$NC" "$BOLD" "$DS_TEXT" "$NC"
      printf '    %s%sbash scripts/setup.sh%s %s[%s%s--interaction%s%s]%s %s[%s%s-y%s%s]%s\n\n' \
        "$BOLD" "$DS_TEXT" "$NC" "$DS_DIM" "$NC" "$DS_BLUE_300" "$NC" "$DS_DIM" "$NC" \
        "$DS_DIM" "$NC" "$DS_BLUE_300" "$NC" "$DS_DIM" "$NC"
      printf '  %s▸%s %s%sFlags%s\n' "$DS_BLUE_450" "$NC" "$BOLD" "$DS_TEXT" "$NC"
      printf '    %s-y%s%s,%s %s--yes%s\n      %sauto-accept every prompt (uses default paths & pinned Node.js)%s\n\n' \
        "$DS_BLUE_300" "$NC" "$DS_DIM" "$NC" "$DS_BLUE_300" "$NC" "$DS_MUTED" "$NC"
      printf '    %s--interaction%s\n      %sinteractively customize runtime dir, Node.js version, port & bin dir%s\n\n' \
        "$DS_BLUE_300" "$NC" "$DS_MUTED" "$NC"
      printf '    %s-h%s%s,%s %s--help%s\n      %sshow this help%s\n\n' \
        "$DS_BLUE_300" "$NC" "$DS_DIM" "$NC" "$DS_BLUE_300" "$NC" "$DS_MUTED" "$NC"
    } >&2
  else
    cat >&2 <<'EOF'
setup.sh — install dsh-termux locally from a cloned repository

Usage:
  bash scripts/setup.sh [--interaction] [-y]

Flags:
  -y, --yes       auto-accept every prompt (uses default paths & pinned Node.js)
  --interaction   interactively customize runtime dir, Node.js version, port & bin dir
  -h, --help      show this help
EOF
  fi
  exit 0
}

while [ $# -gt 0 ]; do
  case "${1,,}" in
    -y|--yes) DSH_ASSUME_YES=1 ;;
    --interaction|--interactive) MODE="interaction" ;;
    -h|--help) usage ;;
    *)
      ui_err "Usage" "setup.sh: unknown option: $1"
      ui_hint "Usage: bash scripts/setup.sh [--interaction] [-y]"
      exit 2 ;;
  esac
  shift
done

ui_header "Local Installer"
ui_info "Mode" "${MODE} · auto-yes=${DSH_ASSUME_YES}"

# --- Environment configuration --------------------------------------------
# Node 版本单一事实源: 仓库根 NODE_VERSION 文件 (DSH_NODE_VERSION 仍可覆盖)。
node_version_from_file() {
  local v
  v="$(tr -d '[:space:]' < "$BASE_DIR/NODE_VERSION" 2>/dev/null || true)"
  [ -n "$v" ] || { ui_err "Node.js" "NODE_VERSION file missing/empty at $BASE_DIR/NODE_VERSION"; return 1; }
  printf '%s' "$v"
}
DEF_NODE_VERSION="${DSH_NODE_VERSION:-$(node_version_from_file)}"
DEF_RUNTIME_DIR="${DSH_RUNTIME_DIR:-$HOME/.local/opt/dsh-termux}"
DEF_APP_DIR="${DSH_APP_DIR:-}"
DEF_PORT="${DSH_WEB_PORT:-3080}"
DEF_BIN_DIR="${DSH_BIN_DIR:-$HOME/.local/bin}"

if [ "$MODE" = "interaction" ]; then
  ui_step "Configure" "Enter accepts the default"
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
  ui_err "Node.js" "Unsupported DSH_NODE_VERSION '${DSH_NODE_VERSION}' (required: ${DSH_NODE_VERSION_REQ})."
  node_ver_err="${node_ver_err#"${node_ver_err%%[![:space:]]*}"}"
  [ -n "$node_ver_err" ] && ui_hint "$node_ver_err"
  exit 1
fi
DSH_NODE_VERSION="${DSH_NODE_VERSION#v}"

# Normalize trailing slashes and empty app dir to <runtime>/app.
while [ "${#DSH_RUNTIME_DIR}" -gt 1 ] && [[ "$DSH_RUNTIME_DIR" == */ ]]; do DSH_RUNTIME_DIR="${DSH_RUNTIME_DIR%/}"; done
DSH_APP_DIR="${DSH_APP_DIR:-$DSH_RUNTIME_DIR/app}"
while [ "${#DSH_APP_DIR}" -gt 1 ] && [[ "$DSH_APP_DIR" == */ ]]; do DSH_APP_DIR="${DSH_APP_DIR%/}"; done
while [ "${#DSH_BIN_DIR}" -gt 1 ] && [[ "$DSH_BIN_DIR" == */ ]]; do DSH_BIN_DIR="${DSH_BIN_DIR%/}"; done

export DSH_RUNTIME_DIR DSH_NODE_VERSION DSH_APP_DIR DSH_WEB_PORT DSH_BIN_DIR
export DSH_ASSUME_YES
ui_info "Runtime dir" "$(dsh_display_path "$DSH_RUNTIME_DIR")"
ui_info "Node.js" "v${DSH_NODE_VERSION} (${DSH_NODE_VERSION_REQ})"
ui_info "App dir" "$(dsh_display_path "$DSH_APP_DIR")"
ui_info "Web port" "$DSH_WEB_PORT"
ui_info "Bin dir" "$(dsh_display_path "$DSH_BIN_DIR")"

# --- Pipeline --------------------------------------------------------------
if ! ask_yes_no "Proceed with installation?"; then
  ui_info "Status" "Aborted by user."
  exit 1
fi

DSH_SUBSTAGE=1 bash "$BASE_DIR/scripts/install-node.sh" || exit $?
DSH_SUBSTAGE=1 bash "$BASE_DIR/scripts/install-dsh.sh" || exit $?
DSH_SUBSTAGE=1 bash "$BASE_DIR/scripts/apply-patches.sh" || exit $?

# --- Make the runtime self-contained (Option A parity) ----------------------
# Copy the updater, its helper libs and the patch set INTO the runtime dir
# BEFORE wire-launcher runs: the wrapper's `dsh update` shortcut then resolves
# the runtime-bundled copy and keeps working even if this repo checkout is
# later moved or deleted. Option A release installs ship this exact layout in
# their tarball; this brings Option B installs to the same shape.
ui_step "Bundle" "Bundling updater + libs + patches into $(dsh_display_path "$DSH_RUNTIME_DIR")"
dsh_install_machinery "$BASE_DIR" "$DSH_RUNTIME_DIR"
patch_summary="Node.js patch engine"
if [ -x "$DSH_RUNTIME_DIR/node/bin/node" ] && [ -f "$DSH_RUNTIME_DIR/patches/apply.mjs" ]; then
  rule_count="$(run_glibc_node "$DSH_RUNTIME_DIR/node/bin/node" "$DSH_RUNTIME_DIR/patches/apply.mjs" check-rules 2>/dev/null \
    | sed -n 's/^OK: \([0-9][0-9]*\) rule(s).*/\1/p' | head -n 1 || true)"
  [ -n "$rule_count" ] && patch_summary="${rule_count} patch rules"
fi
project_ver="$(tr -d '[:space:]' < "$DSH_RUNTIME_DIR/VERSION" 2>/dev/null || echo unknown)"
ui_ok "Bundled" "updater + libs + ${patch_summary} (project ${project_ver})"

DSH_SUBSTAGE=1 bash "$BASE_DIR/scripts/wire-launcher.sh" || exit $?

printf '\n'
ui_rule
printf '\n'
ui_brand_banner "$project_ver" "Local install complete" "Node.js v${DSH_NODE_VERSION} · Termux arm64"
printf '\n'
ui_info "Next" "start a new shell (or 'exec \$SHELL') so 'dsh' resolves."
ui_info "Start" "dsh web --port ${DSH_WEB_PORT}"
ui_info "Update" "dsh update -y"
