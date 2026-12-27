#!/data/data/com.termux/files/usr/bin/bash
# install.sh — install the dsh-termux runtime on Termux (arm64).
#
# Self-contained release installer:
#   curl -fsSL https://github.com/ErEbusE/dsh-termux/releases/latest/download/install.sh | bash
set -euo pipefail

REPO="${DSH_REPO:-ErEbusE/dsh-termux}"
RELEASE="${DSH_RELEASE:-latest}"
DSH_ASSUME_YES=0
EXPLICIT_YES=0
NO_MODIFY_PATH="${DSH_NO_MODIFY_PATH:-0}"
PKG=""
MINIMAL=0
DSH_TARGET=""
INTERACTIVE=0
INSTALL_PREFIX="${DSH_RUNTIME_DIR:-$HOME/.local/opt/dsh-termux}"
BIN_DIR="${DSH_BIN_DIR:-$HOME/.local/bin}"
PIPE_MODE=0

# --- Terminal UI core (synced verbatim from lib/common.sh) ------------------
# The block between these markers must stay byte-identical to lib/common.sh's
# dsh-ui-embed block; tests/static.sh fails on drift. install.sh runs standalone
# (curl | bash) before any tarball exists, so it cannot source lib/ from disk yet.
# dsh-ui-embed-begin
# shellcheck disable=SC2034  # read by older lib/common.sh sourced from pre-refactor tarballs
DSH_UI_STYLE=1
USE_COLOR=0
USE_TRUECOLOR=0
if [ -z "${NO_COLOR:-}" ] && [ "${TERM:-}" != "dumb" ] && [ -t 1 ]; then
  USE_COLOR=1
  case "${COLORTERM:-}:${TERM:-}" in
    *truecolor*|*24bit*|*direct*) USE_TRUECOLOR=1 ;;
  esac
fi

DS_BLUE_500="" DS_BLUE_450="" DS_BLUE_300="" DS_ICE=""
DS_TEXT="" DS_SUB="" DS_MUTED="" DS_DIM=""
DS_GREEN="" DS_AMBER="" DS_RED="" BOLD="" NC=""

if [ "$USE_COLOR" = "1" ]; then
  BOLD=$'\033[1m'
  NC=$'\033[0m'
  if [ "$USE_TRUECOLOR" = "1" ]; then
    # DeepSeek Harness official website tokens (deepseek.com/harness)
    DS_BLUE_500=$'\033[38;2;57;100;254m'    # #3964fe
    DS_BLUE_450=$'\033[38;2;86;134;254m'    # #5686fe
    DS_BLUE_300=$'\033[38;2;122;170;255m'   # #7aaaff
    DS_ICE=$'\033[38;2;183;200;254m'        # #b7c8fe
    DS_TEXT=$'\033[38;2;249;250;251m'       # #f9fafb
    DS_SUB=$'\033[38;2;207;211;214m'        # #cfd3d6
    DS_MUTED=$'\033[38;2;129;133;140m'      # #81858c
    DS_DIM=$'\033[38;2;97;102;107m'         # #61666b
    DS_GREEN=$'\033[38;2;65;201;119m'       # #41c977
    DS_AMBER=$'\033[38;2;221;134;41m'       # #dd8629
    DS_RED=$'\033[38;2;250;66;62m'          # #fa423e
  elif [[ "${TERM:-}" == *256color* ]]; then
    DS_BLUE_500=$'\033[38;5;63m'
    DS_BLUE_450=$'\033[38;5;69m'
    DS_BLUE_300=$'\033[38;5;111m'
    DS_ICE=$'\033[38;5;153m'
    DS_TEXT=$'\033[1;37m'
    DS_SUB=$'\033[38;5;252m'
    DS_MUTED=$'\033[38;5;244m'
    DS_DIM=$'\033[38;5;240m'
    DS_GREEN=$'\033[38;5;78m'
    DS_AMBER=$'\033[38;5;214m'
    DS_RED=$'\033[38;5;203m'
  else
    DS_BLUE_500=$'\033[0;34m'
    DS_BLUE_450=$'\033[1;34m'
    DS_BLUE_300=$'\033[0;36m'
    DS_ICE=$'\033[1;36m'
    DS_TEXT=$'\033[1;37m'
    DS_SUB=$'\033[0;37m'
    DS_MUTED=$'\033[0;2m'
    DS_DIM=$'\033[0;2m'
    DS_GREEN=$'\033[0;32m'
    DS_AMBER=$'\033[0;33m'
    DS_RED=$'\033[0;31m'
  fi
fi

TERM_COLS="${COLUMNS:-}"
if [ -z "$TERM_COLS" ] && { [ -t 0 ] || [ -t 1 ] || [ -t 2 ]; } && [ -r /dev/tty ] && command -v stty >/dev/null 2>&1; then
  TERM_COLS="$({ stty size </dev/tty; } 2>/dev/null | awk '{print $2}' || true)"
fi
if [ -z "$TERM_COLS" ] && command -v tput >/dev/null 2>&1; then
  TERM_COLS="$(tput cols 2>/dev/null || true)"
fi
if ! [[ "${TERM_COLS:-}" =~ ^[0-9]+$ ]] || [ "$TERM_COLS" -lt 20 ]; then
  TERM_COLS=60
fi

RULE_WIDTH=$(( TERM_COLS - 4 ))
[ "$RULE_WIDTH" -lt 20 ] && RULE_WIDTH=20
[ "$RULE_WIDTH" -gt 52 ] && RULE_WIDTH=52

RULE_POOL="────────────────────────────────────────────────────────────"

ui_rule() {
  printf '  %s%s%s\n' "$DS_DIM" "${RULE_POOL:0:RULE_WIDTH}" "$NC"
}

ui_header() {
  local subtitle="${1:-dsh-termux}"
  printf '\n'
  if [ "$TERM_COLS" -lt $(( 24 + ${#subtitle} )) ]; then
    printf '  %s◆%s  %s%sDeepSeek Harness%s\n' \
      "$DS_BLUE_450" "$NC" "$BOLD" "$DS_TEXT" "$NC"
    printf '     %s%s%s\n' "$DS_BLUE_300" "$subtitle" "$NC"
  else
    printf '  %s◆%s  %s%sDeepSeek Harness%s  %s·%s  %s%s%s\n' \
      "$DS_BLUE_450" "$NC" "$BOLD" "$DS_TEXT" "$NC" "$DS_DIM" "$NC" "$DS_BLUE_300" "$subtitle" "$NC"
  fi
  if [ "$TERM_COLS" -lt 46 ]; then
    printf '     %sAndroid arm64 · glibc · no root%s\n' "$DS_MUTED" "$NC"
  else
    printf '     %sAndroid arm64 · glibc runtime · zero root%s\n' "$DS_MUTED" "$NC"
  fi
  ui_rule
}

ui_step() {
  printf '  %s▸%s  %s%-11s%s %s%s%s\n' \
    "$DS_BLUE_450" "$NC" "$DS_SUB" "$1" "$NC" "$DS_TEXT" "$2" "$NC"
}

ui_ok() {
  printf '  %s✓%s  %s%-11s%s %s%s%s\n' \
    "$DS_GREEN" "$NC" "$DS_SUB" "$1" "$NC" "$DS_TEXT" "$2" "$NC"
}

ui_info() {
  printf '  %s·%s  %s%-11s%s %s%s%s\n' \
    "$DS_BLUE_300" "$NC" "$DS_MUTED" "$1" "$NC" "$DS_SUB" "$2" "$NC"
}

ui_warn() {
  printf '  %s!%s  %s%-11s%s %s%s%s\n' \
    "$DS_AMBER" "$NC" "$DS_AMBER" "$1" "$NC" "$DS_SUB" "$2" "$NC" >&2
}

ui_err() {
  printf '  %s✕%s  %s%-11s%s %s%s%s\n' \
    "$DS_RED" "$NC" "$DS_RED" "$1" "$NC" "$DS_TEXT" "$2" "$NC" >&2
}

ui_hint() {
  printf '     %s╰%s  %s%s%s\n' "$DS_DIM" "$NC" "$DS_MUTED" "$1" "$NC" >&2
}

# Indent every stdin line under a dim vertical rail (shown as command output).
ui_rail() {
  local line
  while IFS= read -r line || [ -n "$line" ]; do
    [ -n "$line" ] || continue
    printf '     %s│%s  %s%s%s\n' "$DS_DIM" "$NC" "$DS_MUTED" "$line" "$NC"
  done
}

# Replace leading $HOME with ~ for friendly output.
dsh_display_path() {
  local p="${1:-}" home="${HOME:-}"
  while [ "${#home}" -gt 1 ] && [[ "$home" == */ ]]; do
    home="${home%/}"
  done
  if [ -n "$home" ] && [ "$p" = "$home" ]; then
    printf '~'
  elif [ -n "$home" ] && [[ "$p" == "$home/"* ]]; then
    printf '%s/%s' "~" "${p#"$home/"}"
  else
    printf '%s' "$p"
  fi
}

dump_log_on_error() {
  local logfile="$1" line clean
  [ -s "$logfile" ] || return 0
  while IFS= read -r line || [ -n "$line" ]; do
    [ -n "$line" ] || continue
    clean="${line#!! }"
    case "$line" in
      *"!!"*|*"npm error"*|*"ERR!"*|*"curl:"*|*"error:"*|*"FAIL"*)
        printf '     %s│%s  %s%s%s\n' "$DS_DIM" "$NC" "$DS_RED" "$clean" "$NC" >&2 ;;
      *)
        printf '     %s│%s  %s%s%s\n' "$DS_DIM" "$NC" "$DS_MUTED" "$clean" "$NC" >&2 ;;
    esac
  done < "$logfile"
}

# Completion banner: 4-row pixel-block `dsh` mark + metadata column.
ui_brand_banner() {
  local ver="$1" line2="$2" line3="$3"
  if [ "$TERM_COLS" -ge 50 ]; then
    printf '  %s   ▄      ▄   %s  %s│%s  %s%sDeepSeek Harness%s  %sv%s%s\n' \
      "$DS_BLUE_500" "$NC" "$DS_DIM" "$NC" "$BOLD" "$DS_TEXT" "$NC" "$DS_BLUE_300" "$ver" "$NC"
    printf '  %s█▀▀█ █▀▀▀ █▀▀▄%s  %s│%s  %s%s%s\n' \
      "$DS_BLUE_450" "$NC" "$DS_DIM" "$NC" "$DS_TEXT" "$line2" "$NC"
    printf '  %s█░░█ ▀▀▀█ █░░█%s  %s│%s  %s%s%s\n' \
      "$DS_BLUE_300" "$NC" "$DS_DIM" "$NC" "$DS_SUB" "$line3" "$NC"
    printf '  %s▀▀▀▀ ▀▀▀▀ ▀  ▀%s  %s│%s  %sAgent = Model + Harness%s\n' \
      "$DS_ICE" "$NC" "$DS_DIM" "$NC" "$DS_MUTED" "$NC"
  else
    printf '  %s   ▄      ▄   %s\n' "$DS_BLUE_500" "$NC"
    printf '  %s█▀▀█ █▀▀▀ █▀▀▄%s\n' "$DS_BLUE_450" "$NC"
    printf '  %s█░░█ ▀▀▀█ █░░█%s\n' "$DS_BLUE_300" "$NC"
    printf '  %s▀▀▀▀ ▀▀▀▀ ▀  ▀%s\n' "$DS_ICE" "$NC"
    printf '\n'
    printf '  %s%sDeepSeek Harness%s  %sv%s%s\n' "$BOLD" "$DS_TEXT" "$NC" "$DS_BLUE_300" "$ver" "$NC"
    printf '  %s%s%s\n' "$DS_TEXT" "$line2" "$NC"
    printf '  %s%s%s\n' "$DS_SUB" "$line3" "$NC"
    printf '  %sAgent = Model + Harness%s\n' "$DS_MUTED" "$NC"
  fi
}
# dsh-ui-embed-end

usage_plain() {
  cat <<'EOF'
dsh-termux installer — DeepSeek Harness runtime for Termux (Android arm64)

Usage:
  bash install.sh [options]

Options:
  -y, --yes            auto-accept prompts (automatic when piped via curl | bash)
  -r, --release TAG    GitHub release tag to install (default: latest; or $DSH_RELEASE)
  -p, --package FILE   install from a local runtime tarball (offline)
  --minimal            lightweight online install (patch set + Node.js + dsh via npm)
  --dsh TAG|VER        target @deepseek-ai/dsh dist-tag or exact version (with --minimal)
  -i, --interactive    choose dsh version interactively via /dev/tty (with --minimal)
  --prefix DIR         runtime directory (default: ~/.local/opt/dsh-termux)
  --bin DIR            symlink directory for `dsh` (default: ~/.local/bin)
  --no-modify-path     do not modify shell config files (.bashrc, .zshrc, config.fish)
  -h, --help           show this help

Examples:
  curl -fsSL https://github.com/ErEbusE/dsh-termux/releases/latest/download/install.sh | bash
  curl -fsSL https://github.com/ErEbusE/dsh-termux/releases/latest/download/install.sh | bash -s -- --minimal
  curl -fsSL https://github.com/ErEbusE/dsh-termux/releases/latest/download/install.sh | bash -s -- --minimal -i
  curl -fsSL https://github.com/ErEbusE/dsh-termux/releases/download/v3.1.3/install.sh | bash -s -- -r v3.1.3
  bash install.sh -p ./dsh-termux-runtime.tar.gz -y
  bash install.sh --no-modify-path
EOF
}

_inst_wrap_lines() {
  local text="$1" first_prefix="$2" cont_prefix="$3" first_w="$4" cont_w="$5"
  [ "$first_w" -lt 12 ] && first_w=12
  [ "$cont_w" -lt 12 ] && cont_w=12
  local word line="" line_len=0 cur_w="$first_w" prefix="$first_prefix"
  for word in $text; do
    if [ -z "$line" ]; then
      line="$word"
      line_len="${#word}"
    elif [ $(( line_len + 1 + ${#word} )) -le "$cur_w" ]; then
      line+=" $word"
      line_len=$(( line_len + 1 + ${#word} ))
    else
      printf '%s%s%s%s\n' "$prefix" "$DS_MUTED" "$line" "$NC"
      prefix="$cont_prefix"
      cur_w="$cont_w"
      line="$word"
      line_len="${#word}"
    fi
  done
  if [ -n "$line" ]; then
    printf '%s%s%s%s\n' "$prefix" "$DS_MUTED" "$line" "$NC"
  fi
}

usage_opt() {
  local raw_left="$1" styled_left="$2" desc="$3" pad_len pad right_col cont_pad max_w
  max_w=$(( TERM_COLS - 1 ))
  [ "$max_w" -lt 24 ] && max_w=24
  if [ "$TERM_COLS" -lt 80 ]; then
    printf '  %s\n' "$styled_left"
    _inst_wrap_lines "$desc" "    " "    " $(( max_w - 4 )) $(( max_w - 4 ))
    printf '\n'
  else
    pad_len=$(( 21 - ${#raw_left} ))
    [ "$pad_len" -lt 2 ] && pad_len=2
    pad="$(printf '%*s' "$pad_len" "")"
    right_col=$(( 4 + ${#raw_left} + pad_len ))
    cont_pad="$(printf '%*s' "$right_col" "")"
    printf '    %s%s' "$styled_left" "$pad"
    _inst_wrap_lines "$desc" "" "$cont_pad" $(( max_w - right_col )) $(( max_w - right_col ))
  fi
}

usage_styled() {
  ui_header "Installer Help"
  printf '  %s▸%s %s%sUsage%s\n' "$DS_BLUE_450" "$NC" "$BOLD" "$DS_TEXT" "$NC"
  printf '    %s%sbash install.sh%s %s[%s%soptions%s%s]%s\n\n' \
    "$BOLD" "$DS_TEXT" "$NC" "$DS_DIM" "$NC" "$DS_ICE" "$NC" "$DS_DIM" "$NC"

  printf '  %s▸%s %s%sOptions%s\n' "$DS_BLUE_450" "$NC" "$BOLD" "$DS_TEXT" "$NC"
  usage_opt "-y, --yes" \
    "${DS_BLUE_300}-y${DS_DIM},${NC} ${DS_BLUE_300}--yes${NC}" \
    "auto-accept prompts (automatic when piped via curl | bash)"
  usage_opt "-r, --release TAG" \
    "${DS_BLUE_300}-r${DS_DIM},${NC} ${DS_BLUE_300}--release${NC} ${DS_ICE}TAG${NC}" \
    "GitHub release tag to install (default: latest; or \$DSH_RELEASE)"
  usage_opt "-p, --package FILE" \
    "${DS_BLUE_300}-p${DS_DIM},${NC} ${DS_BLUE_300}--package${NC} ${DS_ICE}FILE${NC}" \
    "install from a local runtime tarball (offline)"
  usage_opt "--minimal" \
    "${DS_BLUE_300}--minimal${NC}" \
    "lightweight online install (patch set + Node.js + dsh via npm)"
  usage_opt "--dsh TAG|VER" \
    "${DS_BLUE_300}--dsh${NC} ${DS_ICE}TAG|VER${NC}" \
    "target @deepseek-ai/dsh dist-tag or exact version (with --minimal)"
  usage_opt "-i, --interactive" \
    "${DS_BLUE_300}-i${DS_DIM},${NC} ${DS_BLUE_300}--interactive${NC}" \
    "choose dsh version interactively via /dev/tty (with --minimal)"
  usage_opt "--prefix DIR" \
    "${DS_BLUE_300}--prefix${NC} ${DS_ICE}DIR${NC}" \
    "runtime directory (default: ~/.local/opt/dsh-termux)"
  usage_opt "--bin DIR" \
    "${DS_BLUE_300}--bin${NC} ${DS_ICE}DIR${NC}" \
    "symlink directory for dsh (default: ~/.local/bin)"
  usage_opt "--no-modify-path" \
    "${DS_BLUE_300}--no-modify-path${NC}" \
    "do not modify shell config files (.bashrc, .zshrc, config.fish)"
  usage_opt "-h, --help" \
    "${DS_BLUE_300}-h${DS_DIM},${NC} ${DS_BLUE_300}--help${NC}" \
    "show this help"

  [ "$TERM_COLS" -ge 80 ] && printf '\n'
  printf '  %s▸%s %s%sExamples%s\n' "$DS_BLUE_450" "$NC" "$BOLD" "$DS_TEXT" "$NC"
  printf '    %scurl -fsSL%s %shttps://github.com/%s/releases/latest/download/install.sh%s %s|%s %sbash%s\n' \
    "$DS_TEXT" "$NC" "$DS_BLUE_300" "$REPO" "$NC" "$DS_DIM" "$NC" "$DS_TEXT" "$NC"
  printf '    %sbash install.sh%s %s-p%s %s./dsh-termux-runtime.tar.gz%s %s-y%s\n' \
    "$DS_TEXT" "$NC" "$DS_BLUE_300" "$NC" "$DS_ICE" "$NC" "$DS_BLUE_300" "$NC"
  printf '    %sbash install.sh%s %s--no-modify-path%s\n' \
    "$DS_TEXT" "$NC" "$DS_BLUE_300" "$NC"
  local max_w=$(( TERM_COLS - 1 )) docs_url="https://github.com/${REPO}" styled_docs
  [ "$max_w" -lt 24 ] && max_w=24
  styled_docs=$'\033]8;;'"${docs_url}"$'\033\\'"${DS_BLUE_300}"$'\033[4m'"${docs_url}"$'\033[24m'"${NC}"$'\033]8;;\033\\'
  if [ $(( 8 + ${#docs_url} )) -gt "$max_w" ]; then
    printf '\n  %sDocs:%s\n    %s\n\n' "$DS_MUTED" "$NC" "$styled_docs"
  else
    printf '\n  %sDocs:%s %s\n\n' "$DS_MUTED" "$NC" "$styled_docs"
  fi
}

usage() {
  if [ "$USE_COLOR" = "1" ] && [ -t 1 ]; then
    usage_styled
  else
    usage_plain
  fi
}

while [ $# -gt 0 ]; do
  case "$1" in
    -y|--yes) DSH_ASSUME_YES=1; EXPLICIT_YES=1 ;;
    -r|--release)
      [ $# -ge 2 ] || { ui_err "Usage" "-r/--release requires a tag"; ui_hint "Run 'bash install.sh -h' for usage."; exit 2; }
      RELEASE="$2"; shift ;;
    -p|--package)
      [ $# -ge 2 ] || { ui_err "Usage" "-p/--package requires a file path"; ui_hint "Run 'bash install.sh -h' for usage."; exit 2; }
      PKG="$2"; shift ;;
    --minimal)
      MINIMAL=1 ;;
    --dsh)
      [ $# -ge 2 ] || { ui_err "Usage" "--dsh requires a dist-tag or version (e.g. alpha or 0.4.0-alpha.2)"; ui_hint "Run 'bash install.sh -h' for usage."; exit 2; }
      DSH_TARGET="$2"; shift ;;
    -i|--interactive)
      INTERACTIVE=1 ;;
    --prefix)
      [ $# -ge 2 ] || { ui_err "Usage" "--prefix requires a directory"; ui_hint "Run 'bash install.sh -h' for usage."; exit 2; }
      INSTALL_PREFIX="$2"; shift ;;
    --bin)
      [ $# -ge 2 ] || { ui_err "Usage" "--bin requires a directory"; ui_hint "Run 'bash install.sh -h' for usage."; exit 2; }
      BIN_DIR="$2"; shift ;;
    --no-modify-path)
      NO_MODIFY_PATH=1 ;;
    -h|--help)
      usage; exit 0 ;;
    *)
      ui_err "Usage" "unknown option: $1"
      ui_hint "Run 'bash install.sh -h' for usage."
      exit 1 ;;
  esac
  shift
done

if [ "$MINIMAL" = "1" ] && [ -n "$PKG" ]; then
  ui_err "Usage" "--minimal cannot be combined with -p/--package"
  exit 2
fi
if [ -n "$DSH_TARGET" ] && [ "$MINIMAL" != "1" ]; then
  ui_err "Usage" "--dsh requires --minimal"
  exit 2
fi
if [ "$INTERACTIVE" = "1" ] && [ "$MINIMAL" != "1" ]; then
  ui_err "Usage" "-i/--interactive requires --minimal"
  exit 2
fi
if [ "$INTERACTIVE" = "1" ] && [ "$EXPLICIT_YES" = "1" ]; then
  ui_err "Usage" "-i/--interactive cannot be combined with -y/--yes"
  exit 2
fi
if [ "$INTERACTIVE" = "1" ] && [ -n "$DSH_TARGET" ]; then
  ui_err "Usage" "-i/--interactive cannot be combined with --dsh"
  exit 2
fi

if [ ! -t 0 ] && [ "$DSH_ASSUME_YES" != "1" ]; then
  DSH_ASSUME_YES=1
  PIPE_MODE=1
fi

# Normalize trailing slashes and validate paths before touching disk or sourcing anything.
strip_trailing_slashes() {
  local p="$1"
  while [ "${#p}" -gt 1 ] && [[ "$p" == */ ]]; do
    p="${p%/}"
  done
  printf '%s' "$p"
}

validate_install_path() {
  local label="$1" p="$2" reject_root="${3:-0}"
  if [ -z "$p" ] || [[ ! "$p" =~ ^/ ]]; then
    ui_err "Usage" "$label must be an absolute path starting with '/': '$p'"
    exit 2
  fi
  if [ "$reject_root" = "1" ] && [ "$p" = "/" ]; then
    ui_err "Usage" "$label cannot be '/'"
    exit 2
  fi
  if [[ "$p" =~ [[:space:]] ]]; then
    ui_err "Usage" "$label must not contain whitespace: '$p'"
    exit 2
  fi
  case "$p" in
    *'$'*|*'`'*|*'"'*|*'\'*)
      ui_err "Usage" "$label must not contain shell metacharacters (\$ \` \" \\): '$p'"
      exit 2 ;;
  esac
}

INSTALL_PREFIX="$(strip_trailing_slashes "$INSTALL_PREFIX")"
BIN_DIR="$(strip_trailing_slashes "$BIN_DIR")"
validate_install_path "--prefix" "$INSTALL_PREFIX" 1
validate_install_path "--bin" "$BIN_DIR" 0

# --prefix is replaced as a whole, even for piped installs with auto-yes.
check_install_target() {
  local dir="$1" entries
  if [ ! -L "$dir" ]; then
    [ -e "$dir" ] || return 0
    if [ -d "$dir" ]; then
      if [ -f "$dir/lib/common.sh" ] && [ -f "$dir/scripts/update.sh" ] &&
         [ -f "$dir/app/node_modules/@deepseek-ai/dsh/lib/bin.js" ]; then
        return 0
      fi
      if entries="$(ls -Ab -- "$dir")" && [ -z "$entries" ]; then return 0; fi
    fi
  fi
  ui_err "Install" "Refusing to replace $dir. Choose a dedicated, empty --prefix directory."
  exit 1
}
check_install_target "$INSTALL_PREFIX"

# Standalone confirmation prompt used BEFORE extracting/sourcing lib/common.sh.
install_confirm() {
  local prompt="$1" default="${2:-yes}" ans hint="Y/n"
  if [ "${DSH_ASSUME_YES:-0}" = "1" ]; then
    printf '  %s·%s  %s%-11s%s %s%s%s\n' \
      "$DS_BLUE_300" "$NC" "$DS_MUTED" "Auto-yes" "$NC" \
      "$DS_MUTED" "$prompt" "$NC"
    [ "$default" = "yes" ]
    return $?
  fi
  [ "$default" = "yes" ] || hint="y/N"
  while :; do
    printf '  %s?%s  %s%s%s %s[%s]:%s ' \
      "$DS_BLUE_450" "$NC" "$DS_TEXT" "$prompt" "$NC" \
      "$DS_MUTED" "$hint" "$NC"
    if ! read -r ans; then
      ui_err "Input" "Unexpected EOF while waiting for confirmation (pass -y for non-interactive mode)."
      return 1
    fi
    case "${ans,,}" in
      "" ) [ "$default" = "yes" ]; return $? ;;
      y|yes ) return 0 ;;
      n|no ) return 1 ;;
      * ) ui_warn "Input" "Please answer y or n." ;;
    esac
  done
}

# --- Unified temp workspace & cursor cleanup ---------------------------------
WORK_DIR=""
STAGED_PREFIX=""
SWAP_DIR=""
SWAP_PENDING=0
DOWNLOAD_CURL_PID=""
CURSOR_HIDDEN=0

cleanup() {
  if [ -n "${DOWNLOAD_CURL_PID:-}" ]; then
    kill "$DOWNLOAD_CURL_PID" 2>/dev/null || true
    wait "$DOWNLOAD_CURL_PID" 2>/dev/null || true
    DOWNLOAD_CURL_PID=""
  fi
  if [ "$CURSOR_HIDDEN" = "1" ]; then
    printf '\033[?25h' >&2 2>/dev/null || true
    CURSOR_HIDDEN=0
  fi
  if [ "$SWAP_PENDING" = 1 ]; then
    if [ ! -e "$STAGED_PREFIX" ]; then
      mv -T "$INSTALL_PREFIX" "$STAGED_PREFIX" || ui_err "Install" "Cannot move failed runtime out of $INSTALL_PREFIX."
    fi
    if [ -d "$BACKUP_PREFIX" ]; then
      if [ ! -e "$INSTALL_PREFIX" ] && mv -T "$BACKUP_PREFIX" "$INSTALL_PREFIX"; then
        ui_info "Install" "Restored previous installation."
      else
        ui_err "Install" "Restore the previous installation manually from $BACKUP_PREFIX."
      fi
    fi
  fi
  if [ -n "$SWAP_DIR" ]; then
    rm -rf "$SWAP_DIR/new"
    rmdir "$SWAP_DIR" 2>/dev/null || true
  fi
  if [ -n "${WORK_DIR:-}" ] && [ -d "$WORK_DIR" ]; then
    rm -rf "$WORK_DIR"
    WORK_DIR=""
  fi
}
trap 'cleanup' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# --- Download progress helpers -----------------------------------------------
BAR_FULL="■■■■■■■■■■■■■■■■■■■■■■■■■■■■■■■■■■■■■■■■"
BAR_EMPTY="････････････････････････････････････････"

ui_format_mb() {
  local b="${1:-0}"
  printf '%d.%d' "$(( b / 1048576 ))" "$(( (b % 1048576) * 10 / 1048576 ))"
}

ui_progress_bar() {
  local bytes="$1" length="$2"
  [ "$length" -gt 0 ] || return 0

  local width=$(( TERM_COLS - 26 ))
  [ "$width" -lt 16 ] && width=16
  [ "$width" -gt 36 ] && width=36

  local percent=$(( bytes * 100 / length ))
  [ "$percent" -gt 100 ] && percent=100
  local on=$(( percent * width / 100 ))
  local off=$(( width - on ))

  local bar=""
  if [ "$USE_TRUECOLOR" = "1" ] && [ "$on" -gt 0 ]; then
    local b1=$(( width / 3 ))
    local b2=$(( width * 2 / 3 ))
    local main_on="$on" has_tip=0
    if [ "$on" -lt "$width" ]; then
      main_on=$(( on - 1 ))
      has_tip=1
    fi
    local n1=0 n2=0 n3=0
    if [ "$main_on" -gt 0 ]; then
      n1="$main_on"
      [ "$n1" -gt "$b1" ] && n1="$b1"
      if [ "$main_on" -gt "$b1" ]; then
        n2=$(( main_on - b1 ))
        local max2=$(( b2 - b1 ))
        [ "$n2" -gt "$max2" ] && n2="$max2"
      fi
      if [ "$main_on" -gt "$b2" ]; then
        n3=$(( main_on - b2 ))
      fi
    fi
    [ "$n1" -gt 0 ] && bar+="${DS_BLUE_500}${BAR_FULL:0:n1}"
    [ "$n2" -gt 0 ] && bar+="${DS_BLUE_450}${BAR_FULL:0:n2}"
    [ "$n3" -gt 0 ] && bar+="${DS_BLUE_300}${BAR_FULL:0:n3}"
    [ "$has_tip" -eq 1 ] && bar+="${DS_ICE}■"
  elif [ "$on" -gt 0 ]; then
    bar="${DS_BLUE_450}${BAR_FULL:0:on}"
  fi
  [ "$off" -gt 0 ] && bar+="${DS_DIM}${BAR_EMPTY:0:off}"

  local cur_mb tot_mb
  cur_mb="$(ui_format_mb "$bytes")"
  tot_mb="$(ui_format_mb "$length")"
  printf '\r     %s%s  %s%3d%%%s  %s%s/%s MB%s\033[K' \
    "$bar" "$NC" "$DS_TEXT" "$percent" "$NC" "$DS_MUTED" "$cur_mb" "$tot_mb" "$NC" >&2
}

ui_download_spinner() {
  local idx="$1" bytes="$2"
  local frames=("⠋" "⠙" "⠹" "⠸" "⠼" "⠴" "⠦" "⠧" "⠇" "⠏")
  local glyph="${frames[idx % 10]}"
  if [ "$bytes" -gt 0 ]; then
    local cur_mb
    cur_mb="$(ui_format_mb "$bytes")"
    printf '\r     %s%s%s  %sDownloading... %s MB%s\033[K' \
      "$DS_BLUE_450" "$glyph" "$NC" "$DS_MUTED" "$cur_mb" "$NC" >&2
  else
    printf '\r     %s%s%s  %sConnecting to GitHub Releases...%s\033[K' \
      "$DS_BLUE_450" "$glyph" "$NC" "$DS_MUTED" "$NC" >&2
  fi
}

file_size_bytes() {
  local sz=""
  sz="$(stat -c '%s' "$1" 2>/dev/null || true)"
  if ! [[ "$sz" =~ ^[0-9]+$ ]]; then
    sz="$(wc -c < "$1" 2>/dev/null | tr -dc '0-9' || true)"
  fi
  printf '%s' "${sz:-0}"
}

install_sha256_file() {
  local file="$1"
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$file" | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$file" | awk '{print $1}'
  else
    echo "!! neither sha256sum nor shasum found in PATH" >&2
    return 1
  fi
}

install_verify_download_sha256() {
  local file="$1" asset_name="$2" sums_url="$3" work="$4"
  local sums_file http_code curl_rc expected actual
  sums_file="$work/SHA256SUMS"
  rm -f "$sums_file"
  curl_rc=0
  http_code="$(curl -sSL --retry 2 --retry-delay 2 --connect-timeout 15 --max-time 60 \
    -o "$sums_file" -w '%{http_code}' "$sums_url" 2>/dev/null)" || curl_rc=$?
  if [ "$http_code" = "404" ]; then
    rm -f "$sums_file"
    if [ "${DSH_REQUIRE_CHECKSUM:-0}" = "1" ]; then
      echo "!! SHA256SUMS not published at $sums_url (DSH_REQUIRE_CHECKSUM=1)" >&2
      return 1
    fi
    echo "WARNING: SHA256SUMS not published for this release; skipping checksum verification (set DSH_REQUIRE_CHECKSUM=1 to enforce)." >&2
    return 2
  fi
  if [ "$curl_rc" -ne 0 ] || [ "$http_code" != "200" ]; then
    rm -f "$sums_file"
    echo "!! failed to fetch SHA256SUMS from $sums_url (curl rc=$curl_rc, HTTP ${http_code:-unknown})" >&2
    return 1
  fi
  expected="$(awk -v f="$asset_name" '$2 == f || $2 == ("*" f) { print $1; exit }' "$sums_file")"
  if ! [[ "$expected" =~ ^[0-9a-fA-F]{64}$ ]]; then
    echo "!! SHA256SUMS missing valid SHA-256 entry for $asset_name" >&2
    return 1
  fi
  actual="$(install_sha256_file "$file")" || return 1
  if [ "${actual,,}" != "${expected,,}" ]; then
    echo "!! SHA-256 mismatch for $asset_name" >&2
    echo "   expected: $expected" >&2
    echo "   actual  : $actual" >&2
    return 1
  fi
  echo "    SHA-256 verified: $actual"
  return 0
}

download_with_progress() {
  local url="$1" output="$2"
  local headers="${output}.headers"
  local errfile="${output}.err"
  : > "$headers"
  : > "$errfile"

  printf '\033[?25l' >&2
  CURSOR_HIDDEN=1

  curl -fsL --retry 3 --retry-delay 2 --connect-timeout 15 \
    -D "$headers" "$url" > "$output" 2>"$errfile" &
  DOWNLOAD_CURL_PID=$!

  local length=0 bytes=0 tick=0
  while kill -0 "$DOWNLOAD_CURL_PID" 2>/dev/null; do
    length="$(grep -i '^content-length:' "$headers" 2>/dev/null | tail -n 1 | tr -dc '0-9' || true)"
    [ -n "$length" ] || length=0
    if [ -f "$output" ]; then
      bytes="$(file_size_bytes "$output")"
    else
      bytes=0
    fi
    if [ "$length" -gt 0 ]; then
      ui_progress_bar "$bytes" "$length"
    else
      ui_download_spinner "$tick" "$bytes"
      tick=$(( tick + 1 ))
    fi
    sleep 0.1 2>/dev/null || sleep 1
  done

  local ret=0
  wait "$DOWNLOAD_CURL_PID" || ret=$?
  DOWNLOAD_CURL_PID=""

  if [ "$ret" -eq 0 ]; then
    bytes="$(file_size_bytes "$output")"
    if [ "$bytes" -gt 0 ]; then
      ui_progress_bar "$bytes" "$bytes"
    fi
    printf '\n' >&2
  else
    printf '\r\033[K' >&2
  fi

  printf '\033[?25h' >&2
  CURSOR_HIDDEN=0

  return "$ret"
}

# --- Opening header & Preflight ----------------------------------------------
ui_header "Termux Installer"

ARCH="$(uname -m)"
if [ "$ARCH" != "aarch64" ] && [ "$ARCH" != "arm64" ]; then
  ui_err "Preflight" "Only arm64/aarch64 devices are supported (detected: $ARCH)."
  exit 1
fi

missing_tools=()
command -v grun >/dev/null 2>&1 || missing_tools+=("glibc-runner")
command -v patchelf >/dev/null 2>&1 || missing_tools+=("patchelf")
command -v tar >/dev/null 2>&1 || missing_tools+=("tar")
if [ -z "$PKG" ]; then
  command -v curl >/dev/null 2>&1 || missing_tools+=("curl")
fi
if [ "${#missing_tools[@]}" -gt 0 ]; then
  ui_err "Preflight" "Missing required Termux tools: ${missing_tools[*]}"
  ui_hint "Install with: pkg install glibc-repo && pkg install glibc glibc-runner"
  exit 1
fi

ui_ok "Preflight" "arm64 · glibc-runner · patchelf · tar"

if [ "$PIPE_MODE" = "1" ]; then
  ui_info "Mode" "pipe install (auto-accept enabled)"
fi

if [ -f "$INSTALL_PREFIX/VERSION" ]; then
  INSTALLED_PROJ_VER="$(tr -d '[:space:]' < "$INSTALL_PREFIX/VERSION" 2>/dev/null || true)"
  INSTALLED_DSH_VER=""
  if [ -f "$INSTALL_PREFIX/app/node_modules/@deepseek-ai/dsh/package.json" ]; then
    INSTALLED_DSH_VER="$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' \
      "$INSTALL_PREFIX/app/node_modules/@deepseek-ai/dsh/package.json" 2>/dev/null | head -n 1 || true)"
  fi
  if [ -n "$INSTALLED_PROJ_VER" ]; then
    ui_info "Installed" "v${INSTALLED_PROJ_VER}${INSTALLED_DSH_VER:+ (dsh ${INSTALLED_DSH_VER})}"
  fi
fi

if [ "$MINIMAL" = "1" ]; then
  ui_info "Target" "minimal ($RELEASE -> $(dsh_display_path "$INSTALL_PREFIX"))"
  [ -n "$DSH_TARGET" ] && ui_info "dsh spec" "$DSH_TARGET"
elif [ -n "$PKG" ]; then
  ui_info "Target" "local tarball -> $(dsh_display_path "$INSTALL_PREFIX")"
else
  ui_info "Target" "$RELEASE -> $(dsh_display_path "$INSTALL_PREFIX")"
fi
ui_info "Bin dir" "$(dsh_display_path "$BIN_DIR")"

# --- Resolve tarball (explicit -p only, never hijack $PWD) -------------------
DL_BASE="${TMPDIR:-$HOME/.cache/dsh-termux}"
mkdir -p "$DL_BASE"
WORK_DIR="$(mktemp -d "$DL_BASE/dsh-install.XXXXXXXX")"

PREFIX_PARENT="$(dirname "$INSTALL_PREFIX")"
mkdir -p "$PREFIX_PARENT"
SWAP_DIR="$(mktemp -d "$PREFIX_PARENT/.dsh-install.XXXXXXXX")"
STAGED_PREFIX="$SWAP_DIR/new"
BACKUP_PREFIX="$SWAP_DIR/old"

if [ "$MINIMAL" = "1" ]; then
  if [ "$INTERACTIVE" = "1" ] && [ ! -t 0 ] && [ ! -r /dev/tty ]; then
    ui_err "Input" "-i/--interactive requires a readable /dev/tty when piped."
    exit 1
  fi

  ASSET="dsh-termux-patches.tar.gz"
  if [ "$RELEASE" = "latest" ]; then
    URL="https://github.com/$REPO/releases/latest/download/$ASSET"
    SUMS_URL="https://github.com/$REPO/releases/latest/download/SHA256SUMS"
  else
    URL="https://github.com/$REPO/releases/download/$RELEASE/$ASSET"
    SUMS_URL="https://github.com/$REPO/releases/download/$RELEASE/SHA256SUMS"
  fi
  DOWNLOADED="$WORK_DIR/$ASSET"
  ui_step "Download" "$ASSET ($RELEASE)"
  if ! curl -fL --retry 3 --retry-delay 2 --connect-timeout 15 --max-time 60 -sS \
    -o "$DOWNLOADED" "$URL" 2>"${DOWNLOADED}.err"; then
    ui_err "Download" "Failed to download $ASSET ($RELEASE)"
    dump_log_on_error "${DOWNLOADED}.err"
    ui_hint "Check network or tag '$RELEASE', or use the default bundled install."
    exit 1
  fi
  ui_ok "Downloaded" "$ASSET ($(file_size_bytes "$DOWNLOADED") B)"

  verify_rc=0
  install_verify_download_sha256 "$DOWNLOADED" "$ASSET" "$SUMS_URL" "$WORK_DIR" >"$WORK_DIR/verify.log" 2>&1 || verify_rc=$?
  case "$verify_rc" in
    0) ui_ok "Verified" "$ASSET (SHA-256 OK)" ;;
    2) ui_warn "Verify" "SHA256SUMS not published for $RELEASE; skipping checksum check" ;;
    *)
      ui_err "Verify" "Checksum verification failed for $ASSET"
      dump_log_on_error "$WORK_DIR/verify.log"
      exit 1 ;;
  esac

  TAR_LIST="$WORK_DIR/tar.list"
  if ! tar -tzf "$DOWNLOADED" > "$TAR_LIST" 2>"$WORK_DIR/tar.err"; then
    ui_err "Tarball" "Invalid or corrupted patchset tarball: $ASSET"
    dump_log_on_error "$WORK_DIR/tar.err"
    exit 1
  fi
  for req in "lib/common.sh" "lib/patches.sh" "scripts/update.sh" "patches/apply.mjs" "patches/rules.mjs" "VERSION" "NODE_VERSION"; do
    if ! grep -Eq "^(\./)?${req}$" "$TAR_LIST"; then
      ui_err "Tarball" "Patchset tarball is missing required entry: $req"
      exit 1
    fi
  done

  if ! install_confirm "Install dsh-termux (minimal) into $(dsh_display_path "$INSTALL_PREFIX")?"; then
    ui_info "Status" "Aborted by user."
    exit 1
  fi

  mkdir -p "$WORK_DIR/lib" "$STAGED_PREFIX"
  tar -xzf "$DOWNLOADED" -C "$WORK_DIR" lib/common.sh
  # shellcheck source=../lib/common.sh
  source "$WORK_DIR/lib/common.sh"

  if ! tar -xzf "$DOWNLOADED" -C "$STAGED_PREFIX"; then
    ui_err "Extract" "Failed to unpack patchset tarball."
    exit 1
  fi
  if ! declare -F dsh_node_archive_name >/dev/null 2>&1 || ! grep -qF 'DSH_BOOTSTRAP_INSTALL' "$STAGED_PREFIX/scripts/update.sh" 2>/dev/null; then
    ui_err "Version" "Release '${RELEASE}' patchset does not support --minimal bootstrap."
    ui_hint "Use a newer release tag, or install without --minimal."
    exit 1
  fi
  ui_ok "Extracted" "skeleton -> $(dsh_display_path "$STAGED_PREFIX")"

  TARGET_NODE_VER="${DSH_NODE_VERSION:-$(tr -d '[:space:]' < "$STAGED_PREFIX/NODE_VERSION" 2>/dev/null || true)}"
  TARGET_NODE_VER="${TARGET_NODE_VER#v}"
  if [ -z "$TARGET_NODE_VER" ] || ! validate_node_version "$TARGET_NODE_VER" >/dev/null 2>&1; then
    ui_err "Node.js" "Unsupported Node.js version '${TARGET_NODE_VER}' (required: ${DSH_NODE_VERSION_REQ})."
    exit 1
  fi
  NODE_ARCHIVE="$(dsh_node_archive_name "$TARGET_NODE_VER")"
  if [[ "$NODE_ARCHIVE" == *.tar.gz ]]; then
    ui_info "Node.js" "xz not found; using .tar.gz fallback (install xz-utils for smaller downloads)"
  fi
  ui_step "Node.js" "Downloading v${TARGET_NODE_VER} (${DSH_NODE_MIRROR:-https://nodejs.org/dist})"
  if ! dsh_download_and_verify_node "$TARGET_NODE_VER" "$WORK_DIR" >"$WORK_DIR/node-dl.log" 2>&1; then
    ui_err "Node.js" "Failed to download or verify Node.js v${TARGET_NODE_VER}."
    dump_log_on_error "$WORK_DIR/node-dl.log"
    ui_hint "You can set DSH_NODE_MIRROR=<mirror> and retry."
    exit 1
  fi
  ui_ok "Verified" "${NODE_ARCHIVE} (SHA-256 OK)"

  ui_step "Node.js" "Configuring glibc Node.js v${TARGET_NODE_VER}..."
  if ! dsh_stage_and_swap_node "$WORK_DIR" "$WORK_DIR/$NODE_ARCHIVE" "$TARGET_NODE_VER" \
    "$STAGED_PREFIX/node.new.$$" "$STAGED_PREFIX/node" 0 >"$WORK_DIR/node-swap.log" 2>&1; then
    ui_err "Node.js" "Failed to stage or configure Node.js v${TARGET_NODE_VER}."
    dump_log_on_error "$WORK_DIR/node-swap.log"
    exit 1
  fi
  ui_ok "Node.js" "v${TARGET_NODE_VER} ready"

  MINIMAL_DEFAULT_SPEC="highest"
  if [ -z "$DSH_TARGET" ]; then
    CHANNELS_URL="${DSH_VERIFIED_CHANNELS_URL:-https://raw.githubusercontent.com/$REPO/upstream-notes/VERIFIED_CHANNELS}"
    CHANNELS_BODY="$(curl -fsSL --connect-timeout 5 --max-time 8 "$CHANNELS_URL" 2>/dev/null || true)"
    REC_VER="$(printf '%s\n' "$CHANNELS_BODY" | sed -n 's/^DSH_RECOMMENDED=//p' | tr -d '\r' | head -n 1 || true)"
    if [ -n "$REC_VER" ] && _dsh_semver_parts "$REC_VER" >/dev/null 2>&1; then
      MINIMAL_DEFAULT_SPEC="$REC_VER"
    else
      RELEASE_PIN=""
      if [ -f "$STAGED_PREFIX/DSH_VERSION" ]; then
        RELEASE_PIN="$(tr -d '[:space:]' < "$STAGED_PREFIX/DSH_VERSION")"
        RELEASE_PIN="${RELEASE_PIN#@deepseek-ai/dsh@}"
      fi
      if _dsh_semver_parts "$RELEASE_PIN" >/dev/null 2>&1; then
        MINIMAL_DEFAULT_SPEC="$RELEASE_PIN"
        ui_warn "Channels" "Verified list unavailable; using release pin $RELEASE_PIN."
      else
        ui_warn "Channels" "No verified list or release pin; falling back to npm dist-tags."
      fi
    fi
  fi

  upd_args=()
  if [ -n "$DSH_TARGET" ]; then
    if _dsh_semver_parts "$DSH_TARGET" >/dev/null 2>&1; then
      upd_args+=(-v "$DSH_TARGET")
    else
      upd_args+=(-t "$DSH_TARGET")
    fi
  fi
  MINIMAL_INTERACTIVE=0
  if [ "$INTERACTIVE" = "1" ]; then
    MINIMAL_INTERACTIVE=1
  elif [ "$DSH_ASSUME_YES" != "1" ] && [ -z "$DSH_TARGET" ]; then
    MINIMAL_INTERACTIVE=1
  fi
  if [ "$MINIMAL_INTERACTIVE" != "1" ]; then
    upd_args+=(-y)
  fi

  if [ "$MINIMAL_INTERACTIVE" = "1" ] && [ ! -t 0 ]; then
    DSH_BOOTSTRAP_INSTALL=1 DSH_SUBSTAGE=1 \
      DSH_RUNTIME_DIR="$STAGED_PREFIX" DSH_APP_DIR="$STAGED_PREFIX/app" \
      DSH_BIN_DIR="$BIN_DIR" DSH_DEFAULT_SPEC="$MINIMAL_DEFAULT_SPEC" \
      bash "$STAGED_PREFIX/scripts/update.sh" "${upd_args[@]}" < /dev/tty || exit 1
  else
    DSH_BOOTSTRAP_INSTALL=1 DSH_SUBSTAGE=1 \
      DSH_RUNTIME_DIR="$STAGED_PREFIX" DSH_APP_DIR="$STAGED_PREFIX/app" \
      DSH_BIN_DIR="$BIN_DIR" DSH_DEFAULT_SPEC="$MINIMAL_DEFAULT_SPEC" \
      bash "$STAGED_PREFIX/scripts/update.sh" "${upd_args[@]}" || exit 1
  fi
else
  if [ -z "$PKG" ]; then
    ASSET="dsh-termux-runtime.tar.gz"
    if [ "$RELEASE" = "latest" ]; then
      URL="https://github.com/$REPO/releases/latest/download/$ASSET"
    else
      URL="https://github.com/$REPO/releases/download/$RELEASE/$ASSET"
    fi
    DOWNLOADED="$WORK_DIR/$ASSET"
    ui_step "Download" "$ASSET ($RELEASE)"

    if [ -t 2 ] && [ "${TERM:-}" != "dumb" ]; then
      if ! download_with_progress "$URL" "$DOWNLOADED"; then
        ui_err "Download" "Failed to download $ASSET ($RELEASE)"
        dump_log_on_error "${DOWNLOADED}.err"
        ui_hint "Check network or tag '$RELEASE', or pass -p <tarball>."
        exit 1
      fi
    else
      if ! curl -fL --retry 3 --retry-delay 2 --connect-timeout 15 -sS -o "$DOWNLOADED" "$URL" 2>"${DOWNLOADED}.err"; then
        ui_err "Download" "Failed to download $ASSET ($RELEASE)"
        dump_log_on_error "${DOWNLOADED}.err"
        ui_hint "Check network or tag '$RELEASE', or pass -p <tarball>."
        exit 1
      fi
    fi

    FINAL_BYTES="$(file_size_bytes "$DOWNLOADED")"
    ui_ok "Downloaded" "$ASSET ($(ui_format_mb "$FINAL_BYTES") MB)"

    if [ "$RELEASE" = "latest" ]; then
      SUMS_URL="https://github.com/$REPO/releases/latest/download/SHA256SUMS"
    else
      SUMS_URL="https://github.com/$REPO/releases/download/$RELEASE/SHA256SUMS"
    fi
    verify_rc=0
    install_verify_download_sha256 "$DOWNLOADED" "$ASSET" "$SUMS_URL" "$WORK_DIR" >"$WORK_DIR/verify.log" 2>&1 || verify_rc=$?
    case "$verify_rc" in
      0) ui_ok "Verified" "$ASSET (SHA-256 OK)" ;;
      2) ui_warn "Verify" "SHA256SUMS not published for $RELEASE; skipping checksum check" ;;
      *)
        ui_err "Verify" "Checksum verification failed for $ASSET"
        dump_log_on_error "$WORK_DIR/verify.log"
        exit 1 ;;
    esac
    PKG="$DOWNLOADED"
  fi

  if [ ! -f "$PKG" ]; then
    ui_err "Tarball" "Runtime tarball not found: $PKG"
    ui_hint "Pass a valid file path with -p <tarball>, or omit -p to download from GitHub."
    exit 1
  fi
  PKG="$(cd "$(dirname "$PKG")" && pwd)/$(basename "$PKG")"

  # --- Validate tarball before touching $INSTALL_PREFIX ------------------------
  TAR_LIST="$WORK_DIR/tar.list"
  if ! tar -tzf "$PKG" > "$TAR_LIST" 2>"$WORK_DIR/tar.err"; then
    ui_err "Tarball" "Invalid or corrupted runtime tarball: $(dsh_display_path "$PKG")"
    dump_log_on_error "$WORK_DIR/tar.err"
    exit 1
  fi
  for req in "lib/common.sh" "node/bin/node" "app/node_modules/@deepseek-ai/dsh/lib/bin.js"; do
    if ! grep -Eq "^(\./)?${req}$" "$TAR_LIST"; then
      ui_err "Tarball" "Runtime tarball is missing required entry: $req"
      exit 1
    fi
  done

  # Confirm BEFORE extracting or sourcing any code from the tarball.
  if ! install_confirm "Install dsh-termux into $(dsh_display_path "$INSTALL_PREFIX")?"; then
    ui_info "Status" "Aborted by user."
    exit 1
  fi

  # --- Extract shared helpers into temp dir (do not touch $INSTALL_PREFIX yet) -
  mkdir -p "$WORK_DIR/lib" "$STAGED_PREFIX"
  tar -xzf "$PKG" -C "$WORK_DIR" lib/common.sh
  # shellcheck source=../lib/common.sh
  source "$WORK_DIR/lib/common.sh"

  ui_step "Extract" "Unpacking runtime into staging directory ..."
  if ! tar -xzf "$PKG" -C "$STAGED_PREFIX"; then
    ui_err "Extract" "Failed to unpack runtime tarball."
    exit 1
  fi
  ui_ok "Extracted" "$(dsh_display_path "$STAGED_PREFIX")"
fi

STAGED_NODE_BIN="$STAGED_PREFIX/node/bin/node"
STAGED_APP_DIR="$STAGED_PREFIX/app"
STAGED_DSH_BIN="$STAGED_APP_DIR/node_modules/@deepseek-ai/dsh/lib/bin.js"

if [ ! -x "$STAGED_NODE_BIN" ]; then
  ui_err "Runtime" "Missing node binary in archive: node/bin/node"
  exit 1
fi
if [ ! -f "$STAGED_DSH_BIN" ]; then
  ui_err "Runtime" "Missing dsh entry in archive: app/node_modules/@deepseek-ai/dsh/lib/bin.js"
  exit 1
fi

# --- Configure direct-exec ELF interpreters before swapping into $INSTALL_PREFIX
ui_step "Runtime" "Configuring glibc direct-exec & launcher..."
if ! configure_glibc_node "$STAGED_NODE_BIN" >"$WORK_DIR/runtime.log" 2>&1; then
  ui_err "Runtime" "Failed to configure glibc Node for direct exec."
  dump_log_on_error "$WORK_DIR/runtime.log"
  exit 1
fi
if ! configure_glibc_app_binaries "$STAGED_APP_DIR" >"$WORK_DIR/app-elf.log" 2>&1; then
  ui_err "Runtime" "Failed to configure bundled glibc ELFs."
  dump_log_on_error "$WORK_DIR/app-elf.log"
  exit 1
fi

check_install_target "$INSTALL_PREFIX"
SWAP_PENDING=1
if [ -e "$INSTALL_PREFIX" ]; then
  if ! mv -T "$INSTALL_PREFIX" "$BACKUP_PREFIX"; then
    ui_err "Install" "Failed to back up existing $(dsh_display_path "$INSTALL_PREFIX")."
    exit 1
  fi
fi
if ! mv -T "$STAGED_PREFIX" "$INSTALL_PREFIX"; then
  ui_err "Install" "Failed to swap runtime into $(dsh_display_path "$INSTALL_PREFIX")."
  exit 1
fi

NODE_BIN="$INSTALL_PREFIX/node/bin/node"
APP_DIR="$INSTALL_PREFIX/app"
DSH_BIN="$APP_DIR/node_modules/@deepseek-ai/dsh/lib/bin.js"

# Re-source the newly installed common.sh so wrapper emission uses the bundled copy.
# shellcheck source=../lib/common.sh
source "$INSTALL_PREFIX/lib/common.sh"

WRAPPER="$INSTALL_PREFIX/bin/dsh"
write_dsh_wrapper "$WRAPPER" "$NODE_BIN" "$DSH_BIN" "$INSTALL_PREFIX/scripts/update.sh" "$BIN_DIR"
if ! DSH_VER="$(bash "$WRAPPER" --version 2>"$WORK_DIR/launcher.log" | tr -d '\r')" ||
   [[ -z "${DSH_VER//[[:space:]]/}" || "$DSH_VER" = unknown ]]; then
  ui_err "Launcher" "dsh --version failed; installation aborted."
  dump_log_on_error "$WORK_DIR/launcher.log"
  exit 1
fi
SWAP_PENDING=0
rm -rf "$BACKUP_PREFIX"
ui_ok "Launcher" "$(dsh_display_path "$WRAPPER") (+ dsh-open)"

# --- Symlink -----------------------------------------------------------------
mkdir -p "$BIN_DIR"
LINK="$BIN_DIR/dsh"
SKIP_LINK=0
if [ -L "$LINK" ] && [ "$(readlink "$LINK" 2>/dev/null || true)" = "$WRAPPER" ]; then
  ln -sf "$WRAPPER" "$LINK"
  ui_ok "Symlink" "$(dsh_display_path "$LINK") -> $(dsh_display_path "$WRAPPER")"
else
  if [ -e "$LINK" ] || [ -L "$LINK" ]; then
    if [ -L "$LINK" ] && [ "$DSH_ASSUME_YES" = "1" ]; then
      ui_info "Symlink" "replacing existing link -> $(readlink "$LINK" 2>/dev/null || true)"
    fi
    if ! ask_yes_no "Replace existing $(dsh_display_path "$LINK")?"; then
      ui_info "Symlink" "skipped (run '$(dsh_display_path "$WRAPPER")' directly)"
      SKIP_LINK=1
    fi
  fi
  if [ "$SKIP_LINK" != "1" ]; then
    ln -sf "$WRAPPER" "$LINK"
    ui_ok "Symlink" "$(dsh_display_path "$LINK") -> $(dsh_display_path "$WRAPPER")"
  fi
fi

# --- Conditional Shell PATH guard --------------------------------------------
PATH_ADDED=0
RC_DISPLAY="$(dsh_display_path "$HOME/.bashrc")"
if [ "$NO_MODIFY_PATH" = "1" ]; then
  ui_info "Shell PATH" "skipped (--no-modify-path)"
elif declare -F dsh_ensure_path_in_rc >/dev/null 2>&1; then
  IFS=$'\t' read -r SHELL_KIND RC_FILE < <(dsh_detect_shell_rc)
  RC_DISPLAY="$(dsh_display_path "$RC_FILE")"
  if declare -F dsh_rc_has_path_guard >/dev/null 2>&1 && dsh_rc_has_path_guard "$BIN_DIR" "$RC_FILE" "$SHELL_KIND"; then
    ui_ok "Shell PATH" "already configured in $RC_DISPLAY (# dsh-termux)"
  elif ! declare -F dsh_rc_has_path_guard >/dev/null 2>&1 && [ -f "$RC_FILE" ] && grep -qF "# dsh-termux" "$RC_FILE" 2>/dev/null; then
    ui_ok "Shell PATH" "already configured in $RC_DISPLAY (# dsh-termux)"
  elif [ -f "$RC_FILE" ] && grep -qF "# dsh-termux" "$RC_FILE" 2>/dev/null; then
    ui_warn "Shell PATH" "existing # dsh-termux block in $RC_DISPLAY points to another path; update manually:"
    dsh_render_path_snippet "$SHELL_KIND" "$BIN_DIR" | ui_rail >&2
  elif ask_yes_no "Add '$(dsh_display_path "$BIN_DIR")' to PATH in $RC_DISPLAY (tagged # dsh-termux)?"; then
    if dsh_ensure_path_in_rc "$BIN_DIR" "$RC_FILE" "$SHELL_KIND"; then
      if [ "${DSH_PATH_STATUS:-}" = "added" ]; then
        PATH_ADDED=1
        ui_ok "Shell PATH" "added conditional guard to $RC_DISPLAY"
      else
        ui_ok "Shell PATH" "already configured in $RC_DISPLAY (# dsh-termux)"
      fi
    elif [ "${DSH_PATH_STATUS:-}" = "mismatch" ]; then
      ui_warn "Shell PATH" "existing # dsh-termux block in $RC_DISPLAY points to another path; update manually:"
      dsh_render_path_snippet "$SHELL_KIND" "$BIN_DIR" | ui_rail >&2
    else
      ui_warn "Shell PATH" "could not write $RC_DISPLAY — add manually:"
      dsh_render_path_snippet "$SHELL_KIND" "$BIN_DIR" | ui_rail >&2
    fi
  else
    ui_info "Shell PATH" "skipped (run '$(dsh_display_path "$WRAPPER")' directly)"
  fi
else
  # Backward-compatibility fallback when installing older pre-2.0.4 tarballs
  # whose bundled lib/common.sh predates dsh_ensure_path_in_rc.
  BASHRC="$HOME/.bashrc"
  TAG="# dsh-termux"
  if [ -f "$BASHRC" ] && grep -qF "$TAG" "$BASHRC" 2>/dev/null; then
    ui_ok "Shell PATH" "already configured in ~/.bashrc ($TAG)"
  elif ask_yes_no "Add '$(dsh_display_path "$BIN_DIR")' to PATH in ~/.bashrc (tagged $TAG)?"; then
    # shellcheck disable=SC2016
    printf '\n%s\ncase ":$PATH:" in\n  *":%s:"*) ;;\n  *) export PATH="%s:$PATH" ;;\nesac\n' \
      "$TAG" "$BIN_DIR" "$BIN_DIR" >> "$BASHRC"
    PATH_ADDED=1
    ui_ok "Shell PATH" "added conditional guard to ~/.bashrc"
  fi
fi

# --- Completion screen ------------------------------------------------------
PROJ_VER="$(tr -d '[:space:]' < "$INSTALL_PREFIX/VERSION" 2>/dev/null || echo unknown)"
NODE_VER="$(run_glibc_node "$NODE_BIN" --version 2>/dev/null | tr -d '\r' || echo unknown)"

print_completion() {
  printf '\n'
  ui_rule
  printf '\n'
  ui_brand_banner "$PROJ_VER" "dsh $DSH_VER · Node $NODE_VER" "Termux · Android arm64 (glibc)"
  printf '\n'

  local legacy_prefix="$HOME/.local/opt/dsh-termux-runtime"
  if [ -d "$legacy_prefix" ] && [ "$INSTALL_PREFIX" != "$legacy_prefix" ]; then
    printf '  %s!%s  %sLegacy runtime found at %s%s\n' \
      "$DS_AMBER" "$NC" "$DS_SUB" "$(dsh_display_path "$legacy_prefix")" "$NC"
    printf '     %sRemove after verifying: rm -rf %s%s\n\n' "$DS_MUTED" "$legacy_prefix" "$NC"
  fi

  printf '  %sTo start:%s\n\n' "$DS_MUTED" "$NC"
  if [ "$PATH_ADDED" = "1" ] || [[ ":$PATH:" != *":$BIN_DIR:"* ]]; then
    printf '    %sexec $SHELL%s            %s# reload PATH (or: source %s)%s\n' \
      "$DS_TEXT" "$NC" "$DS_MUTED" "$RC_DISPLAY" "$NC"
  fi
  printf '    %sdsh --version%s          %s# verify installation%s\n' "$DS_TEXT" "$NC" "$DS_MUTED" "$NC"
  printf '    %sdsh web --port 3080%s    %s# launch local Web UI%s\n' "$DS_TEXT" "$NC" "$DS_MUTED" "$NC"
  printf '    %sdsh update%s             %s# check & update dsh%s\n' "$DS_TEXT" "$NC" "$DS_MUTED" "$NC"
  printf '    %sdsh update notes%s       %s# view what'\''s new%s\n' "$DS_TEXT" "$NC" "$DS_MUTED" "$NC"
  printf '\n'
  printf '  %sTip: keep Termux in foreground for '\''dsh web'\'' browser launch.%s\n' "$DS_MUTED" "$NC"
  printf '  %sDocs:%s %shttps://github.com/%s%s\n\n' "$DS_MUTED" "$NC" "$DS_BLUE_300" "$REPO" "$NC"
}

print_completion
