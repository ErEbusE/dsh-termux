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

echo "==> [apply-patches] Applying Android patches"

if [ ! -d "$APP_DIR/node_modules" ]; then
  echo "!! No node_modules found in $APP_DIR. Run: bash scripts/install-dsh.sh" >&2
  exit 1
fi

if ask_yes_no "Apply the ${#DSH_PATCH_SET[@]} Android patches?"; then
  # dsh_apply_patch_set is idempotent and fails loudly on version drift or when
  # git apply skips a patch instead of applying it (see lib/patches.sh).
  if ! dsh_apply_patch_set "$APP_DIR" "$PATCHES"; then
    echo "!! Patching failed. dsh would misbehave on Android without these fixes" >&2
    echo "   (session saves, the write tool, sandboxed temp writes); see PATCHES.md" >&2
    echo "   to regenerate the failing patch." >&2
    exit 1
  fi
  configure_glibc_app_binaries "$APP_DIR"
else
  echo "    Skipped (note: patched behaviors may fail on Android)."
fi

echo "==> [apply-patches] Done. Next: scripts/wire-launcher.sh"