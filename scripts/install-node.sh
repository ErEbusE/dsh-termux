#!/data/data/com.termux/files/usr/bin/bash
# install-node.sh — verify Termux, install glibc components, fetch Node.
#
# Steps:
#   1. Detect Termux ($PREFIX).
#   2. Detect glibc-repo / glibc / glibc-runner; ask to install if missing.
#   3. Re-check after install (still fail loudly if missing).
#   4. Fetch the official glibc Node.js linux-arm64 binary (shows version).
#   5. Point its ELF interpreter at Termux's glibc loader so it can be exec'd
#      directly — see configure_glibc_node in lib/common.sh for why grun's
#      `ld.so <node>` indirection breaks dsh.
set -euo pipefail

BASE_DIR="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=../lib/common.sh
source "$BASE_DIR/lib/common.sh"

RUNTIME_DIR="${DSH_RUNTIME_DIR:-$HOME/.local/opt/dsh-termux}"
# Node 版本单一事实源: 仓库根 NODE_VERSION 文件 (DSH_NODE_VERSION 仍可覆盖)。
NODE_VERSION="${DSH_NODE_VERSION:-$(tr -d '[:space:]' < "$BASE_DIR/NODE_VERSION" 2>/dev/null || true)}"
NODE_ROOT="$RUNTIME_DIR/node"
NODE_BIN="$NODE_ROOT/bin/node"

ui_stage_header "Node.js Setup"

[ -n "$NODE_VERSION" ] || { ui_err "Node.js" "NODE_VERSION file missing/empty at $BASE_DIR/NODE_VERSION"; exit 1; }
if ! node_ver_err="$(validate_node_version "$NODE_VERSION")"; then
  ui_err "Node.js" "Unsupported Node.js version '${NODE_VERSION}' (required: ${DSH_NODE_VERSION_REQ})."
  node_ver_err="${node_ver_err#"${node_ver_err%%[![:space:]]*}"}"
  [ -n "$node_ver_err" ] && ui_hint "$node_ver_err"
  exit 1
fi
NODE_VERSION="${NODE_VERSION#v}"

LOG_ROOT="${TMPDIR:-$HOME/.cache/dsh-termux}"
mkdir -p "$LOG_ROOT"
LOG_DIR="$(mktemp -d "$LOG_ROOT/dsh-install-node.XXXXXXXX")"
trap 'rm -rf "$LOG_DIR"' EXIT

ui_info "Runtime" "$(dsh_display_path "$RUNTIME_DIR")"
ui_info "Target" "Node.js v${NODE_VERSION} (linux-arm64, glibc)"
ui_step "Check" "Termux environment & glibc components"

# --- 1. Termux detection ---------------------------------------------------
if [ -z "${PREFIX:-}" ] || [ ! -d "$PREFIX" ]; then
  ui_err "Termux" "Not a Termux environment (\$PREFIX unset or missing). Aborting."
  exit 1
fi
ui_ok "Termux" "PREFIX=$PREFIX"

# --- 2. glibc components ---------------------------------------------------
missing=()
command -v grun >/dev/null 2>&1  || missing+=("glibc-runner")
dpkg -s glibc >/dev/null 2>&1   || missing+=("glibc")
dpkg -s glibc-repo >/dev/null 2>&1 || missing+=("glibc-repo")

if [ ${#missing[@]} -gt 0 ]; then
  ui_warn "glibc" "Missing components: ${missing[*]}"
  if ask_yes_no "Install them now (pkg install glibc-repo && pkg install glibc glibc-runner)?"; then
    ui_step "Install" "glibc-repo · glibc · glibc-runner"
    pkg install -y glibc-repo && pkg install -y glibc glibc-runner
  else
    ui_err "glibc" "glibc components are required. Aborting."
    exit 1
  fi
fi

# --- 3. Re-check -----------------------------------------------------------
if ! command -v grun >/dev/null 2>&1; then
  ui_err "glibc" "glibc-runner (grun) still missing after install. Aborting."
  exit 1
fi
ui_ok "glibc" "glibc-runner ready ($(command -v grun))"

# --- 4. Node.js ------------------------------------------------------------
mkdir -p "$RUNTIME_DIR"
fetch_node() {
  local staged="$RUNTIME_DIR/node.new.$$" archive_name
  archive_name="$(dsh_node_archive_name "$NODE_VERSION")"
  if [[ "$archive_name" == *.tar.gz ]]; then
    ui_info "Node.js" "xz not found; using .tar.gz fallback (install xz-utils for smaller downloads)"
  fi
  ui_step "Download" "Node.js v${NODE_VERSION} (${DSH_NODE_MIRROR:-https://nodejs.org/dist})"
  if ! dsh_download_and_verify_node "$NODE_VERSION" "$LOG_DIR" >"$LOG_DIR/node-dl.log" 2>&1; then
    ui_err "Download" "Failed to download or verify Node.js v${NODE_VERSION}."
    dump_log_on_error "$LOG_DIR/node-dl.log"
    exit 1
  fi
  ui_ok "Verified" "${archive_name} (SHA-256 OK)"
  ui_step "Extract" "Staging & swapping Node.js v${NODE_VERSION} -> $(dsh_display_path "$NODE_ROOT")"
  if ! dsh_stage_and_swap_node "$LOG_DIR" "$LOG_DIR/${archive_name}" "$NODE_VERSION" "$staged" "$NODE_ROOT" 0 >"$LOG_DIR/node-swap.log" 2>&1; then
    ui_err "Install" "Failed to stage or swap Node.js v${NODE_VERSION}."
    dump_log_on_error "$LOG_DIR/node-swap.log"
    exit 1
  fi
  ui_ok "Installed" "Node.js v${NODE_VERSION} -> $(dsh_display_path "$NODE_ROOT")"
}

installed_ver=""
if [ -x "$NODE_BIN" ]; then
  # An already-present node may still be pristine (interpreter /lib/ld-...),
  # which the kernel cannot exec on Termux; configure it before probing.
  configure_glibc_node "$NODE_BIN" >"$LOG_DIR/node-probe.log" 2>&1 || true
  installed_ver="$(run_glibc_node "$NODE_BIN" --version 2>/dev/null || true)"
fi

if [ -n "$installed_ver" ] && [[ "$installed_ver" == *"v${NODE_VERSION}"* ]]; then
  ui_ok "Node.js" "$installed_ver already present (target v${NODE_VERSION})"
else
  ui_info "Node.js" "current ${installed_ver:-none} · target v${NODE_VERSION}"
  if ask_yes_no "Download and install Node.js v${NODE_VERSION}?"; then
    fetch_node
  else
    ui_err "Node.js" "Node.js is required. Aborting."
    exit 1
  fi
fi

# A freshly extracted node is pristine; configure it (idempotent otherwise).
if ! configure_glibc_node "$NODE_BIN" >"$LOG_DIR/node-cfg.log" 2>&1; then
  ui_err "Runtime" "Failed to configure glibc Node for direct exec."
  dump_log_on_error "$LOG_DIR/node-cfg.log"
  exit 1
fi
ui_ok "Runtime" "Node configured for direct exec"

# Verify by direct exec, which is how the `dsh` wrapper runs it. execPath must
# be node itself, not the glibc loader: dsh re-spawns process.execPath for
# helpers such as the `dsh web` browser handoff.
cat > "$LOG_DIR/verify.js" << 'EOF'
console.log('node', process.version, process.platform, process.arch)
console.log('execPath', process.execPath)
EOF
if ! run_glibc_node "$NODE_BIN" "$LOG_DIR/verify.js" >"$LOG_DIR/verify.log" 2>&1; then
  ui_err "Runtime" "Node failed to start under glibc."
  dump_log_on_error "$LOG_DIR/verify.log"
  exit 1
fi
ui_rail < "$LOG_DIR/verify.log"

ui_ok "Node.js" "setup complete"
if [ "${DSH_SUBSTAGE:-0}" != "1" ]; then
  ui_info "Next" "bash scripts/install-dsh.sh"
fi
