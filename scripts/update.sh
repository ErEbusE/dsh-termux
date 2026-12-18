#!/data/data/com.termux/files/usr/bin/bash
# update.sh — update dsh or refresh the dsh-termux patch set.
# help-begin
#
# Usage:
#   dsh update [-t TAG | -v VER] [-y]            Update dsh from npm (interactive if no -t/-v)
#   dsh update node [-v VER] [--from PATH] [-y]  Update bundled glibc Node.js binary
#   dsh update patches [--from PATH] [--force]   Refresh and re-apply patches only (no npm)
#   dsh update check                             Check local vs remote versions (read-only)
#   dsh update -h                                Show this help
#
# Subcommands:
#   (default)       Refresh the patch set if a newer dsh-termux release exists,
#                   upgrade Node.js if below requirement, then install the chosen
#                   @deepseek-ai/dsh version (>= floor), re-apply Android patches,
#                   configure glibc ELFs, and rewrite the `dsh` launcher.
#   node            Download (or load via `--from`) a glibc linux-arm64 Node.js
#                   archive, verify SHA-256 and version requirement, configure
#                   its ELF interpreter, and atomically replace `node/`.
#   patches         Refresh lib/ + scripts/update.sh + patches/ + VERSION from
#                   the latest GitHub release (or local --from dir/tar.gz) and
#                   re-apply patches to the installed dsh without touching npm.
#   check           Print installed vs available versions of dsh-termux and dsh,
#                   plus local Node.js compatibility, without modifying anything.
#
# Flags:
#   -t, --tag TAG       npm dist-tag to install (e.g. latest, next, alpha)
#   -v, --version VER   exact dsh or Node.js version (e.g. 0.3.0-rc.4 / 24.23.0)
#   -y, --yes           auto-accept prompts (defaults to `latest` / pinned NODE_VERSION)
#   --from PATH         local dir or archive for `node` or `patches` (offline)
#   --force             with `node` or `patches`: reinstall / re-apply even when unchanged
#   -h, --help          show this help
# help-end
set -euo pipefail

BASE_DIR="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=../lib/common.sh
source "$BASE_DIR/lib/common.sh"
# shellcheck source=../lib/patches.sh
source "$BASE_DIR/lib/patches.sh"

RUNTIME_DIR="${DSH_RUNTIME_DIR:-$HOME/.local/opt/dsh-termux}"
NODE_ROOT="$RUNTIME_DIR/node"
NODE_BIN="$NODE_ROOT/bin/node"
NPM_CLI="$NODE_ROOT/lib/node_modules/npm/bin/npm-cli.js"
APP_DIR="${DSH_APP_DIR:-$RUNTIME_DIR/app}"
PATCHES_DIR="$BASE_DIR/patches"
BIN_DIR="${DSH_BIN_DIR:-$HOME/.local/bin}"
REPO="${DSH_REPO:-ErEbusE/dsh-termux}"

# npm's arborist can OOM at the ~2GB default V8 heap on arm64.
export NODE_OPTIONS="${NODE_OPTIONS:+$NODE_OPTIONS }--max-old-space-size=4096"

# --- Adaptive terminal styling (DeepSeek Harness palette) --------------------
DSH_UI_STYLE=1
USE_COLOR=0
USE_TRUECOLOR=0
if [ -z "${NO_COLOR:-}" ] && [ "${TERM:-}" != "dumb" ] && { [ -t 1 ] || [ -t 2 ]; }; then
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
if [ -z "$TERM_COLS" ] && command -v tput >/dev/null 2>&1; then
  TERM_COLS="$(tput cols 2>/dev/null || true)"
fi
if ! [[ "${TERM_COLS:-}" =~ ^[0-9]+$ ]] || [ "$TERM_COLS" -lt 20 ]; then
  TERM_COLS=60
fi

RULE_WIDTH=$(( TERM_COLS - 4 ))
[ "$RULE_WIDTH" -lt 36 ] && RULE_WIDTH=36
[ "$RULE_WIDTH" -gt 52 ] && RULE_WIDTH=52

RULE_POOL="────────────────────────────────────────────────────────────"

ui_rule() {
  printf '  %s%s%s\n' "$DS_DIM" "${RULE_POOL:0:RULE_WIDTH}" "$NC"
}

ui_header() {
  local subtitle="${1:-Updater}"
  printf '\n'
  printf '  %s◆%s  %s%sDeepSeek Harness%s  %s·%s  %s%s%s\n' \
    "$DS_BLUE_450" "$NC" "$BOLD" "$DS_TEXT" "$NC" "$DS_DIM" "$NC" "$DS_BLUE_300" "$subtitle" "$NC"
  printf '     %sAndroid arm64 · glibc runtime · zero root%s\n' "$DS_MUTED" "$NC"
  ui_rule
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

ui_display_path() {
  if declare -F dsh_display_path >/dev/null 2>&1; then
    dsh_display_path "$1"
  else
    printf '%s' "$1"
  fi
}

dump_log_on_error() {
  local logfile="$1" line clean
  [ -s "$logfile" ] || return 0
  while IFS= read -r line; do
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

dump_warn_text() {
  local text="$1" line trimmed
  [ -n "$text" ] || return 0
  while IFS= read -r line; do
    trimmed="${line#"${line%%[![:space:]]*}"}"
    [ -n "$trimmed" ] || continue
    case "$trimmed" in
      WARNING:*)
        printf '     %s│%s  %s%s%s\n' "$DS_DIM" "$NC" "$DS_AMBER" "${trimmed#WARNING: }" "$NC" >&2 ;;
      *)
        printf '     %s│%s  %s%s%s\n' "$DS_DIM" "$NC" "$DS_MUTED" "$trimmed" "$NC" >&2 ;;
    esac
  done <<< "$text"
}

# --- Unified temp cleanup & Braille spinner runner ---------------------------
CLEANUP_DIRS=()
SPINNER_PID=""
CURSOR_HIDDEN=0
LAST_ELAPSED=0

make_work_dir() {
  local var_name="$1" prefix="${2:-update}" tmp_root dir
  tmp_root="${TMPDIR:-$HOME/.cache/dsh-termux}"
  mkdir -p "$tmp_root"
  dir="$(mktemp -d "$tmp_root/dsh-${prefix}.XXXXXXXX")"
  CLEANUP_DIRS+=("$dir")
  printf -v "$var_name" '%s' "$dir"
}

cleanup() {
  if [ -n "${SPINNER_PID:-}" ]; then
    kill "$SPINNER_PID" 2>/dev/null || true
    wait "$SPINNER_PID" 2>/dev/null || true
    SPINNER_PID=""
  fi
  if [ "$CURSOR_HIDDEN" = "1" ]; then
    { printf '\r\033[K\033[?25h' >&4; exec 4>&-; } 2>/dev/null || true
    CURSOR_HIDDEN=0
  fi
  local d
  for d in "${CLEANUP_DIRS[@]}"; do
    [ -n "$d" ] && [ -d "$d" ] && rm -rf "$d"
  done
  CLEANUP_DIRS=()
}
trap 'cleanup' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

run_with_spinner() {
  local msg="$1" logfile="$2"
  shift 2
  local start_sec=$SECONDS ret=0

  if [ -t 2 ] && [ "${TERM:-}" != "dumb" ]; then
    exec 4>&2
    printf '\033[?25l' >&4
    CURSOR_HIDDEN=1

    "$@" >"$logfile" 2>&1 &
    SPINNER_PID=$!

    local frames=("⠋" "⠙" "⠹" "⠸" "⠼" "⠴" "⠦" "⠧" "⠇" "⠏")
    local tick=0 elapsed=0 glyph=""
    while kill -0 "$SPINNER_PID" 2>/dev/null; do
      glyph="${frames[tick % 10]}"
      elapsed=$(( SECONDS - start_sec ))
      if [ "$elapsed" -gt 0 ]; then
        printf '\r  %s%s%s  %s%s%s  %s%ds%s\033[K' \
          "$DS_BLUE_450" "$glyph" "$NC" "$DS_MUTED" "$msg" "$NC" "$DS_DIM" "$elapsed" "$NC" >&4
      else
        printf '\r  %s%s%s  %s%s%s\033[K' \
          "$DS_BLUE_450" "$glyph" "$NC" "$DS_MUTED" "$msg" "$NC" >&4
      fi
      tick=$(( tick + 1 ))
      sleep 0.1 2>/dev/null || sleep 1
    done

    wait "$SPINNER_PID" || ret=$?
    SPINNER_PID=""

    printf '\r\033[K\033[?25h' >&4
    exec 4>&-
    CURSOR_HIDDEN=0
  else
    "$@" >"$logfile" 2>&1 || ret=$?
  fi

  LAST_ELAPSED=$(( SECONDS - start_sec ))
  return "$ret"
}

print_completion() {
  local proj_ver="$1" transition="$2" meta_line="$3" mode="$4"
  printf '\n'
  ui_rule
  printf '\n'
  if [ "$TERM_COLS" -ge 50 ]; then
    printf '  %s   ▄      ▄   %s  %s│%s  %s%sDeepSeek Harness%s  %sv%s%s\n' \
      "$DS_BLUE_500" "$NC" "$DS_DIM" "$NC" "$BOLD" "$DS_TEXT" "$NC" "$DS_BLUE_300" "$proj_ver" "$NC"
    printf '  %s█▀▀█ █▀▀▀ █▀▀▄%s  %s│%s  %s%s%s\n' \
      "$DS_BLUE_450" "$NC" "$DS_DIM" "$NC" "$DS_TEXT" "$transition" "$NC"
    printf '  %s█░░█ ▀▀▀█ █░░█%s  %s│%s  %s%s%s\n' \
      "$DS_BLUE_300" "$NC" "$DS_DIM" "$NC" "$DS_SUB" "$meta_line" "$NC"
    printf '  %s▀▀▀▀ ▀▀▀▀ ▀  ▀%s  %s│%s  %sAgent = Model + Harness%s\n' \
      "$DS_ICE" "$NC" "$DS_DIM" "$NC" "$DS_MUTED" "$NC"
  else
    printf '  %s   ▄      ▄   %s\n' "$DS_BLUE_500" "$NC"
    printf '  %s█▀▀█ █▀▀▀ █▀▀▄%s\n' "$DS_BLUE_450" "$NC"
    printf '  %s█░░█ ▀▀▀█ █░░█%s\n' "$DS_BLUE_300" "$NC"
    printf '  %s▀▀▀▀ ▀▀▀▀ ▀  ▀%s\n' "$DS_ICE" "$NC"
    printf '\n'
    printf '  %s%sDeepSeek Harness%s  %sv%s%s\n' "$BOLD" "$DS_TEXT" "$NC" "$DS_BLUE_300" "$proj_ver" "$NC"
    printf '  %s%s%s\n' "$DS_TEXT" "$transition" "$NC"
    printf '  %s%s%s\n' "$DS_SUB" "$meta_line" "$NC"
    printf '  %sAgent = Model + Harness%s\n' "$DS_MUTED" "$NC"
  fi
  printf '\n'

  local cmd="${DSH_CMD_NAME:-dsh}"
  if [ "$mode" = "dsh" ]; then
    printf '  %sTo start:%s\n\n' "$DS_MUTED" "$NC"
    printf '    %s%s --version%s          %s# verify updated version%s\n' "$DS_TEXT" "$cmd" "$NC" "$DS_MUTED" "$NC"
    printf '    %s%s web --port %s%s    %s# launch local Web UI%s\n' \
      "$DS_TEXT" "$cmd" "${DSH_WEB_PORT:-3080}" "$NC" "$DS_MUTED" "$NC"
    printf '\n'
    printf '  %sNote: restart any running '\''%s web'\'' to use the new version.%s\n\n' "$DS_MUTED" "$cmd" "$NC"
  elif [ "$mode" = "node" ]; then
    printf '  %sNode.js updated. Restart any running '\''%s web'\'' to use the new runtime.%s\n\n' "$DS_MUTED" "$cmd" "$NC"
  else
    printf '  %sPatch set refreshed. Restart any running '\''%s web'\'' to pick up changes.%s\n\n' "$DS_MUTED" "$cmd" "$NC"
  fi
}

# --- Argument parsing --------------------------------------------------------
ORIG_ARGV=("$@")
SUBCMD="dsh"
DSH_ASSUME_YES=0
SPEC=""
TAG=""
FROM_PATH=""
FORCE=0

highlight_inline_code() {
  local rest="$1" base="$2" out="" before code
  while [[ "$rest" == *'`'*'`'* ]]; do
    before="${rest%%\`*}"
    rest="${rest#*\`}"
    code="${rest%%\`*}"
    rest="${rest#*\`}"
    out+="${base}${before}${DS_TEXT}${code}${base}"
  done
  out+="${base}${rest}${NC}"
  printf '%s' "$out"
}

style_usage_token() {
  local core="$1" pre="" suf=""
  while [[ "$core" == "["* ]]; do pre+="${DS_DIM}["; core="${core#\[}"; done
  while [[ "$core" == *"]" ]]; do suf="${DS_DIM}]${suf}"; core="${core%\]}"; done
  if [ "$core" = "|" ]; then
    printf '%s%s|%s%s' "$pre" "$DS_DIM" "$suf" "$NC"
  elif [[ "$core" == -* ]]; then
    printf '%s%s%s%s%s' "$pre" "$DS_BLUE_300" "$core" "$suf" "$NC"
  elif [[ "$core" =~ ^[A-Z][A-Z0-9_]*$ ]]; then
    printf '%s%s%s%s%s' "$pre" "$DS_ICE" "$core" "$suf" "$NC"
  elif [ "$core" = "node" ] || [ "$core" = "patches" ] || [ "$core" = "check" ]; then
    printf '%s%s%s%s%s%s' "$pre" "$BOLD" "$DS_BLUE_300" "$core" "$suf" "$NC"
  else
    printf '%s%s%s%s%s%s' "$pre" "$BOLD" "$DS_TEXT" "$core" "$suf" "$NC"
  fi
}

style_usage_cmd() {
  local cmd="$1" tok out="" styled=""
  for tok in $cmd; do
    styled="$(style_usage_token "$tok")"
    if [ -n "$out" ]; then out+=" "; fi
    out+="$styled"
  done
  printf '%s' "$out"
}

style_flag_spec() {
  local spec="$1" tok out="" part=""
  for tok in $spec; do
    if [[ "$tok" == *, ]]; then
      part="${DS_BLUE_300}${tok%,}${DS_DIM},${NC}"
    elif [[ "$tok" == -* ]]; then
      part="${DS_BLUE_300}${tok}${NC}"
    elif [[ "$tok" =~ ^[A-Z][A-Z0-9_]*$ ]]; then
      part="${DS_ICE}${tok}${NC}"
    else
      part="${DS_TEXT}${tok}${NC}"
    fi
    if [ -n "$out" ]; then out+=" "; fi
    out+="$part"
  done
  printf '%s' "$out"
}

render_styled_help() {
  ui_header "Updater Help"
  local raw line section="" seen_content=0
  local re_sec='^([A-Za-z]+):$'
  local re_col='^  ([^ ].*[^ ]|[^ ])(  +)(.+)$'
  local left gap right styled_left styled_right trimmed
  while IFS= read -r raw; do
    line="${raw#\#}"
    line="${line# }"
    if [ -z "$line" ]; then
      if [ "$seen_content" = "1" ]; then printf '\n'; fi
      continue
    fi
    seen_content=1
    if [[ "$line" =~ $re_sec ]]; then
      section="${BASH_REMATCH[1]}"
      printf '  %s▸%s %s%s%s%s\n' "$DS_BLUE_450" "$NC" "$BOLD" "$DS_TEXT" "$section" "$NC"
    elif [[ "$line" =~ $re_col ]]; then
      left="${BASH_REMATCH[1]}"
      gap="${BASH_REMATCH[2]}"
      right="${BASH_REMATCH[3]}"
      case "$section" in
        Usage)
          styled_left="$(style_usage_cmd "$left")"
          styled_right="$(highlight_inline_code "$right" "$DS_MUTED")"
          ;;
        Subcommands)
          styled_left="${BOLD}${DS_BLUE_300}${left}${NC}"
          styled_right="$(highlight_inline_code "$right" "$DS_SUB")"
          ;;
        Flags)
          styled_left="$(style_flag_spec "$left")"
          styled_right="$(highlight_inline_code "$right" "$DS_MUTED")"
          ;;
        *)
          styled_left="${DS_TEXT}${left}${NC}"
          styled_right="$(highlight_inline_code "$right" "$DS_MUTED")"
          ;;
      esac
      if [ "$TERM_COLS" -lt 68 ] && [ $(( 4 + ${#left} + ${#gap} + ${#right} )) -gt "$TERM_COLS" ]; then
        printf '    %s\n      %s\n' "$styled_left" "$styled_right"
      else
        printf '    %s%s%s\n' "$styled_left" "$gap" "$styled_right"
      fi
    else
      if [ "$TERM_COLS" -lt 68 ]; then
        trimmed="${line#"${line%%[![:space:]]*}"}"
        printf '      %s\n' "$(highlight_inline_code "$trimmed" "$DS_SUB")"
      else
        printf '  %s\n' "$(highlight_inline_code "$line" "$DS_SUB")"
      fi
    fi
  done < <(sed -n '/^# help-begin/,/^# help-end/{//!p;}' "$0")
  printf '\n  %sDocs:%s %shttps://github.com/%s%s\n\n' "$DS_MUTED" "$NC" "$DS_BLUE_300" "$REPO" "$NC"
}

usage() {
  if [ "$USE_COLOR" = "1" ] && [ -t 2 ]; then
    render_styled_help >&2
  else
    sed -n '/^# help-begin/,/^# help-end/{//!p;}' "$0" >&2
  fi
  exit 0
}

if [ $# -gt 0 ]; then
  case "$1" in
    node|patches|check) SUBCMD="$1"; shift ;;
    help) usage ;;
  esac
fi

while [ $# -gt 0 ]; do
  case "$1" in
    -y|--yes) DSH_ASSUME_YES=1 ;;
    -v|--version)
      [ $# -ge 2 ] || { ui_err "Usage" "-v/--version requires a version"; ui_hint "Run '${DSH_CMD_NAME:-dsh} update -h' for usage."; exit 2; }
      SPEC="$2"; shift ;;
    -t|--tag)
      [ $# -ge 2 ] || { ui_err "Usage" "-t/--tag requires a dist-tag"; ui_hint "Run '${DSH_CMD_NAME:-dsh} update -h' for usage."; exit 2; }
      TAG="$2"; shift ;;
    --from)
      [ $# -ge 2 ] || { ui_err "Usage" "--from requires a path"; ui_hint "Run '${DSH_CMD_NAME:-dsh} update -h' for usage."; exit 2; }
      FROM_PATH="$2"; shift ;;
    --force) FORCE=1 ;;
    -h|--help) usage ;;
    *)
      ui_err "Usage" "unknown option: $1"
      ui_hint "Run '${DSH_CMD_NAME:-dsh} update -h' for usage."
      exit 1 ;;
  esac
  shift
done

# --- Core Helpers ------------------------------------------------------------

require_runtime() {
  if [ ! -x "$NODE_BIN" ]; then
    ui_err "Runtime" "glibc Node not found at $(ui_display_path "$NODE_BIN")"
    ui_hint "Install or rebuild with: bash scripts/setup.sh"
    exit 1
  fi
  if [ ! -d "$APP_DIR/node_modules/@deepseek-ai/dsh" ]; then
    ui_err "Runtime" "dsh is not installed in $(ui_display_path "$APP_DIR")"
    ui_hint "Install or rebuild with: bash scripts/setup.sh"
    exit 1
  fi
}

local_project_version() {
  tr -d '[:space:]' < "$RUNTIME_DIR/VERSION" 2>/dev/null || echo "unknown"
}

local_dsh_version() {
  run_glibc_node "$NODE_BIN" --expose-internals \
    "$APP_DIR/node_modules/@deepseek-ai/dsh/lib/bin.js" --version 2>/dev/null \
    | tr -d '\r' || echo "unknown"
}

local_node_version() {
  run_glibc_node "$NODE_BIN" --version 2>/dev/null | tr -d 'v\r' || echo "unknown"
}

latest_release_tag() {
  local loc tag
  loc="$(curl -sIo /dev/null -w '%{redirect_url}' \
    "https://github.com/$REPO/releases/latest" 2>/dev/null || true)"
  tag="${loc##*/}"
  case "$tag" in
    v*|dsh-*) printf '%s\n' "$tag" ;;
    *) return 1 ;;
  esac
}

# Fetch `@deepseek-ai/dsh` dist-tags as clean JSON `{ "latest": "...", ... }`.
fetch_dist_tags_json() {
  run_glibc_node "$NODE_BIN" "$NPM_CLI" view @deepseek-ai/dsh dist-tags --json 2>/dev/null || true
}

machinery_signature() {
  local dir="$1"
  {
    cat "$dir/VERSION" 2>/dev/null
    cat "$dir/NODE_VERSION" 2>/dev/null || true
    cat "$dir/lib/common.sh" "$dir/lib/patches.sh" "$dir/scripts/update.sh" 2>/dev/null
    cat "$dir"/patches/*.patch 2>/dev/null
  } | cksum
}

validate_patch_set() {
  local dir="$1" f missing=0 entries entry patch pinned_node
  for f in lib/common.sh lib/patches.sh scripts/update.sh VERSION; do
    [ -f "$dir/$f" ] || { echo "!! patch set missing $f: $dir" >&2; missing=1; }
  done
  if [ -f "$dir/NODE_VERSION" ]; then
    pinned_node="$(tr -d '[:space:]' < "$dir/NODE_VERSION" 2>/dev/null || true)"
    if [ -z "$pinned_node" ] || ! validate_node_version "$pinned_node" >/dev/null 2>&1; then
      echo "!! invalid NODE_VERSION in patch set ($pinned_node): $dir" >&2
      missing=1
    fi
  fi
  if [ ! -d "$dir/patches" ] || ! compgen -G "$dir/patches/*.patch" >/dev/null; then
    echo "!! patch set has no patches/*.patch: $dir" >&2
    missing=1
  fi
  [ "$missing" = 0 ] || return 1

  entries="$(bash -c 'source "$1"; printf "%s\n" "${DSH_PATCH_SET[@]}"' _ "$dir/lib/patches.sh" 2>/dev/null)" || {
    echo "!! cannot source $dir/lib/patches.sh" >&2
    return 1
  }
  [ -n "$entries" ] || { echo "!! empty DSH_PATCH_SET in $dir/lib/patches.sh" >&2; return 1; }
  while IFS= read -r entry; do
    [ -n "$entry" ] || continue
    patch="${entry%%:*}"
    [ -f "$dir/patches/$patch" ] || { echo "!! missing registered patch: $patch" >&2; missing=1; }
  done <<< "$entries"
  [ "$missing" = 0 ]
}

stage_patch_set() {
  local dest="$1" work="$2" pkg
  mkdir -p "$dest"
  if [ -n "$FROM_PATH" ]; then
    if [ -d "$FROM_PATH" ]; then
      cp -R "$FROM_PATH/lib" "$FROM_PATH/scripts" "$FROM_PATH/patches" "$dest/" 2>/dev/null || true
      cp "$FROM_PATH/VERSION" "$dest/" 2>/dev/null || true
      [ -f "$FROM_PATH/NODE_VERSION" ] && cp "$FROM_PATH/NODE_VERSION" "$dest/" 2>/dev/null || true
    elif [ -f "$FROM_PATH" ]; then
      tar -xzf "$FROM_PATH" -C "$dest" lib scripts patches VERSION 2>/dev/null || {
        echo "!! --from: $FROM_PATH is not a valid patch-set tarball" >&2
        return 1
      }
      tar -xzf "$FROM_PATH" -C "$dest" NODE_VERSION 2>/dev/null \
        || tar -xzf "$FROM_PATH" -C "$dest" ./NODE_VERSION 2>/dev/null || true
    else
      echo "!! --from: path not found: $FROM_PATH" >&2
      return 1
    fi
    return 0
  fi

  pkg="$work/dsh-termux-patches.tar.gz"
  curl -fsSL --retry 2 --retry-delay 2 -o "$pkg" \
    "https://github.com/$REPO/releases/latest/download/dsh-termux-patches.tar.gz" || {
    echo "!! failed to download dsh-termux-patches.tar.gz from $REPO" >&2
    return 1
  }
  tar -xzf "$pkg" -C "$dest" lib scripts patches VERSION || {
    echo "!! downloaded patch-set archive has unexpected layout" >&2
    return 1
  }
  tar -xzf "$pkg" -C "$dest" NODE_VERSION 2>/dev/null \
    || tar -xzf "$pkg" -C "$dest" ./NODE_VERSION 2>/dev/null || true
}

stage_and_validate_patch_set() {
  local dest="$1" work="$2"
  stage_patch_set "$dest" "$work" && validate_patch_set "$dest"
}

install_machinery_from_stage() {
  local stage="$1"
  mkdir -p "$RUNTIME_DIR/lib" "$RUNTIME_DIR/scripts"
  cp "$stage/lib/common.sh" "$stage/lib/patches.sh" "$RUNTIME_DIR/lib/"
  cp "$stage/scripts/update.sh" "$RUNTIME_DIR/scripts/"
  rm -rf "$RUNTIME_DIR/patches"
  cp -R "$stage/patches" "$RUNTIME_DIR/patches"
  cp "$stage/VERSION" "$RUNTIME_DIR/VERSION"
  if [ -f "$stage/NODE_VERSION" ]; then
    cp "$stage/NODE_VERSION" "$RUNTIME_DIR/NODE_VERSION"
  fi
}

rewrite_launcher() {
  local dsh_bin="$APP_DIR/node_modules/@deepseek-ai/dsh/lib/bin.js"
  local wrapper="$RUNTIME_DIR/bin/dsh"
  local updater="$RUNTIME_DIR/scripts/update.sh"
  [ -f "$updater" ] || updater="$BASE_DIR/scripts/update.sh"
  if [ "${DSH_SKIP_LAUNCHER_REWRITE:-0}" = "1" ]; then
    mkdir -p "$RUNTIME_DIR/bin"
    write_dsh_opener "$RUNTIME_DIR/bin/dsh-open"
    return 0
  fi
  write_dsh_wrapper "$wrapper" "$NODE_BIN" "$dsh_bin" "$updater"
  mkdir -p "$BIN_DIR"
  ln -sf "$wrapper" "$BIN_DIR/dsh"
}

summarize_patch_log() {
  local logfile="$1" applied skipped markers
  applied="$(grep -cF 'OK (patch matches the installed version)' "$logfile" 2>/dev/null || true)"
  skipped="$(grep -cF -- '-- skipped:' "$logfile" 2>/dev/null || true)"
  markers="$(grep -cF 'OK marker present:' "$logfile" 2>/dev/null || true)"
  printf 'applied %d, skipped %d (%d markers verified)' \
    "${applied:-0}" "${skipped:-0}" "${markers:-0}"
}

# --- Subcommand: check -------------------------------------------------------

_fetch_check_remote() {
  local tag_out="$1" tags_out="$2"
  latest_release_tag >"$tag_out" 2>/dev/null || printf 'unavailable\n' >"$tag_out"
  fetch_dist_tags_json >"$tags_out" 2>/dev/null || : >"$tags_out"
}

cmd_check() {
  ui_header "Update Check"
  require_runtime
  configure_glibc_node "$NODE_BIN" >/dev/null 2>&1 || true

  local work proj_ver node_ver dsh_ver latest_tag tags_json
  make_work_dir work "check"

  proj_ver="$(local_project_version)"
  node_ver="$(local_node_version)"
  dsh_ver="$(local_dsh_version)"

  run_with_spinner "Checking remote versions..." "$work/check.log" \
    _fetch_check_remote "$work/latest_tag" "$work/tags.json" || true

  latest_tag="$(tr -d '[:space:]' < "$work/latest_tag" 2>/dev/null || echo unavailable)"
  [ -n "$latest_tag" ] || latest_tag="unavailable"
  tags_json="$(cat "$work/tags.json" 2>/dev/null || true)"

  if [ "$latest_tag" = "v${proj_ver}" ]; then
    printf '  %s·%s  %s%-11s%s %sv%s%s  %s(up to date)%s\n' \
      "$DS_BLUE_300" "$NC" "$DS_MUTED" "dsh-termux" "$NC" "$DS_TEXT" "$proj_ver" "$NC" "$DS_GREEN" "$NC"
  elif [ "$latest_tag" = "unavailable" ]; then
    printf '  %s·%s  %s%-11s%s %sv%s%s  %s(latest: unavailable)%s\n' \
      "$DS_BLUE_300" "$NC" "$DS_MUTED" "dsh-termux" "$NC" "$DS_TEXT" "$proj_ver" "$NC" "$DS_MUTED" "$NC"
  else
    printf '  %s·%s  %s%-11s%s %sv%s%s  %s(latest: %s · update available)%s\n' \
      "$DS_BLUE_300" "$NC" "$DS_MUTED" "dsh-termux" "$NC" "$DS_TEXT" "$proj_ver" "$NC" "$DS_AMBER" "$latest_tag" "$NC"
  fi
  if validate_node_version "$node_ver" >/dev/null 2>&1; then
    printf '  %s·%s  %s%-11s%s %sv%s%s  %s(required: %s)%s\n' \
      "$DS_BLUE_300" "$NC" "$DS_MUTED" "Node.js" "$NC" "$DS_TEXT" "$node_ver" "$NC" "$DS_MUTED" "$DSH_NODE_VERSION_REQ" "$NC"
  else
    printf '  %s✕%s  %s%-11s%s %sv%s%s  %s(unsupported · required: %s)%s\n' \
      "$DS_RED" "$NC" "$DS_RED" "Node.js" "$NC" "$DS_TEXT" "$node_ver" "$NC" "$DS_RED" "$DSH_NODE_VERSION_REQ" "$NC"
  fi
  printf '  %s·%s  %s%-11s%s %s%s%s  %s(floor: %s)%s\n' \
    "$DS_BLUE_300" "$NC" "$DS_MUTED" "dsh" "$NC" "$DS_TEXT" "$dsh_ver" "$NC" "$DS_MUTED" "$DSH_NPM_SUPPORT_FLOOR" "$NC"

  printf '\n'
  printf '  %s▸%s %s%snpm dist-tags%s\n' "$DS_BLUE_450" "$NC" "$BOLD" "$DS_TEXT" "$NC"
  if [ -n "$tags_json" ]; then
    local parsed k v badge
    parsed="$(run_glibc_node "$NODE_BIN" -e '
      const tags = JSON.parse(process.argv[1]);
      for (const [k, v] of Object.entries(tags)) console.log(`${k}\t${v}`);
    ' "$tags_json" 2>/dev/null || true)"
    if [ -n "$parsed" ]; then
      while IFS=$'\t' read -r k v; do
        [ -n "$k" ] || continue
        badge=""
        if [ "$v" = "$dsh_ver" ]; then
          badge="  ${DS_BLUE_300}(installed)${NC}"
        fi
        printf '  %s·%s  %s%-11s%s %s%s%s%s\n' \
          "$DS_BLUE_300" "$NC" "$DS_MUTED" "$k" "$NC" "$DS_TEXT" "$v" "$NC" "$badge"
      done <<< "$parsed"
    else
      ui_info "tags" "(unparsable)"
    fi
  else
    ui_info "tags" "unavailable"
  fi
  printf '\n'
}

# --- Subcommand: patches -----------------------------------------------------

_reverse_old_patch_set() {
  local old_set="$1"
  # shellcheck disable=SC1091
  source "$old_set/registry.sh"
  dsh_reverse_patch_set "$APP_DIR" "$old_set/patches"
}

_apply_refreshed_patch_set() {
  # shellcheck disable=SC1091
  source "$RUNTIME_DIR/lib/common.sh"
  # shellcheck disable=SC1091
  source "$RUNTIME_DIR/lib/patches.sh"
  dsh_apply_patch_set "$APP_DIR" "$RUNTIME_DIR/patches"
  configure_glibc_app_binaries "$APP_DIR"
}

cmd_patches() {
  ui_header "Patch Set Updater"
  require_runtime

  local work stage old_set old_sig new_sig old_ver new_ver src_desc patch_count rev_summary patch_summary
  make_work_dir work "patches"

  if ! run_with_spinner "Checking glibc Node..." "$work/node.log" configure_glibc_node "$NODE_BIN"; then
    ui_err "Runtime" "Failed to configure glibc Node."
    dump_log_on_error "$work/node.log"
    exit 1
  fi

  old_ver="$(local_project_version)"
  ui_info "Installed" "v${old_ver} (dsh $(local_dsh_version))"

  stage="$work/stage"
  if [ -n "$FROM_PATH" ]; then
    src_desc="$(ui_display_path "$FROM_PATH")"
  else
    run_with_spinner "Checking latest release..." "$work/tag.log" latest_release_tag || true
    src_desc="$(tr -d '[:space:]' < "$work/tag.log" 2>/dev/null || echo latest)"
    [ -n "$src_desc" ] || src_desc="latest"
  fi

  if ! run_with_spinner "Staging patch set ($src_desc)..." "$work/stage.log" \
    stage_and_validate_patch_set "$stage" "$work"; then
    ui_err "Patches" "Failed to stage or validate patch set ($src_desc)."
    dump_log_on_error "$work/stage.log"
    exit 1
  fi

  new_ver="$(tr -d '[:space:]' < "$stage/VERSION")"
  patch_count="$(set -- "$stage"/patches/*.patch; [ -e "$1" ] && echo "$#" || echo 0)"
  ui_ok "Staged" "v${new_ver} (${patch_count} patches verified)"

  old_sig="$(machinery_signature "$RUNTIME_DIR")"
  new_sig="$(machinery_signature "$stage")"

  if [ "$old_sig" = "$new_sig" ] && [ "$FORCE" != 1 ]; then
    ui_ok "Patch set" "already current (v${old_ver}; ${src_desc})"
    printf '     %s╰%s  %sPass --force to re-apply.%s\n\n' "$DS_DIM" "$NC" "$DS_MUTED" "$NC"
    return 0
  fi

  # Snapshot the previous patch set so removed/edited patches reverse cleanly.
  old_set=""
  if [ -f "$RUNTIME_DIR/lib/patches.sh" ] && [ -d "$RUNTIME_DIR/patches" ]; then
    old_set="$work/old"
    mkdir -p "$old_set/patches"
    sed -n '/^DSH_PATCH_SET=(/,/^)/p' "$RUNTIME_DIR/lib/patches.sh" > "$old_set/registry.sh"
    cp "$RUNTIME_DIR"/patches/*.patch "$old_set/patches/" 2>/dev/null || true
  fi

  install_machinery_from_stage "$stage"
  ui_ok "Machinery" "v${old_ver} -> v${new_ver}"

  if [ -n "$old_set" ] && [ -f "$old_set/registry.sh" ]; then
    if ! run_with_spinner "Reversing previous patch set..." "$work/reverse.log" \
      _reverse_old_patch_set "$old_set"; then
      ui_err "Reverse" "Failed to reverse previous patch set."
      dump_log_on_error "$work/reverse.log"
      exit 1
    fi
    rev_summary="$(grep -m1 '^==> Reversed ' "$work/reverse.log" 2>/dev/null | sed 's/^==> //' || true)"
    ui_ok "Reverse" "${rev_summary:-previous patch set reversed}"
  fi

  if ! run_with_spinner "Applying refreshed patch set..." "$work/apply.log" \
    _apply_refreshed_patch_set; then
    ui_err "Patches" "Failed to apply refreshed patch set."
    dump_log_on_error "$work/apply.log"
    ui_hint "See PATCHES.md to update any drifted patch."
    exit 1
  fi
  patch_summary="$(summarize_patch_log "$work/apply.log")"
  ui_ok "Patches" "$patch_summary"

  rewrite_launcher
  if [ "${DSH_SKIP_LAUNCHER_REWRITE:-0}" = "1" ]; then
    ui_ok "Launcher" "preserved (${DSH_CMD_NAME:-dsh-staging})"
  else
    ui_ok "Launcher" "$(ui_display_path "$BIN_DIR/dsh") -> $(ui_display_path "$RUNTIME_DIR/bin/dsh")"
  fi

  print_completion "$new_ver" "patches v${old_ver} -> v${new_ver}" \
    "dsh $(local_dsh_version) · Node v$(local_node_version)" "patches"
}

# --- Subcommand: node --------------------------------------------------------

resolve_default_node_version() {
  local v=""
  if [ -n "${DSH_NODE_VERSION:-}" ]; then
    v="${DSH_NODE_VERSION#v}"
  elif [ -f "$RUNTIME_DIR/NODE_VERSION" ]; then
    v="$(tr -d '[:space:]' < "$RUNTIME_DIR/NODE_VERSION" 2>/dev/null || true)"
  elif [ -f "$BASE_DIR/NODE_VERSION" ]; then
    v="$(tr -d '[:space:]' < "$BASE_DIR/NODE_VERSION" 2>/dev/null || true)"
  else
    v="$(curl -fsSL --retry 2 --connect-timeout 10 \
      "https://raw.githubusercontent.com/$REPO/main/NODE_VERSION" 2>/dev/null \
      | tr -d '[:space:]' || true)"
  fi
  v="${v#v}"
  [ -n "$v" ] || return 1
  printf '%s' "$v"
}

sha256_file() {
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

_extract_node_archive() {
  local archive="$1" dest="$2"
  mkdir -p "$dest"
  case "$archive" in
    *.tar.xz|*.txz)
      if ! command -v xz >/dev/null 2>&1; then
        echo "!! xz is required to extract .tar.xz (install with: pkg install xz-utils)" >&2
        return 1
      fi
      tar -xJf "$archive" -C "$dest"
      ;;
    *.tar.gz|*.tgz)
      tar -xzf "$archive" -C "$dest"
      ;;
    *)
      tar -xf "$archive" -C "$dest"
      ;;
  esac
}

_download_and_verify_node() {
  local target_ver="$1" work="$2"
  local arch mirror tarball_name tarball shasums expected actual
  arch="$(uname -m)"
  if [ "$arch" != "aarch64" ] && [ "$arch" != "arm64" ]; then
    echo "!! Only arm64/aarch64 devices are supported (detected: $arch)." >&2
    return 1
  fi

  mirror="${DSH_NODE_MIRROR:-https://nodejs.org/dist}"
  mirror="${mirror%/}"
  tarball_name="node-v${target_ver}-linux-arm64.tar.xz"
  tarball="$work/$tarball_name"
  shasums="$work/SHASUMS256.txt"

  if ! curl -fsSL --retry 2 --retry-delay 2 --connect-timeout 15 \
    -o "$tarball" "${mirror}/v${target_ver}/${tarball_name}"; then
    echo "!! failed to download ${mirror}/v${target_ver}/${tarball_name}" >&2
    return 1
  fi
  if ! curl -fsSL --retry 2 --retry-delay 2 --connect-timeout 15 \
    -o "$shasums" "${mirror}/v${target_ver}/SHASUMS256.txt"; then
    echo "!! failed to download ${mirror}/v${target_ver}/SHASUMS256.txt" >&2
    return 1
  fi

  expected="$(awk -v f="$tarball_name" '$2 == f || $2 == ("*" f) { print $1; exit }' "$shasums")"
  if ! [[ "$expected" =~ ^[0-9a-fA-F]{64}$ ]]; then
    echo "!! SHASUMS256.txt missing valid SHA-256 entry for $tarball_name" >&2
    return 1
  fi
  actual="$(sha256_file "$tarball")" || return 1
  if [ "${actual,,}" != "${expected,,}" ]; then
    echo "!! SHA-256 mismatch for $tarball_name" >&2
    echo "   expected: $expected" >&2
    echo "   actual  : $actual" >&2
    return 1
  fi
  echo "    SHA-256 verified: $actual"
}

_stage_and_swap_node() {
  local work="$1" src="$2" expected_ver="$3" staged="$4"
  local extract_dir src_root actual_ver ver_err backup d
  rm -rf "$staged"

  if [ -d "$src" ]; then
    if ! cp -R "$src" "$staged"; then
      rm -rf "$staged"
      echo "!! failed to stage Node.js directory from $src" >&2
      return 1
    fi
  elif [ -f "$src" ]; then
    extract_dir="$work/node-extract"
    rm -rf "$extract_dir"
    if ! _extract_node_archive "$src" "$extract_dir"; then
      rm -rf "$staged"
      return 1
    fi
    src_root=""
    if [ -x "$extract_dir/bin/node" ]; then
      src_root="$extract_dir"
    else
      for d in "$extract_dir"/*; do
        if [ -d "$d" ] && [ -x "$d/bin/node" ]; then
          src_root="$d"
          break
        fi
      done
    fi
    if [ -z "$src_root" ]; then
      rm -rf "$staged"
      echo "!! archive does not contain bin/node: $src" >&2
      return 1
    fi
    if ! mv "$src_root" "$staged"; then
      rm -rf "$staged"
      echo "!! failed to move extracted Node.js into $staged" >&2
      return 1
    fi
  else
    echo "!! Node.js source not found: $src" >&2
    return 1
  fi

  if [ ! -x "$staged/bin/node" ]; then
    rm -rf "$staged"
    echo "!! staged Node.js missing executable bin/node" >&2
    return 1
  fi

  if ! configure_glibc_node "$staged/bin/node"; then
    rm -rf "$staged"
    return 1
  fi

  actual_ver="$(run_glibc_node "$staged/bin/node" --version 2>/dev/null | tr -d 'v\r' || true)"
  if [ -z "$actual_ver" ]; then
    rm -rf "$staged"
    echo "!! staged Node.js failed to report --version" >&2
    return 1
  fi
  if ! ver_err="$(validate_node_version "$actual_ver")"; then
    rm -rf "$staged"
    echo "!! Refusing Node.js v${actual_ver}: does not meet requirement (${DSH_NODE_VERSION_REQ})." >&2
    [ -n "$ver_err" ] && echo "$ver_err" >&2
    return 1
  fi
  if [ -n "$expected_ver" ] && [ "$actual_ver" != "$expected_ver" ]; then
    rm -rf "$staged"
    echo "!! Staged Node.js version mismatch: got v${actual_ver}, expected v${expected_ver}" >&2
    return 1
  fi
  if ! run_glibc_node "$staged/bin/node" -e 'process.exit(0)' >/dev/null 2>&1; then
    rm -rf "$staged"
    echo "!! Staged Node.js v${actual_ver} failed smoke test" >&2
    return 1
  fi

  backup="$RUNTIME_DIR/node.old.$$"
  rm -rf "$backup"
  if [ -e "$NODE_ROOT" ]; then
    if ! mv "$NODE_ROOT" "$backup"; then
      rm -rf "$staged"
      echo "!! failed to back up existing $NODE_ROOT" >&2
      return 1
    fi
  fi
  if ! mv "$staged" "$NODE_ROOT"; then
    [ -e "$backup" ] && mv "$backup" "$NODE_ROOT" 2>/dev/null || true
    rm -rf "$staged"
    echo "!! failed to swap staged Node.js into $NODE_ROOT (rolled back)" >&2
    return 1
  fi
  rm -rf "$backup"
  echo "    Swapped Node.js -> v${actual_ver}"
}

cmd_node() {
  ui_header "Node.js Updater"
  if [ -n "$TAG" ]; then
    ui_err "Usage" "-t/--tag is not supported with 'update node' (use -v <X.Y.Z>)."
    ui_hint "Run '${DSH_CMD_NAME:-dsh} update -h' for usage."
    exit 2
  fi
  if [ ! -d "$RUNTIME_DIR" ]; then
    ui_err "Runtime" "Runtime directory not found at $(ui_display_path "$RUNTIME_DIR")"
    ui_hint "Install first with install.sh or bash scripts/setup.sh"
    exit 1
  fi

  local work current_ver target_ver="" ver_err staged new_node_ver proj_ver dsh_ver
  if [ -n "$SPEC" ]; then
    if ! ver_err="$(validate_node_version "$SPEC")"; then
      ui_err "Node.js" "Unsupported target Node.js '${SPEC}' (required: ${DSH_NODE_VERSION_REQ})."
      [ -n "$ver_err" ] && ui_hint "${ver_err#"${ver_err%%[![:space:]]*}"}"
      exit 1
    fi
    target_ver="${SPEC#v}"
  fi

  make_work_dir work "node"

  current_ver="none"
  if [ -x "$NODE_BIN" ]; then
    configure_glibc_node "$NODE_BIN" >/dev/null 2>&1 || true
    current_ver="$(local_node_version)"
  fi
  ui_info "Installed" "Node.js ${current_ver} (required: ${DSH_NODE_VERSION_REQ})"

  if [ -n "$FROM_PATH" ]; then
    if [ ! -e "$FROM_PATH" ]; then
      ui_err "Source" "Path not found: $FROM_PATH"
      exit 1
    fi
    if ! ask_yes_no "Install Node.js from $(ui_display_path "$FROM_PATH")?"; then
      ui_info "Status" "Aborted by user."
      exit 1
    fi
    staged="$RUNTIME_DIR/node.new.$$"
    CLEANUP_DIRS+=("$staged")
    if ! run_with_spinner "Staging & verifying Node.js from $(ui_display_path "$FROM_PATH")..." "$work/install.log" \
      _stage_and_swap_node "$work" "$FROM_PATH" "$target_ver" "$staged"; then
      ui_err "Node.js" "Failed to install Node.js from $(ui_display_path "$FROM_PATH")."
      dump_log_on_error "$work/install.log"
      exit 1
    fi
    ui_ok "Node.js" "installed from $(ui_display_path "$FROM_PATH") (${LAST_ELAPSED}s)"
  else
    auto_refresh_machinery "$work"
    if [ -z "$target_ver" ]; then
      target_ver="$(resolve_default_node_version || true)"
      if [ -z "$target_ver" ]; then
        ui_err "Node.js" "Could not determine default target Node.js version."
        ui_hint "Pass an explicit version: ${DSH_CMD_NAME:-dsh} update node -v <X.Y.Z>"
        exit 1
      fi
      if ! ver_err="$(validate_node_version "$target_ver")"; then
        ui_err "Node.js" "Resolved default Node.js '${target_ver}' does not meet requirement (${DSH_NODE_VERSION_REQ})."
        [ -n "$ver_err" ] && ui_hint "${ver_err#"${ver_err%%[![:space:]]*}"}"
        exit 1
      fi
    fi

    if [ "$current_ver" = "$target_ver" ] && [ "$FORCE" != "1" ]; then
      ui_ok "Node.js" "already v${current_ver}"
      printf '     %s╰%s  %sPass --force to reinstall.%s\n\n' "$DS_DIM" "$NC" "$DS_MUTED" "$NC"
      return 0
    fi

    ui_info "Target" "Node.js v${target_ver} (${DSH_NODE_MIRROR:-https://nodejs.org/dist})"
    if ! ask_yes_no "Install Node.js v${target_ver} (current: ${current_ver})?"; then
      ui_info "Status" "Aborted by user."
      exit 1
    fi

    if ! run_with_spinner "Downloading & verifying Node.js v${target_ver}..." "$work/dl.log" \
      _download_and_verify_node "$target_ver" "$work"; then
      ui_err "Download" "Failed to download or verify Node.js v${target_ver}."
      dump_log_on_error "$work/dl.log"
      ui_hint "You can set DSH_NODE_MIRROR=<mirror> or pass --from <local-tarball>."
      exit 1
    fi
    ui_ok "Verified" "node-v${target_ver}-linux-arm64.tar.xz (SHA-256 OK, ${LAST_ELAPSED}s)"

    staged="$RUNTIME_DIR/node.new.$$"
    CLEANUP_DIRS+=("$staged")
    if ! run_with_spinner "Installing & verifying Node.js v${target_ver}..." "$work/install.log" \
      _stage_and_swap_node "$work" "$work/node-v${target_ver}-linux-arm64.tar.xz" "$target_ver" "$staged"; then
      ui_err "Node.js" "Failed to configure or swap Node.js v${target_ver}."
      dump_log_on_error "$work/install.log"
      exit 1
    fi
    ui_ok "Installed" "Node.js v${target_ver} (${LAST_ELAPSED}s)"
  fi

  if [ -f "$APP_DIR/node_modules/@deepseek-ai/dsh/lib/bin.js" ]; then
    rewrite_launcher
  fi
  new_node_ver="$(local_node_version)"
  proj_ver="$(local_project_version)"
  dsh_ver="not installed"
  if [ -f "$APP_DIR/node_modules/@deepseek-ai/dsh/lib/bin.js" ]; then
    dsh_ver="$(local_dsh_version)"
  fi

  print_completion "$proj_ver" "Node.js v${current_ver} -> v${new_node_ver}" \
    "dsh ${dsh_ver} · Termux arm64" "node"
}

# --- Subcommand: dsh (default) -----------------------------------------------

auto_refresh_machinery() {
  local work="$1"
  local local_ver
  local_ver="$(local_project_version)"

  if [ "${DSH_UPDATER_REFRESHED:-0}" = "1" ]; then
    ui_ok "Patch set" "refreshed (v${local_ver})"
    return 0
  fi

  local latest_tag=""
  run_with_spinner "Checking latest dsh-termux release..." "$work/rel.log" \
    latest_release_tag || true
  latest_tag="$(tr -d '[:space:]' < "$work/rel.log" 2>/dev/null || true)"
  [ -n "$latest_tag" ] || return 0

  if [ "$latest_tag" = "v${local_ver}" ]; then
    ui_ok "Patch set" "current (${latest_tag})"
    return 0
  fi

  local stage="$work/auto-stage" old_sig new_sig
  if ! run_with_spinner "Refreshing patch set (v${local_ver} -> ${latest_tag})..." "$work/auto.log" \
    stage_and_validate_patch_set "$stage" "$work"; then
    ui_warn "Patch set" "refresh failed; continuing with local v${local_ver}"
    return 0
  fi
  old_sig="$(machinery_signature "$RUNTIME_DIR")"
  new_sig="$(machinery_signature "$stage")"
  if [ "$old_sig" = "$new_sig" ]; then
    ui_ok "Patch set" "current (v${local_ver})"
    return 0
  fi
  install_machinery_from_stage "$stage"
  ui_ok "Patch set" "v${local_ver} -> ${latest_tag} (restarting updater)"
  cleanup
  export DSH_UPDATER_REFRESHED=1
  exec bash "$RUNTIME_DIR/scripts/update.sh" "${ORIG_ARGV[@]}"
}

pick_target_spec() {
  local tags_json="$1" current_ver="${2:-}"
  if [ -n "$SPEC" ]; then
    printf '@deepseek-ai/dsh@%s\n' "$SPEC"
    return
  fi
  if [ -n "$TAG" ]; then
    printf '@deepseek-ai/dsh@%s\n' "$TAG"
    return
  fi
  if [ "$DSH_ASSUME_YES" = "1" ]; then
    printf '@deepseek-ai/dsh@latest\n'
    return
  fi

  local -a keys=() vals=()
  local k v i=1 choice badge floor_rc
  printf '\n  %s▸%s %s%sSelect target version%s\n' "$DS_BLUE_450" "$NC" "$BOLD" "$DS_TEXT" "$NC" >&2
  if [ -n "$tags_json" ]; then
    while IFS=$'\t' read -r k v; do
      [ -n "$k" ] || continue
      keys+=("$k"); vals+=("$v")
      badge=""
      floor_rc=0; dsh_version_below_floor "$v" || floor_rc=$?
      if [ "$v" = "$current_ver" ]; then
        badge="  ${DS_BLUE_300}(installed)${NC}"
      elif [ "$floor_rc" = "0" ]; then
        badge="  ${DS_DIM}(below floor)${NC}"
      fi
      printf '    %s[%d]%s %s%-8s%s %s->%s %s%s%s%s\n' \
        "$DS_BLUE_300" "$i" "$NC" "$DS_SUB" "$k" "$NC" "$DS_DIM" "$NC" "$DS_TEXT" "$v" "$NC" "$badge" >&2
      i=$((i + 1))
    done < <(run_glibc_node "$NODE_BIN" -e '
      const tags = JSON.parse(process.argv[1]);
      for (const [k, v] of Object.entries(tags)) console.log(`${k}\t${v}`);
    ' "$tags_json" 2>/dev/null || true)
  fi
  printf '    %s[0]%s %sexact version%s\n' "$DS_BLUE_300" "$NC" "$DS_MUTED" "$NC" >&2
  read -r -p "  ${DS_BLUE_450}▸${NC} Select [1-$((i - 1)), 0=exact, Enter=latest]: " choice
  if [ -z "$choice" ]; then
    printf '@deepseek-ai/dsh@latest\n'
    return
  fi
  if [ "$choice" = "0" ]; then
    read -r -p "  ${DS_BLUE_450}▸${NC} Exact version (e.g. ${DSH_NPM_SUPPORT_FLOOR}): " SPEC
    if [ -z "$SPEC" ]; then
      ui_err "Version" "No version entered."
      exit 1
    fi
    printf '@deepseek-ai/dsh@%s\n' "$SPEC"
    return
  fi
  if [[ "$choice" =~ ^[0-9]+$ ]] && [ "$choice" -ge 1 ] && [ "$choice" -le "${#keys[@]}" ]; then
    printf '@deepseek-ai/dsh@%s\n' "${keys[$((choice - 1))]}"
    return
  fi
  ui_warn "Select" "unrecognized choice '$choice'; defaulting to latest"
  printf '@deepseek-ai/dsh@latest\n'
}

cmd_dsh() {
  ui_header "Updater"
  require_runtime

  local work node_ver old_node_ver target_node_ver staged proj_ver current_ver tags_json target_spec target_ver floor_rc new_ver patch_summary mig_warn
  make_work_dir work "dsh"

  if ! run_with_spinner "Checking glibc Node..." "$work/node.log" configure_glibc_node "$NODE_BIN"; then
    ui_err "Runtime" "Failed to configure glibc Node."
    dump_log_on_error "$work/node.log"
    exit 1
  fi

  auto_refresh_machinery "$work"

  node_ver="$(local_node_version)"
  if ! validate_node_version "$node_ver" >/dev/null 2>&1; then
    ui_warn "Node.js" "Installed Node.js v${node_ver} does not meet requirement (${DSH_NODE_VERSION_REQ})."
    target_node_ver="$(resolve_default_node_version || true)"
    if [ -z "$target_node_ver" ] || ! validate_node_version "$target_node_ver" >/dev/null 2>&1; then
      ui_err "Node.js" "Installed Node.js v${node_ver} does not meet requirement (${DSH_NODE_VERSION_REQ})."
      ui_hint "Upgrade manually with: ${DSH_CMD_NAME:-dsh} update node -v <X.Y.Z>"
      exit 1
    fi
    if ! ask_yes_no "Upgrade Node.js v${node_ver} -> v${target_node_ver} first?"; then
      ui_err "Node.js" "Node.js ${DSH_NODE_VERSION_REQ} is required to update dsh."
      ui_hint "Run '${DSH_CMD_NAME:-dsh} update node' or reinstall from the latest release."
      exit 1
    fi
    old_node_ver="$node_ver"
    if ! run_with_spinner "Downloading & verifying Node.js v${target_node_ver}..." "$work/node-dl.log" \
      _download_and_verify_node "$target_node_ver" "$work"; then
      ui_err "Node.js" "Failed to download or verify Node.js v${target_node_ver}."
      dump_log_on_error "$work/node-dl.log"
      ui_hint "Try again with DSH_NODE_MIRROR=<mirror> or '${DSH_CMD_NAME:-dsh} update node --from <tarball>'."
      exit 1
    fi
    staged="$RUNTIME_DIR/node.new.$$"
    CLEANUP_DIRS+=("$staged")
    if ! run_with_spinner "Installing & verifying Node.js v${target_node_ver}..." "$work/node-install.log" \
      _stage_and_swap_node "$work" "$work/node-v${target_node_ver}-linux-arm64.tar.xz" "$target_node_ver" "$staged"; then
      ui_err "Node.js" "Failed to configure or swap Node.js v${target_node_ver}."
      dump_log_on_error "$work/node-install.log"
      exit 1
    fi
    node_ver="$(local_node_version)"
    ui_ok "Node.js" "v${old_node_ver} -> v${node_ver}"
  fi

  proj_ver="$(local_project_version)"
  current_ver="$(local_dsh_version)"
  ui_info "Installed" "dsh ${current_ver} (dsh-termux v${proj_ver} · Node v${node_ver})"

  run_with_spinner "Querying npm registry for @deepseek-ai/dsh..." "$work/tags.json" \
    fetch_dist_tags_json || true
  tags_json="$(cat "$work/tags.json" 2>/dev/null || true)"
  if [ -n "$tags_json" ]; then
    ui_ok "Registry" "npm dist-tags fetched"
  else
    ui_warn "Registry" "could not fetch npm dist-tags"
  fi

  local prompted_menu=0
  if [ -z "$SPEC" ] && [ -z "$TAG" ] && [ "$DSH_ASSUME_YES" != "1" ]; then
    prompted_menu=1
  fi
  target_spec="$(pick_target_spec "$tags_json" "$current_ver")"

  # Resolve to ONE exact version (using JSON dist-tags first, registry fallback).
  local want
  want="$(dsh_spec_version "$target_spec")" || {
    ui_err "Version" "Invalid target spec: $target_spec"
    exit 1
  }
  [ -n "$want" ] || want="latest"
  if _dsh_semver_parts "$want" >/dev/null 2>&1; then
    target_ver="$want"
  else
    target_ver=""
    if [ -n "$tags_json" ]; then
      target_ver="$(run_glibc_node "$NODE_BIN" -e '
        const tags = JSON.parse(process.argv[1]);
        if (typeof tags[process.argv[2]] === "string") console.log(tags[process.argv[2]]);
      ' "$tags_json" "$want" 2>/dev/null || true)"
    fi
    if [ -z "$target_ver" ]; then
      target_ver="$(dsh_registry_version "$NODE_BIN" "$NPM_CLI" "$want" || true)"
    fi
  fi
  [ -n "$target_ver" ] || {
    ui_err "Version" "Cannot resolve '$target_spec' to a single @deepseek-ai/dsh version."
    ui_hint "Check network connectivity or pass an exact version with -v <ver>."
    exit 1
  }

  floor_rc=0; dsh_version_below_floor "$target_ver" || floor_rc=$?
  case "$floor_rc" in
    0)
      dsh_floor_refusal "$target_ver" "update to" >"$work/floor.log" 2>&1 || true
      ui_err "Version" "Refusing to update to dsh ${target_ver} (below floor ${DSH_NPM_SUPPORT_FLOOR})."
      dump_log_on_error "$work/floor.log"
      exit 1 ;;
    1) ;;
    *)
      ui_err "Version" "Uncomparable version: $target_ver"
      exit 1 ;;
  esac

  ui_info "Target" "@deepseek-ai/dsh@${target_ver}"
  if [ "$prompted_menu" = "0" ] && ! ask_yes_no "Install @deepseek-ai/dsh@${target_ver}?"; then
    ui_info "Status" "Aborted by user."
    exit 1
  fi

  cd "$APP_DIR"
  if ! run_with_spinner "Installing @deepseek-ai/dsh@${target_ver} ..." "$work/npm.log" \
    run_glibc_node "$NODE_BIN" "$NPM_CLI" install "@deepseek-ai/dsh@${target_ver}" --ignore-scripts; then
    ui_err "Install" "npm install failed for @deepseek-ai/dsh@${target_ver}."
    dump_log_on_error "$work/npm.log"
    if grep -qE 'EIDLETIMEOUT|ETIMEDOUT|ECONNRESET' "$work/npm.log" 2>/dev/null; then
      ui_hint "Network timeout? Retry with throttled sockets: npm_config_maxsockets=6 ${DSH_CMD_NAME:-dsh} update -v ${target_ver} -y"
    fi
    exit 1
  fi
  ui_ok "Installed" "@deepseek-ai/dsh@${target_ver} (${LAST_ELAPSED}s)"

  if ! run_with_spinner "Applying Android patches..." "$work/patches.log" \
    dsh_apply_patch_set "$APP_DIR" "$PATCHES_DIR"; then
    ui_err "Patches" "Patches do not apply to @deepseek-ai/dsh@${target_ver}."
    dump_log_on_error "$work/patches.log"
    ui_hint "See PATCHES.md to update the failing patch."
    exit 1
  fi
  patch_summary="$(summarize_patch_log "$work/patches.log")"
  ui_ok "Patches" "$patch_summary"

  if ! run_with_spinner "Configuring glibc ELFs..." "$work/elf.log" \
    configure_glibc_app_binaries "$APP_DIR"; then
    ui_err "Runtime" "Failed to configure bundled glibc ELFs."
    dump_log_on_error "$work/elf.log"
    exit 1
  fi
  rewrite_launcher
  ui_ok "Runtime" "glibc ELFs & launcher updated"

  new_ver="$(local_dsh_version)"
  mig_warn="$(dsh_warn_removed_agent_loop_agents "$target_ver" "${DSH_HOME:-$HOME/.dsh}" 2>&1 || true)"
  if [ -n "$mig_warn" ]; then
    ui_warn "Migration" "legacy agent-loop 'agents:' detected (not modified)"
    dump_warn_text "$mig_warn"
  fi

  print_completion "$proj_ver" "dsh ${current_ver} -> ${new_ver}" \
    "Node v${node_ver} · Termux arm64" "dsh"
}

case "$SUBCMD" in
  check)   cmd_check ;;
  node)    cmd_node ;;
  patches) cmd_patches ;;
  dsh)     cmd_dsh ;;
esac
