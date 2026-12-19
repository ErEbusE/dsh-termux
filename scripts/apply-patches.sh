#!/data/data/com.termux/files/usr/bin/bash
# apply-patches.sh — apply the Android patches to the installed npm libs.
#
# The patch set lives in lib/patches.sh (DSH_PATCH_SET). They apply to the
# COMPILED lib files inside node_modules (npm packages ship built JS). Adding
# or dropping a patch happens in DSH_PATCH_SET — no edit needed here.
set -euo pipefail

BASE_DIR="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=../lib/common.sh
source "$BASE_DIR/lib/common.sh"
# shellcheck source=../lib/patches.sh
source "$BASE_DIR/lib/patches.sh"

RUNTIME_DIR="${DSH_RUNTIME_DIR:-$HOME/.local/opt/dsh-termux}"
APP_DIR="${DSH_APP_DIR:-$RUNTIME_DIR/app}"
PATCHES="$BASE_DIR/patches"

ui_stage_header "Android Patches"
ui_info "App dir" "$(dsh_display_path "$APP_DIR")"
ui_info "Patch set" "${#DSH_PATCH_SET[@]} patches · project $(tr -d '[:space:]' < "$BASE_DIR/VERSION" 2>/dev/null || echo unknown)"

if [ ! -d "$APP_DIR/node_modules" ]; then
  ui_err "Patches" "No node_modules found in $(dsh_display_path "$APP_DIR")."
  ui_hint "Run: bash scripts/install-dsh.sh"
  exit 1
fi

LOG_ROOT="${TMPDIR:-$HOME/.cache/dsh-termux}"
mkdir -p "$LOG_ROOT"
LOG_DIR="$(mktemp -d "$LOG_ROOT/dsh-apply-patches.XXXXXXXX")"
trap 'rm -rf "$LOG_DIR"' EXIT

if ask_yes_no "Apply the ${#DSH_PATCH_SET[@]} Android patches?"; then
  ui_step "Apply" "Applying Android patches"
  # dsh_apply_patch_set is idempotent and fails loudly on version drift or when
  # git apply skips a patch instead of applying it (see lib/patches.sh).
  apply_log="$LOG_DIR/apply.log"
  if ! dsh_apply_patch_set "$APP_DIR" "$PATCHES" >"$apply_log" 2>&1; then
    ui_err "Patches" "Patching failed. dsh would misbehave on Android without these fixes."
    dump_log_on_error "$apply_log"
    ui_hint "See PATCHES.md to regenerate the failing patch."
    exit 1
  fi
  ui_ok "Patches" "$(dsh_summarize_patch_log "$apply_log")"

  if ! configure_glibc_app_binaries "$APP_DIR" >"$LOG_DIR/elf.log" 2>&1; then
    ui_err "Runtime" "Failed to configure bundled glibc ELFs."
    dump_log_on_error "$LOG_DIR/elf.log"
    exit 1
  fi
  ui_ok "Runtime" "glibc ELFs configured"
else
  ui_warn "Patches" "skipped (patched behaviors may fail on Android)."
fi

if [ "${DSH_SUBSTAGE:-0}" != "1" ]; then
  ui_info "Next" "bash scripts/wire-launcher.sh"
fi
