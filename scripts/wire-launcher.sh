#!/data/data/com.termux/files/usr/bin/bash
# wire-launcher.sh — install the `dsh` launcher wrapper + opener and optionally
# start the dsh browser UI.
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
NODE_BIN="$RUNTIME_DIR/node/bin/node"
APP_DIR="${DSH_APP_DIR:-$RUNTIME_DIR/app}"
PORT="${DSH_WEB_PORT:-${PORT:-3080}}"
HOST="${HOST:-127.0.0.1}"
BIN_DIR="${DSH_BIN_DIR:-$HOME/.local/bin}"

echo "==> [wire-launcher] Preparing dsh wrapper + web launch"

if [ ! -x "$NODE_BIN" ]; then
  echo "!! glibc Node not found. Run: bash scripts/install-node.sh" >&2
  exit 1
fi
if [ ! -d "$APP_DIR/node_modules/@deepseek-ai" ]; then
  echo "!! dsh not installed. Run: bash scripts/install-dsh.sh" >&2
  exit 1
fi

# --- Configure Node & bundled glibc ELFs for direct exec -------------------
configure_glibc_node "$NODE_BIN"
configure_glibc_app_binaries "$APP_DIR"

# --- Generate the wrapper --------------------------------------------------
DSH_BIN="$APP_DIR/node_modules/@deepseek-ai/dsh/lib/bin.js"
WRAPPER="$RUNTIME_DIR/bin/dsh"

# `dsh update` shortcut target: prefer the updater bundled inside the runtime
# dir, fall back to this repo copy.
UPDATER="$RUNTIME_DIR/scripts/update.sh"
[ -f "$UPDATER" ] || UPDATER="$BASE_DIR/scripts/update.sh"

write_dsh_wrapper "$WRAPPER" "$NODE_BIN" "$DSH_BIN" "$UPDATER"
echo "    Wrapper written: $WRAPPER"
echo "    Opener written : $RUNTIME_DIR/bin/dsh-open  (\$BROWSER for the web handoff)"

# --- Symlink into bin dir ---------------------------------------------------
mkdir -p "$BIN_DIR"
LINK="$BIN_DIR/dsh"
ln -sf "$WRAPPER" "$LINK"
echo "    Symlinked: $LINK -> $WRAPPER"

# --- Add conditional PATH guard to detected shell RC -----------------------
IFS=$'\t' read -r SHELL_KIND RC_FILE < <(dsh_detect_shell_rc)
RC_DISPLAY="$(dsh_display_path "$RC_FILE")"
TAG="# dsh-termux"
if [ -f "$RC_FILE" ] && grep -qF "$TAG" "$RC_FILE" 2>/dev/null; then
  echo "    $RC_DISPLAY already tagged with $TAG; leaving it unchanged."
else
  if ask_yes_no "Add '$BIN_DIR' to PATH in $RC_DISPLAY (tagged $TAG)?"; then
    if dsh_ensure_path_in_rc "$BIN_DIR" "$RC_FILE" "$SHELL_KIND"; then
      echo "    Appended to $RC_DISPLAY:"
      while IFS= read -r snippet_line; do
        echo "      $snippet_line"
      done < <(dsh_render_path_snippet "$SHELL_KIND" "$BIN_DIR" "$TAG")
    else
      echo "    WARNING: could not write $RC_DISPLAY; add manually:" >&2
      while IFS= read -r snippet_line; do
        echo "      $snippet_line" >&2
      done < <(dsh_render_path_snippet "$SHELL_KIND" "$BIN_DIR" "$TAG")
    fi
  else
    echo "    Skipped PATH setup (you can run the wrapper as '$WRAPPER')."
  fi
fi

echo "    NOTE: start a new shell (or 'source $RC_DISPLAY') so 'dsh' resolves."
echo "    You can now run:  dsh --version   /   dsh web   /   dsh --profile headless ..."

# --- Launch web -------------------------------------------------------------
if ask_yes_no "Start dsh web now on ${HOST}:${PORT}?"; then
  cd "$APP_DIR"
  echo "==> Starting dsh web at http://${HOST}:${PORT} ..."
  echo "    (Keep Termux in the foreground: Android blocks activity launches"
  echo "     from a background app, which would swallow the browser handoff.)"
  exec "$WRAPPER" web --host "$HOST" --port "$PORT"
fi
echo "==> [wire-launcher] Done."