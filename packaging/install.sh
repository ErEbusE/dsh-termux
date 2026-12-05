#!/data/data/com.termux/files/usr/bin/bash
# install.sh — install the dsh-termux runtime on Termux (arm64).
#
# Self-contained release installer:
#   curl -fsSL https://github.com/ErEbusE/dsh-termux/releases/latest/download/install.sh | bash -s -- -y
set -euo pipefail

REPO="${DSH_REPO:-ErEbusE/dsh-termux}"
RELEASE="${DSH_RELEASE:-latest}"
DSH_ASSUME_YES=0
PKG=""
PREFIX="${DSH_RUNTIME_DIR:-$HOME/.local/opt/dsh-termux}"
BIN_DIR="${DSH_BIN_DIR:-$HOME/.local/bin}"

usage() {
  cat <<'EOF'
install.sh — install the dsh-termux runtime on Termux (arm64).

Usage:
  bash install.sh [options]

Options:
  -y, --yes            auto-accept prompts (required when piping curl | bash)
  -r, --release TAG    GitHub release tag to install (default: latest; or $DSH_RELEASE)
  -p, --package FILE   install from a local runtime tarball (offline)
  --prefix DIR         runtime directory (default: ~/.local/opt/dsh-termux)
  --bin DIR            symlink directory for `dsh` (default: ~/.local/bin)
  -h, --help           show this help

Examples:
  curl -fsSL https://github.com/ErEbusE/dsh-termux/releases/latest/download/install.sh | bash -s -- -y
  bash install.sh -r v2.0.0 -y
  bash install.sh -p ./dsh-termux-runtime.tar.gz -y
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    -y|--yes) DSH_ASSUME_YES=1 ;;
    -r|--release)
      [ $# -ge 2 ] || { echo "install.sh: -r/--release needs a tag" >&2; exit 2; }
      RELEASE="$2"; shift ;;
    -p|--package)
      [ $# -ge 2 ] || { echo "install.sh: -p/--package needs a file path" >&2; exit 2; }
      PKG="$2"; shift ;;
    --prefix)
      [ $# -ge 2 ] || { echo "install.sh: --prefix needs a directory" >&2; exit 2; }
      PREFIX="$2"; shift ;;
    --bin)
      [ $# -ge 2 ] || { echo "install.sh: --bin needs a directory" >&2; exit 2; }
      BIN_DIR="$2"; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "install.sh: unknown option: $1" >&2; usage >&2; exit 1 ;;
  esac
  shift
done

# --- Preflight ---------------------------------------------------------------
ARCH="$(uname -m)"
if [ "$ARCH" != "aarch64" ] && [ "$ARCH" != "arm64" ]; then
  echo "!! Only arm64/aarch64 devices are supported (detected: $ARCH)." >&2
  exit 1
fi

if [ ! -t 0 ] && [ "$DSH_ASSUME_YES" != "1" ]; then
  echo "!! Pipe mode requires -y:" >&2
  echo "   curl -fsSL https://github.com/$REPO/releases/latest/download/install.sh | bash -s -- -y" >&2
  exit 1
fi

missing_tools=()
command -v grun >/dev/null 2>&1 || missing_tools+=("glibc-runner")
command -v patchelf >/dev/null 2>&1 || missing_tools+=("patchelf")
command -v tar >/dev/null 2>&1 || missing_tools+=("tar")
if [ "${#missing_tools[@]}" -gt 0 ]; then
  echo "!! Missing required Termux tools: ${missing_tools[*]}" >&2
  echo "   Install with:  pkg install glibc-repo && pkg install glibc glibc-runner" >&2
  exit 1
fi

# --- Resolve tarball (explicit -p only, never hijack $PWD) -------------------
DOWNLOADED=""
cleanup() {
  if [ -n "$DOWNLOADED" ] && [ -f "$DOWNLOADED" ]; then
    rm -f "$DOWNLOADED"
  fi
}
trap cleanup EXIT

if [ -z "$PKG" ]; then
  ASSET="dsh-termux-runtime.tar.gz"
  if [ "$RELEASE" = "latest" ]; then
    URL="https://github.com/$REPO/releases/latest/download/$ASSET"
  else
    URL="https://github.com/$REPO/releases/download/$RELEASE/$ASSET"
  fi
  echo "==> Downloading $ASSET ($RELEASE) ..."
  echo "    $URL"
  DL_DIR="${TMPDIR:-$HOME/.cache/dsh-termux}"
  mkdir -p "$DL_DIR"
  DOWNLOADED="$(mktemp "$DL_DIR/runtime.XXXXXXXX.tar.gz")"
  if ! curl -fL --retry 3 --retry-delay 2 -o "$DOWNLOADED" "$URL"; then
    echo "!! Download failed. Check network or tag '$RELEASE', or pass -p <tarball>." >&2
    exit 1
  fi
  PKG="$DOWNLOADED"
fi

if [ ! -f "$PKG" ]; then
  echo "!! Runtime tarball not found: $PKG" >&2
  exit 1
fi
PKG="$(cd "$(dirname "$PKG")" && pwd)/$(basename "$PKG")"

echo "==> dsh-termux installer"
echo "    tarball : $PKG"
echo "    prefix  : $PREFIX"
echo "    bin dir : $BIN_DIR"

# --- Extract shared helpers first (single source of truth in lib/common.sh) --
mkdir -p "$PREFIX"
tar -xzf "$PKG" -C "$PREFIX" lib/common.sh
# shellcheck source=../lib/common.sh
source "$PREFIX/lib/common.sh"

if ! ask_yes_no "Install dsh-termux into $PREFIX?"; then
  rm -rf "${PREFIX:?}/lib"
  rmdir "$PREFIX" 2>/dev/null || true
  echo "Aborted."
  exit 1
fi

echo "==> Extracting runtime into $PREFIX ..."
tar -tzf "$PKG" | sed 's|^\./||' | cut -d/ -f1 | sort -u \
  | while read -r member; do
      case "$member" in
        ""|"."|".."|/*|../*|*/../*) continue ;;
      esac
      rm -rf "${PREFIX:?}/$member"
    done
tar -xzf "$PKG" -C "$PREFIX"

NODE_BIN="$PREFIX/node/bin/node"
APP_DIR="$PREFIX/app"
DSH_BIN="$APP_DIR/node_modules/@deepseek-ai/dsh/lib/bin.js"

[ -x "$NODE_BIN" ] || { echo "!! Missing node binary: $NODE_BIN" >&2; exit 1; }
[ -f "$DSH_BIN" ]  || { echo "!! Missing dsh entry: $DSH_BIN" >&2; exit 1; }

# --- Configure direct-exec ELF interpreters + launcher -----------------------
configure_glibc_node "$NODE_BIN"
configure_glibc_app_binaries "$APP_DIR"

WRAPPER="$PREFIX/bin/dsh"
write_dsh_wrapper "$WRAPPER" "$NODE_BIN" "$DSH_BIN" "$PREFIX/scripts/update.sh"
echo "    Launcher : $WRAPPER"
echo "    Opener   : $PREFIX/bin/dsh-open"

# --- Symlink + PATH ----------------------------------------------------------
mkdir -p "$BIN_DIR"
LINK="$BIN_DIR/dsh"
SKIP_LINK=0
if [ -e "$LINK" ] || [ -L "$LINK" ]; then
  if ! ask_yes_no "Replace existing $LINK?"; then
    echo "    Skipped symlink; run directly via '$WRAPPER'."
    SKIP_LINK=1
  fi
fi
if [ "$SKIP_LINK" != "1" ]; then
  ln -sf "$WRAPPER" "$LINK"
  echo "    Symlink  : $LINK -> $WRAPPER"
fi

BASHRC="$HOME/.bashrc"
TAG="# dsh-termux"
if ! grep -qF "$TAG" "$BASHRC" 2>/dev/null; then
  if ask_yes_no "Add '$BIN_DIR' to PATH in ~/.bashrc (tagged $TAG)?"; then
    printf '\n%s\nexport PATH="%s:$PATH"\n' "$TAG" "$BIN_DIR" >> "$BASHRC"
    echo "    PATH     : added $BIN_DIR to ~/.bashrc"
  fi
fi

# --- Self-check & summary ----------------------------------------------------
PROJ_VER="$(tr -d '[:space:]' < "$PREFIX/VERSION" 2>/dev/null || echo unknown)"
NODE_VER="$(run_glibc_node "$NODE_BIN" --version 2>/dev/null | tr -d '\r' || echo unknown)"
DSH_VER="$(bash "$WRAPPER" --version 2>/dev/null | tr -d '\r' || echo unknown)"

echo
echo "==> Install complete."
echo "    dsh-termux : v${PROJ_VER}"
echo "    Node.js    : ${NODE_VER}"
echo "    dsh        : ${DSH_VER}"
LEGACY_PREFIX="$HOME/.local/opt/dsh-termux-runtime"
if [ -d "$LEGACY_PREFIX" ] && [ "$PREFIX" != "$LEGACY_PREFIX" ]; then
  echo "    Note       : legacy runtime found at $LEGACY_PREFIX"
  echo "                 remove after verifying:  rm -rf $LEGACY_PREFIX"
fi
echo
echo "    Open a new shell (or run 'source ~/.bashrc'), then:"
echo "      dsh --version"
echo "      dsh web --port 3080"
