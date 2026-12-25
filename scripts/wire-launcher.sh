#!/data/data/com.termux/files/usr/bin/bash
# wire-launcher.sh — install the `dsh` launcher wrapper + opener, symlink, and
# conditional shell PATH guard.
#
# This script:
#   - writes the `dsh` launcher wrapper into $RUNTIME_DIR/bin/dsh (execs the
#     configured glibc Node directly, accepting the same args as the real dsh
#     CLI) plus the `dsh-open` Android-intent opener beside it — see
#     write_dsh_wrapper and write_dsh_opener in lib/common.sh,
#   - symlinks it into a bin dir (default $HOME/.local/bin),
#   - adds a runtime-conditional PATH guard (tagged # dsh-termux) to the
#     detected shell RC file (~/.bashrc, ~/.zshrc, config.fish, ~/.profile) so
#     the wrapper behaves exactly like the original `dsh` command without
#     duplicating PATH entries.
set -euo pipefail

BASE_DIR="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=../lib/common.sh
source "$BASE_DIR/lib/common.sh"

RUNTIME_DIR="${DSH_RUNTIME_DIR:-$HOME/.local/opt/dsh-termux}"
while [ "${#RUNTIME_DIR}" -gt 1 ] && [[ "$RUNTIME_DIR" == */ ]]; do RUNTIME_DIR="${RUNTIME_DIR%/}"; done
APP_DIR="${DSH_APP_DIR:-$RUNTIME_DIR/app}"
while [ "${#APP_DIR}" -gt 1 ] && [[ "$APP_DIR" == */ ]]; do APP_DIR="${APP_DIR%/}"; done
NODE_BIN="$RUNTIME_DIR/node/bin/node"
BIN_DIR="${DSH_BIN_DIR:-$HOME/.local/bin}"
while [ "${#BIN_DIR}" -gt 1 ] && [[ "$BIN_DIR" == */ ]]; do BIN_DIR="${BIN_DIR%/}"; done

ui_stage_header "Launcher"

if [ ! -x "$NODE_BIN" ]; then
  ui_err "Runtime" "glibc Node not found at $(dsh_display_path "$NODE_BIN")."
  ui_hint "Run: bash scripts/install-node.sh"
  exit 1
fi
if [ ! -d "$APP_DIR/node_modules/@deepseek-ai" ]; then
  ui_err "Runtime" "dsh not installed in $(dsh_display_path "$APP_DIR")."
  ui_hint "Run: bash scripts/install-dsh.sh"
  exit 1
fi

LOG_ROOT="${TMPDIR:-$HOME/.cache/dsh-termux}"
mkdir -p "$LOG_ROOT"
LOG_DIR="$(mktemp -d "$LOG_ROOT/dsh-wire-launcher.XXXXXXXX")"
trap 'rm -rf "$LOG_DIR"' EXIT

# --- Configure Node & bundled glibc ELFs for direct exec -------------------
ui_step "Runtime" "Configuring glibc direct-exec"
if ! configure_glibc_node "$NODE_BIN" >"$LOG_DIR/node.log" 2>&1; then
  ui_err "Runtime" "Failed to configure glibc Node."
  dump_log_on_error "$LOG_DIR/node.log"
  exit 1
fi
if ! configure_glibc_app_binaries "$APP_DIR" >"$LOG_DIR/elf.log" 2>&1; then
  ui_err "Runtime" "Failed to configure bundled glibc ELFs."
  dump_log_on_error "$LOG_DIR/elf.log"
  exit 1
fi
ui_ok "Runtime" "glibc ELFs & Node configured"

# --- Generate the wrapper --------------------------------------------------
DSH_BIN="$APP_DIR/node_modules/@deepseek-ai/dsh/lib/bin.js"
WRAPPER="$RUNTIME_DIR/bin/dsh"

# `dsh update` shortcut target: prefer the updater bundled inside the runtime
# dir, fall back to this repo copy.
UPDATER="$RUNTIME_DIR/scripts/update.sh"
[ -f "$UPDATER" ] || UPDATER="$BASE_DIR/scripts/update.sh"

write_dsh_wrapper "$WRAPPER" "$NODE_BIN" "$DSH_BIN" "$UPDATER" "$BIN_DIR"
ui_ok "Launcher" "$(dsh_display_path "$WRAPPER")"
ui_info "Opener" "$(dsh_display_path "$RUNTIME_DIR/bin/dsh-open") (\$BROWSER handoff)"

# --- Symlink into bin dir ---------------------------------------------------
mkdir -p "$BIN_DIR"
LINK="$BIN_DIR/dsh"
ln -sf "$WRAPPER" "$LINK"
ui_ok "Symlink" "$(dsh_display_path "$LINK") -> $(dsh_display_path "$WRAPPER")"

# --- Add conditional PATH guard to detected shell RC -----------------------
IFS=$'\t' read -r SHELL_KIND RC_FILE < <(dsh_detect_shell_rc)
RC_DISPLAY="$(dsh_display_path "$RC_FILE")"
TAG="# dsh-termux"
if dsh_rc_has_path_guard "$BIN_DIR" "$RC_FILE" "$SHELL_KIND"; then
  ui_ok "Shell PATH" "already configured in $RC_DISPLAY ($TAG)"
else
  if [ -f "$RC_FILE" ] && grep -qF "$TAG" "$RC_FILE" 2>/dev/null; then
    path_prompt="Update PATH in $RC_DISPLAY to '$(dsh_display_path "$BIN_DIR")' ($TAG)?"
  else
    path_prompt="Add '$(dsh_display_path "$BIN_DIR")' to PATH in $RC_DISPLAY (tagged $TAG)?"
  fi
  if ask_yes_no "$path_prompt"; then
    if dsh_ensure_path_in_rc "$BIN_DIR" "$RC_FILE" "$SHELL_KIND"; then
      if [ "${DSH_PATH_STATUS:-}" = "updated" ]; then
        ui_ok "Shell PATH" "updated conditional guard in $RC_DISPLAY"
      else
        ui_ok "Shell PATH" "added conditional guard to $RC_DISPLAY"
      fi
      dsh_render_path_snippet "$SHELL_KIND" "$BIN_DIR" "$TAG" | ui_rail
    elif [ "${DSH_PATH_STATUS:-}" = "conflict" ]; then
      ui_warn "Shell PATH" "existing $TAG block in $RC_DISPLAY is customized; update manually:"
      dsh_render_path_snippet "$SHELL_KIND" "$BIN_DIR" "$TAG" | ui_rail >&2
    else
      ui_warn "Shell PATH" "could not write $RC_DISPLAY; add manually:"
      dsh_render_path_snippet "$SHELL_KIND" "$BIN_DIR" "$TAG" | ui_rail >&2
    fi
  else
    ui_info "Shell PATH" "skipped (run $(dsh_display_path "$WRAPPER") directly)"
  fi
fi

if [ "${DSH_SUBSTAGE:-0}" != "1" ]; then
  ui_info "Next" "start a new shell (or 'exec \$SHELL') so 'dsh' resolves."
  ui_info "Try" "dsh --version · dsh web --port ${DSH_WEB_PORT:-3080}"
fi
ui_ok "Launcher" "ready"
