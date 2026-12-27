#!/data/data/com.termux/files/usr/bin/bash
# update.sh — update dsh or refresh the dsh-termux patch set.
# help-begin
#
# Usage:
#   dsh update [-t TAG | -v VER] [-y]            Update dsh from npm (interactive if no -t/-v)
#   dsh update node [-v VER] [--from PATH] [-y]  Update bundled glibc Node.js binary
#   dsh update patches [--from PATH] [--force]   Refresh and re-apply patches only (no npm)
#   dsh update check                             Check local vs remote versions (read-only)
#   dsh update notes [dsh] [FLAGS]               Show dsh-termux or upstream dsh release notes
#   dsh update <subcmd> -h                       Show focused help for one subcommand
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
#   notes           Show dsh-termux (bundled) or upstream `dsh` release notes
#                   (auto-detects Android system locale; override with `--lang`).
#
# Flags:
#   -t, --tag TAG       npm dist-tag to install (e.g. latest, next, alpha)
#   -v, --version VER   exact dsh or Node.js version (e.g. 0.4.0-alpha.1 / 24.24.0)
#   -y, --yes           auto-accept prompts (defaults to `latest` / pinned NODE_VERSION)
#   --from PATH         local dir or archive for `node` or `patches` (offline)
#   --since VER         with `notes`: show versions strictly newer than VER
#   --all               with `notes`: show all recorded versions
#   --lang zh|en        with `notes`: one-shot language override (or set DSH_LANG)
#   --force             with `node`/`patches`: reinstall even if unchanged; with `dsh`: allow downgrade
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
UPSTREAM_REPO="${DSH_UPSTREAM_REPO:-deepseek-ai/deepseek-harness}"

# npm's arborist can OOM at the ~2GB default V8 heap on arm64.
export NODE_OPTIONS="${NODE_OPTIONS:+$NODE_OPTIONS }--max-old-space-size=4096"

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
  ui_brand_banner "$proj_ver" "$transition" "$meta_line"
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
SINCE_VER=""
SHOW_ALL=0
NOTES_TARGET="termux"
NOTES_LANG=""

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
  while [[ "$core" == *"]" ]]; do suf="${DS_DIM}]${suf}"; core="${core%]}"; done
  if [ "$core" = "|" ]; then
    printf '%s%s|%s%s' "$pre" "$DS_DIM" "$suf" "$NC"
  elif [[ "$core" == -* ]]; then
    printf '%s%s%s%s%s' "$pre" "$DS_BLUE_300" "$core" "$suf" "$NC"
  elif [[ "$core" =~ ^[A-Z][A-Z0-9_]*$ ]]; then
    printf '%s%s%s%s%s' "$pre" "$DS_ICE" "$core" "$suf" "$NC"
  elif [ "$core" = "node" ] || [ "$core" = "patches" ] || [ "$core" = "check" ] || [ "$core" = "notes" ]; then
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

_help_wrap_lines() {
  local text="$1" first_prefix="$2" cont_prefix="$3" first_w="$4" cont_w="$5" base_color="$6"
  [ "$first_w" -lt 12 ] && first_w=12
  [ "$cont_w" -lt 12 ] && cont_w=12
  local word vis_w line="" line_len=0 cur_w="$first_w" prefix="$first_prefix"
  for word in $text; do
    vis_w="${word//\`/}"
    if [ -z "$line" ]; then
      line="$word"
      line_len="${#vis_w}"
    elif [ $(( line_len + 1 + ${#vis_w} )) -le "$cur_w" ]; then
      line+=" $word"
      line_len=$(( line_len + 1 + ${#vis_w} ))
    else
      printf '%s%s\n' "$prefix" "$(highlight_inline_code "$line" "$base_color")"
      prefix="$cont_prefix"
      cur_w="$cont_w"
      line="$word"
      line_len="${#vis_w}"
    fi
  done
  if [ -n "$line" ]; then
    printf '%s%s\n' "$prefix" "$(highlight_inline_code "$line" "$base_color")"
  fi
}

_help_print_usage_cmd() {
  local cmd="$1" first_indent="$2" cont_indent="$3" max_w="$4"
  local -a groups=()
  local tok cur="" depth=0 stripped
  for tok in $cmd; do
    if [ "$depth" -eq 0 ]; then
      cur="$tok"
    else
      cur+=" $tok"
    fi
    stripped="${tok//[^[]/}"
    depth=$(( depth + ${#stripped} ))
    stripped="${tok//[^]]/}"
    depth=$(( depth - ${#stripped} ))
    [ "$depth" -lt 0 ] && depth=0
    if [ "$depth" -eq 0 ]; then
      groups+=("$cur")
      cur=""
    fi
  done
  [ -n "$cur" ] && groups+=("$cur")

  local g first_w cont_w cur_w indent line="" line_len=0 sub
  first_w=$(( max_w - ${#first_indent} ))
  cont_w=$(( max_w - ${#cont_indent} ))
  [ "$first_w" -lt 12 ] && first_w=12
  [ "$cont_w" -lt 12 ] && cont_w=12
  indent="$first_indent"
  cur_w="$first_w"

  for g in "${groups[@]}"; do
    if [ -z "$line" ] && [ "${#g}" -le "$cur_w" ]; then
      line="$g"
      line_len="${#g}"
    elif [ -n "$line" ] && [ $(( line_len + 1 + ${#g} )) -le "$cur_w" ]; then
      line+=" $g"
      line_len=$(( line_len + 1 + ${#g} ))
    else
      if [ -n "$line" ]; then
        printf '%s%s\n' "$indent" "$(style_usage_cmd "$line")"
        indent="$cont_indent"
        cur_w="$cont_w"
        line=""
        line_len=0
      fi
      if [ "${#g}" -le "$cur_w" ]; then
        line="$g"
        line_len="${#g}"
      else
        for sub in $g; do
          if [ -z "$line" ]; then
            line="$sub"
            line_len="${#sub}"
          elif [ $(( line_len + 1 + ${#sub} )) -le "$cur_w" ]; then
            line+=" $sub"
            line_len=$(( line_len + 1 + ${#sub} ))
          else
            printf '%s%s\n' "$indent" "$(style_usage_cmd "$line")"
            indent="$cont_indent"
            cur_w="$cont_w"
            line="$sub"
            line_len="${#sub}"
          fi
        done
      fi
    fi
  done
  if [ -n "$line" ]; then
    printf '%s%s\n' "$indent" "$(style_usage_cmd "$line")"
  fi
}

_help_emit_section() {
  local section="$1" max_w="$2"
  shift 2
  local -a lefts=() rights=()
  local idx=0 n=$(( $# / 2 ))
  [ "$n" -gt 0 ] || return 0
  while [ $# -ge 2 ]; do
    lefts+=("$1")
    rights+=("$2")
    shift 2
  done

  local left right styled_left base_color right_vis pad_len pad right_col cont_pad
  for (( idx = 0; idx < n; idx++ )); do
    left="${lefts[$idx]}"
    right="${rights[$idx]}"
    case "$section" in
      Usage|Examples)
        base_color="$DS_MUTED"
        styled_left="$(style_usage_cmd "$left")"
        ;;
      Subcommands)
        base_color="$DS_SUB"
        styled_left="${BOLD}${DS_BLUE_300}${left}${NC}"
        ;;
      Flags)
        base_color="$DS_MUTED"
        styled_left="$(style_flag_spec "$left")"
        ;;
      *)
        base_color="$DS_MUTED"
        styled_left="${DS_TEXT}${left}${NC}"
        ;;
    esac

    if [ "$TERM_COLS" -lt 80 ]; then
      if [ "$section" = "Usage" ] || [ "$section" = "Examples" ]; then
        _help_print_usage_cmd "$left" "  " "    " "$max_w"
        _help_wrap_lines "$right" "    " "    " $(( max_w - 4 )) $(( max_w - 4 )) "$base_color"
        if [ $(( idx + 1 )) -lt "$n" ]; then printf '\n'; fi
      elif [ "$section" = "Subcommands" ]; then
        printf '  %s\n' "$styled_left"
        _help_wrap_lines "$right" "    " "    " $(( max_w - 4 )) $(( max_w - 4 )) "$base_color"
        if [ $(( idx + 1 )) -lt "$n" ]; then printf '\n'; fi
      else
        printf '  %s\n' "$styled_left"
        _help_wrap_lines "$right" "    " "    " $(( max_w - 4 )) $(( max_w - 4 )) "$base_color"
        if [ $(( idx + 1 )) -lt "$n" ]; then printf '\n'; fi
      fi
    else
      if [ "$section" = "Usage" ] || [ "$section" = "Examples" ]; then
        right_vis="${right//\`/}"
        if [ "$TERM_COLS" -ge 96 ] && [ $(( 4 + ${#left} + 2 + ${#right_vis} )) -le "$max_w" ]; then
          pad_len=$(( 45 - ${#left} ))
          [ "$pad_len" -lt 2 ] && pad_len=2
          if [ $(( 4 + ${#left} + pad_len + ${#right_vis} )) -le "$max_w" ]; then
            pad="$(printf '%*s' "$pad_len" "")"
          else
            pad="  "
          fi
          printf '    %s%s%s\n' "$styled_left" "$pad" "$(highlight_inline_code "$right" "$base_color")"
        else
          _help_print_usage_cmd "$left" "    " "      " "$max_w"
          _help_wrap_lines "$right" "      " "      " $(( max_w - 6 )) $(( max_w - 6 )) "$base_color"
        fi
      else
        local col_w=20
        if [ "$section" = "Subcommands" ]; then
          col_w=16
        fi
        if [ "${#left}" -lt "$col_w" ]; then
          pad_len=$(( col_w - ${#left} ))
          pad="$(printf '%*s' "$pad_len" "")"
          right_col=$(( 4 + col_w ))
          cont_pad="$(printf '%*s' "$right_col" "")"
          printf '    %s%s' "$styled_left" "$pad"
          _help_wrap_lines "$right" "" "$cont_pad" $(( max_w - right_col )) $(( max_w - right_col )) "$base_color"
        else
          printf '    %s\n' "$styled_left"
          _help_wrap_lines "$right" "      " "      " $(( max_w - 6 )) $(( max_w - 6 )) "$base_color"
        fi
      fi
    fi
  done
}

# Keep the full URL and OSC 8, but avoid underlining blank cells on Termux soft wraps.
_format_tty_url() {
  local url="$1"
  if [ "${USE_COLOR:-0}" = "1" ]; then
    printf '\033]8;;%s\033\\%s%s%s\033]8;;\033\\' "$url" "$DS_BLUE_300" "$url" "$NC"
  else
    printf '%s' "$url"
  fi
}

emit_subcmd_help_lines() {
  local sub="$1" cmd="${DSH_CMD_NAME:-dsh}"
  case "$sub" in
    notes)
      cat <<EOF
Usage:
  ${cmd} update notes [FLAGS]                  Show local dsh-termux release notes
  ${cmd} update notes dsh [FLAGS]              Show upstream @deepseek-ai/dsh release notes

Flags:
  -v, --version VER   show notes for one exact version (e.g. 3.1.3 or 0.4.0-alpha.1)
  --since VER         show cumulative versions strictly newer than VER
  --all               show all recorded versions
  --lang zh|en        one-shot language override (persist with DSH_LANG=zh|en)
  -h, --help          show this help

Examples:
  ${cmd} update notes                          current dsh-termux version
  ${cmd} update notes --since 3.1.0            cumulative changes since v3.1.0
  ${cmd} update notes dsh --since 0.3.0-rc.4   upstream dsh changes since 0.3.0-rc.4
  ${cmd} update notes --lang en                view English release notes once
EOF
      ;;
    node)
      cat <<EOF
Usage:
  ${cmd} update node [-v VER] [--from PATH] [-y]  Update bundled glibc Node.js binary

Flags:
  -v, --version VER   install an exact Node.js version (e.g. 24.24.0; default: pinned NODE_VERSION)
  --from PATH         install from a local linux-arm64 Node.js tarball (offline)
  --force             reinstall even if already at the target version
  -y, --yes           auto-accept prompts
  -h, --help          show this help
EOF
      ;;
    patches)
      cat <<EOF
Usage:
  ${cmd} update patches [--from PATH] [--force]   Refresh and re-apply patches only (no npm)

Flags:
  --from PATH         load patch set from a local dir or dsh-termux-patches.tar.gz (offline)
  --force             refresh and re-apply even when patch set is already current
  -y, --yes           auto-accept prompts
  -h, --help          show this help
EOF
      ;;
    check)
      cat <<EOF
Usage:
  ${cmd} update check                             Check local vs remote versions (read-only)

Flags:
  -h, --help          show this help
EOF
      ;;
    *) return 1 ;;
  esac
}

render_styled_help() {
  local title="${1:-Updater Help}" source_mode="${2:-main}"
  ui_header "$title"
  local max_w=$(( TERM_COLS - 1 ))
  [ "$max_w" -lt 24 ] && max_w=24
  local raw line section="" seen_content=0
  local re_sec='^([A-Za-z]+):$'
  local re_col='^  ([^ ].*[^ ]|[^ ])(  +)(.+)$'
  local re_cont='^    +([^ ].*)$'
  local -a sec_items=()
  local last_idx

  while IFS= read -r raw; do
    if [ "$source_mode" = "main" ]; then
      line="${raw#\#}"
      line="${line# }"
    else
      line="$raw"
    fi
    if [ -z "$line" ]; then
      if [ "${#sec_items[@]}" -gt 0 ]; then
        _help_emit_section "$section" "$max_w" "${sec_items[@]}"
        sec_items=()
      fi
      if [ "$seen_content" = "1" ]; then printf '\n'; fi
      continue
    fi
    seen_content=1
    if [[ "$line" =~ $re_sec ]]; then
      if [ "${#sec_items[@]}" -gt 0 ]; then
        _help_emit_section "$section" "$max_w" "${sec_items[@]}"
        sec_items=()
      fi
      section="${BASH_REMATCH[1]}"
      printf '  %s▸%s %s%s%s%s\n' "$DS_BLUE_450" "$NC" "$BOLD" "$DS_TEXT" "$section" "$NC"
    elif [[ "$line" =~ $re_col ]]; then
      sec_items+=("${BASH_REMATCH[1]}" "${BASH_REMATCH[3]}")
    elif [[ "$line" =~ $re_cont ]] && [ "${#sec_items[@]}" -ge 2 ]; then
      last_idx=$(( ${#sec_items[@]} - 1 ))
      sec_items[last_idx]="${sec_items[$last_idx]} ${BASH_REMATCH[1]}"
    else
      if [ "${#sec_items[@]}" -gt 0 ]; then
        _help_emit_section "$section" "$max_w" "${sec_items[@]}"
        sec_items=()
      fi
      _help_wrap_lines "$line" "  " "  " $(( max_w - 2 )) $(( max_w - 2 )) "$DS_SUB"
    fi
  done < <(
    if [ "$source_mode" = "main" ]; then
      sed -n '/^# help-begin/,/^# help-end/{//!p;}' "$0"
    else
      emit_subcmd_help_lines "$source_mode"
    fi
  )

  if [ "${#sec_items[@]}" -gt 0 ]; then
    _help_emit_section "$section" "$max_w" "${sec_items[@]}"
  fi

  local docs_url="https://github.com/${REPO}" styled_docs
  styled_docs="$(_format_tty_url "$docs_url")"
  if [ $(( 8 + 19 + ${#REPO} )) -gt "$max_w" ]; then
    printf '\n  %sDocs:%s\n    %s\n\n' "$DS_MUTED" "$NC" "$styled_docs"
  else
    printf '\n  %sDocs:%s %s\n\n' "$DS_MUTED" "$NC" "$styled_docs"
  fi
}

usage() {
  case "${SUBCMD:-dsh}" in
    node|patches|check|notes)
      if [ "$USE_COLOR" = "1" ] && [ -t 2 ]; then
        render_styled_help "Updater Help · ${SUBCMD}" "$SUBCMD" >&2
      else
        emit_subcmd_help_lines "$SUBCMD" >&2
      fi
      exit 0 ;;
  esac
  if [ "$USE_COLOR" = "1" ] && [ -t 2 ]; then
    render_styled_help "Updater Help" "main" >&2
  else
    sed -n '/^# help-begin/,/^# help-end/{//!p;}' "$0" >&2
  fi
  exit 0
}

if [ $# -gt 0 ]; then
  case "$1" in
    node|patches|check|notes|_wrapper-check) SUBCMD="$1"; shift ;;
    help)
      shift
      case "${1:-}" in
        node|patches|check|notes) SUBCMD="$1" ;;
      esac
      usage ;;
  esac
fi

if [ "$SUBCMD" = "notes" ] && [ $# -gt 0 ]; then
  case "$1" in
    dsh|termux) NOTES_TARGET="$1"; shift ;;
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
    --since)
      [ $# -ge 2 ] || { ui_err "Usage" "--since requires a version"; ui_hint "Run '${DSH_CMD_NAME:-dsh} update -h' for usage."; exit 2; }
      SINCE_VER="$2"; shift ;;
    --all) SHOW_ALL=1 ;;
    --lang)
      [ $# -ge 2 ] || { ui_err "Usage" "--lang requires 'zh' or 'en'"; ui_hint "Run '${DSH_CMD_NAME:-dsh} update -h' for usage."; exit 2; }
      case "$2" in
        zh|en) NOTES_LANG="$2" ;;
        *) ui_err "Usage" "invalid --lang value '$2' (expected 'zh' or 'en')"; exit 2 ;;
      esac
      shift ;;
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
    ui_err "Runtime" "glibc Node not found at $(dsh_display_path "$NODE_BIN")"
    ui_hint "Install or rebuild with: bash scripts/setup.sh"
    exit 1
  fi
  if [ ! -d "$APP_DIR/node_modules/@deepseek-ai/dsh" ]; then
    ui_err "Runtime" "dsh is not installed in $(dsh_display_path "$APP_DIR")"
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
  loc="$(curl -sIo /dev/null --retry 2 --retry-delay 1 --connect-timeout 10 --max-time 20 \
    -w '%{redirect_url}' \
    "https://github.com/$REPO/releases/latest" 2>/dev/null || true)"
  tag="${loc##*/}"
  case "$tag" in
    v*|dsh-*) printf '%s\n' "$tag" ;;
    *) return 1 ;;
  esac
}

# Fetch `@deepseek-ai/dsh` dist-tags as clean JSON `{ "latest": "...", ... }`.
fetch_dist_tags_json() {
  if command -v timeout >/dev/null 2>&1; then
    timeout 30 env -u LD_PRELOAD PATH="$PATH:$(glibc_prefix)/bin" "$NODE_BIN" "$NPM_CLI" \
      view @deepseek-ai/dsh dist-tags --json --fetch-timeout=15000 --fetch-retries=2 2>/dev/null || true
  else
    run_glibc_node "$NODE_BIN" "$NPM_CLI" view @deepseek-ai/dsh dist-tags --json \
      --fetch-timeout=15000 --fetch-retries=2 2>/dev/null || true
  fi
}

machinery_signature() {
  local dir="$1"
  {
    cat "$dir/VERSION" 2>/dev/null
    cat "$dir/NODE_VERSION" 2>/dev/null || true
    cat "$dir/lib/common.sh" "$dir/lib/patches.sh" "$dir/scripts/update.sh" 2>/dev/null
    cat "$dir/lib/changelog.mjs" "$dir/CHANGELOG.md" "$dir/CHANGELOG.en.md" 2>/dev/null || true
    cat "$dir"/patches/*.mjs "$dir"/patches/*.patch 2>/dev/null || true
  } | cksum
}

validate_patch_set() {
  local dir="$1" f missing=0 entries entry patch pinned_node
  for f in lib/common.sh lib/patches.sh scripts/update.sh patches/apply.mjs patches/rules.mjs VERSION; do
    [ -f "$dir/$f" ] || { echo "!! patch set missing $f: $dir" >&2; missing=1; }
  done
  if [ -f "$dir/NODE_VERSION" ]; then
    pinned_node="$(tr -d '[:space:]' < "$dir/NODE_VERSION" 2>/dev/null || true)"
    if [ -z "$pinned_node" ] || ! validate_node_version "$pinned_node" >/dev/null 2>&1; then
      echo "!! invalid NODE_VERSION in patch set ($pinned_node): $dir" >&2
      missing=1
    fi
  fi
  [ "$missing" = 0 ] || return 1

  entries="$(bash -c 'source "$1"; printf "%s\n" "${DSH_PATCH_SET[@]}"' _ "$dir/lib/patches.sh" 2>/dev/null)" || {
    echo "!! cannot source $dir/lib/patches.sh" >&2
    return 1
  }
  while IFS= read -r entry; do
    [ -n "$entry" ] || continue
    patch="${entry%%:*}"
    [ -f "$dir/patches/$patch" ] || { echo "!! missing registered patch: $patch" >&2; missing=1; }
  done <<< "$entries"
  [ "$missing" = 0 ] || return 1

  local node_exec=""
  if declare -F _dsh_patch_node >/dev/null 2>&1; then
    node_exec="$(_dsh_patch_node "$APP_DIR" 2>/dev/null || true)"
  fi
  if [ -z "$node_exec" ]; then
    node_exec="$(command -v node 2>/dev/null || true)"
  fi
  if [ -z "$node_exec" ] || [ ! -x "$node_exec" ]; then
    echo "!! no working Node.js binary found to validate staged patch set: $dir" >&2
    return 1
  fi
  run_glibc_node "$node_exec" --check "$dir/patches/apply.mjs" || {
    echo "!! syntax error in staged patches/apply.mjs: $dir" >&2
    return 1
  }
  run_glibc_node "$node_exec" --check "$dir/patches/rules.mjs" || {
    echo "!! syntax error in staged patches/rules.mjs: $dir" >&2
    return 1
  }
  if [ -f "$dir/lib/changelog.mjs" ]; then
    run_glibc_node "$node_exec" --check "$dir/lib/changelog.mjs" || {
      echo "!! syntax error in staged lib/changelog.mjs: $dir" >&2
      return 1
    }
  fi
  DSH_PATCH_RULES="$dir/patches/rules.mjs" run_glibc_node "$node_exec" "$dir/patches/apply.mjs" check-rules >/dev/null || {
    echo "!! staged patches/rules.mjs failed check-rules: $dir" >&2
    return 1
  }
}

stage_patch_set() {
  local dest="$1" work="$2" pkg
  mkdir -p "$dest"
  if [ -n "$FROM_PATH" ]; then
    if [ -d "$FROM_PATH" ]; then
      cp -R "$FROM_PATH/lib" "$FROM_PATH/scripts" "$FROM_PATH/patches" "$dest/" 2>/dev/null || true
      cp "$FROM_PATH/VERSION" "$dest/" 2>/dev/null || true
      [ -f "$FROM_PATH/NODE_VERSION" ] && cp "$FROM_PATH/NODE_VERSION" "$dest/" 2>/dev/null || true
      [ -f "$FROM_PATH/CHANGELOG.md" ] && cp "$FROM_PATH/CHANGELOG.md" "$dest/" 2>/dev/null || true
      [ -f "$FROM_PATH/CHANGELOG.en.md" ] && cp "$FROM_PATH/CHANGELOG.en.md" "$dest/" 2>/dev/null || true
    elif [ -f "$FROM_PATH" ]; then
      tar -xzf "$FROM_PATH" -C "$dest" lib scripts patches VERSION 2>/dev/null || {
        echo "!! --from: $FROM_PATH is not a valid patch-set tarball" >&2
        return 1
      }
      tar -xzf "$FROM_PATH" -C "$dest" NODE_VERSION 2>/dev/null \
        || tar -xzf "$FROM_PATH" -C "$dest" ./NODE_VERSION 2>/dev/null || true
      tar -xzf "$FROM_PATH" -C "$dest" CHANGELOG.md 2>/dev/null \
        || tar -xzf "$FROM_PATH" -C "$dest" ./CHANGELOG.md 2>/dev/null || true
      tar -xzf "$FROM_PATH" -C "$dest" CHANGELOG.en.md 2>/dev/null \
        || tar -xzf "$FROM_PATH" -C "$dest" ./CHANGELOG.en.md 2>/dev/null || true
    else
      echo "!! --from: path not found: $FROM_PATH" >&2
      return 1
    fi
    return 0
  fi

  pkg="$work/dsh-termux-patches.tar.gz"
  curl -fsSL --retry 2 --retry-delay 2 --connect-timeout 15 --max-time 60 -o "$pkg" \
    "https://github.com/$REPO/releases/latest/download/dsh-termux-patches.tar.gz" || {
    echo "!! failed to download dsh-termux-patches.tar.gz from $REPO" >&2
    return 1
  }
  local verify_rc=0
  dsh_verify_release_sha256 "$pkg" "dsh-termux-patches.tar.gz" \
    "https://github.com/$REPO/releases/latest/download/SHA256SUMS" "$work" || verify_rc=$?
  case "$verify_rc" in
    0|2) ;;
    *) return 1 ;;
  esac
  tar -xzf "$pkg" -C "$dest" lib scripts patches VERSION || {
    echo "!! downloaded patch-set archive has unexpected layout" >&2
    return 1
  }
  tar -xzf "$pkg" -C "$dest" NODE_VERSION 2>/dev/null \
    || tar -xzf "$pkg" -C "$dest" ./NODE_VERSION 2>/dev/null || true
  tar -xzf "$pkg" -C "$dest" CHANGELOG.md 2>/dev/null \
    || tar -xzf "$pkg" -C "$dest" ./CHANGELOG.md 2>/dev/null || true
  tar -xzf "$pkg" -C "$dest" CHANGELOG.en.md 2>/dev/null \
    || tar -xzf "$pkg" -C "$dest" ./CHANGELOG.en.md 2>/dev/null || true
}

stage_and_validate_patch_set() {
  local dest="$1" work="$2"
  stage_patch_set "$dest" "$work" && validate_patch_set "$dest"
}

install_machinery_from_stage() {
  dsh_install_machinery "$1" "$RUNTIME_DIR"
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
  write_dsh_wrapper "$wrapper" "$NODE_BIN" "$dsh_bin" "$updater" "$BIN_DIR"
  mkdir -p "$BIN_DIR"
  ln -sf "$wrapper" "$BIN_DIR/dsh"
}

# --- Release notes helpers & subcommand: notes -------------------------------

_changelog_script() {
  if [ -f "$RUNTIME_DIR/lib/changelog.mjs" ]; then
    printf '%s\n' "$RUNTIME_DIR/lib/changelog.mjs"
  elif [ -f "$BASE_DIR/lib/changelog.mjs" ]; then
    printf '%s\n' "$BASE_DIR/lib/changelog.mjs"
  fi
}

# Priority: --lang (one-shot) > DSH_LANG (env) > Android getprop > LC_ALL/LANG > en.
_resolve_notes_lang() {
  local raw="" gp=""
  if [ -n "${NOTES_LANG:-}" ]; then
    raw="$NOTES_LANG"
  elif [ -n "${DSH_LANG:-}" ]; then
    raw="$DSH_LANG"
  else
    if command -v getprop >/dev/null 2>&1; then
      gp="getprop"
    elif [ -x /system/bin/getprop ]; then
      gp="/system/bin/getprop"
    fi
    if [ -n "$gp" ]; then
      raw="$("$gp" persist.sys.locale 2>/dev/null || true)"
      [ -n "$raw" ] || raw="$("$gp" persist.sys.language 2>/dev/null || true)"
      [ -n "$raw" ] || raw="$("$gp" ro.product.locale 2>/dev/null || true)"
    fi
    [ -n "$raw" ] || raw="${LC_ALL:-${LANG:-}}"
  fi
  case "$raw" in
    zh*|ZH*) printf 'zh\n' ;;
    *)       printf 'en\n' ;;
  esac
}

_changelog_file() {
  local lang="${1:-$(_resolve_notes_lang)}"
  local primary="CHANGELOG.md" fallback="CHANGELOG.en.md"
  if [ "$lang" = "en" ]; then
    primary="CHANGELOG.en.md"
    fallback="CHANGELOG.md"
  fi
  local name
  for name in "$primary" "$fallback"; do
    if [ -f "$RUNTIME_DIR/$name" ]; then
      printf '%s\n' "$RUNTIME_DIR/$name"
      return 0
    elif [ -f "$BASE_DIR/$name" ]; then
      printf '%s\n' "$BASE_DIR/$name"
      return 0
    fi
  done
}

# Fetch/refresh CI-compiled upstream dsh changelog from the orphan `upstream-notes`
# branch (plain CDN GET, never touches api.github.com), falling back to local cache.
_upstream_changelog_file() {
  local lang="${1:-$(_resolve_notes_lang)}" want_ver="${2:-}"
  local name="UPSTREAM_CHANGELOG.md"
  [ "$lang" = "en" ] && name="UPSTREAM_CHANGELOG.en.md"

  local cached=""
  if [ -f "$RUNTIME_DIR/$name" ]; then
    cached="$RUNTIME_DIR/$name"
  elif [ -f "$BASE_DIR/$name" ]; then
    cached="$BASE_DIR/$name"
  fi

  local need_fetch=0 ttl="${DSH_UPSTREAM_NOTES_TTL:-21600}"
  if [ -z "$cached" ]; then
    need_fetch=1
  elif [ -n "$want_ver" ] && ! grep -qE "^## v${want_ver//./\\.}( |\$)" "$cached" 2>/dev/null; then
    need_fetch=1
  elif [[ "$ttl" =~ ^[1-9][0-9]*$ ]]; then
    local now mtime=0
    now="$(date +%s 2>/dev/null || echo 0)"
    mtime="$(stat -c %Y "$cached" 2>/dev/null || stat -f %m "$cached" 2>/dev/null || echo 0)"
    if [ "$now" -gt 0 ] && [ "$mtime" -gt 0 ] && [ $(( now - mtime )) -ge "$ttl" ]; then
      need_fetch=1
    fi
  fi

  if [ "$need_fetch" = "1" ] && [ "${DSH_UPSTREAM_NOTES_OFFLINE:-0}" != "1" ]; then
    local base_url="${DSH_UPSTREAM_NOTES_BASE_URL:-https://raw.githubusercontent.com/${REPO}/upstream-notes}"
    local target_dir="$RUNTIME_DIR" tmp=""
    [ -d "$target_dir" ] && [ -w "$target_dir" ] || target_dir="${TMPDIR:-$HOME/.cache/dsh-termux}"
    mkdir -p "$target_dir" 2>/dev/null || true
    tmp="$(mktemp "$target_dir/.upstream-notes.XXXXXX" 2>/dev/null || true)"
    if [ -n "$tmp" ]; then
      if curl -fsSL --connect-timeout 2 --max-time 4 "${base_url}/${name}" -o "$tmp" 2>/dev/null \
        && grep -q '^## v' "$tmp" 2>/dev/null; then
        if [ "$target_dir" = "$RUNTIME_DIR" ] && mv -f "$tmp" "$RUNTIME_DIR/$name" 2>/dev/null; then
          cached="$RUNTIME_DIR/$name"
        else
          mv -f "$tmp" "$target_dir/$name" 2>/dev/null && cached="$target_dir/$name" || rm -f "$tmp" 2>/dev/null || true
        fi
      else
        rm -f "$tmp" 2>/dev/null || true
      fi
    fi
  fi

  [ -n "$cached" ] && [ -f "$cached" ] && printf '%s\n' "$cached"
}

_run_changelog_node() {
  if [ -n "${DSH_PATCH_NODE:-}" ] && [ -x "$DSH_PATCH_NODE" ]; then
    "$DSH_PATCH_NODE" "$@"
  elif [ -x "$NODE_BIN" ]; then
    run_glibc_node "$NODE_BIN" "$@"
  elif command -v node >/dev/null 2>&1; then
    node "$@"
  else
    return 1
  fi
}

_render_fallback_link() {
  local title="$1" url="$2"
  local cols="${TERM_COLS:-60}" styled_url
  styled_url="$(_format_tty_url "$url")"
  if [ "$cols" -lt 64 ]; then
    printf ' %s▸%s %s%s%s%s\n' "$DS_BLUE_450" "$NC" "$BOLD" "$DS_TEXT" "$title" "$NC"
    printf '   %s╰%s %s\n\n' "$DS_DIM" "$NC" "$styled_url"
  else
    printf '  %s▸%s %s%s%s%s\n' "$DS_BLUE_450" "$NC" "$BOLD" "$DS_TEXT" "$title" "$NC"
    printf '    %s╰%s  %s\n\n' "$DS_DIM" "$NC" "$styled_url"
  fi
}

show_termux_update_notes() {
  local old_ver="${1:-}" new_ver="${2:-}"
  [ "${DSH_NO_CHANGELOG:-0}" = "1" ] && return 0
  [ -n "$new_ver" ] && [ "$new_ver" != "unknown" ] || return 0
  [ "$old_ver" != "$new_ver" ] || return 0
  local lang script file
  lang="$(_resolve_notes_lang)"
  script="$(_changelog_script || true)"
  file="$(_changelog_file "$lang" || true)"
  [ -n "$script" ] && [ -n "$file" ] || return 0

  local old_clean="${old_ver#v}" new_clean="${new_ver#v}"
  local title url cmd="${DSH_CMD_NAME:-dsh}"
  local -a args=(local "$file" --to "$new_ver" --mode summary)
  if _dsh_semver_parts "$old_clean" >/dev/null 2>&1; then
    args+=(--since "$old_clean")
    title="What's New · dsh-termux (v${old_clean} -> v${new_clean})"
    url="https://github.com/${REPO}/compare/v${old_clean}...v${new_clean}"
  else
    title="What's New · dsh-termux (v${new_clean})"
    url="https://github.com/${REPO}/releases/tag/v${new_clean}"
  fi
  args+=(
    --render --width "$TERM_COLS" --color "${USE_COLOR:-0}" --truecolor "${USE_TRUECOLOR:-0}"
    --title "$title" --footer-label "Full:" --footer-cmd "${cmd} update notes" --footer-url "$url"
  )

  local rendered
  rendered="$(_run_changelog_node "$script" "${args[@]}" 2>/dev/null || true)"
  [ -n "$rendered" ] || return 0
  printf '%s\n\n' "$rendered"
}

show_upstream_update_notes() {
  local old_ver="${1:-}" new_ver="${2:-}"
  [ "${DSH_NO_CHANGELOG:-0}" = "1" ] && return 0
  [ -n "$new_ver" ] && [ "$new_ver" != "unknown" ] || return 0
  [ "$old_ver" != "$new_ver" ] || return 0

  local old_clean="${old_ver#v}" new_clean="${new_ver#v}" link label cmd="${DSH_CMD_NAME:-dsh}"
  if _dsh_semver_parts "$old_clean" >/dev/null 2>&1; then
    link="https://github.com/${UPSTREAM_REPO}/compare/dsh-v${old_clean}...dsh-v${new_clean}"
    label="What's New · @deepseek-ai/dsh (${old_clean} -> ${new_clean})"
  else
    link="https://github.com/${UPSTREAM_REPO}/releases/tag/dsh-v${new_clean}"
    label="What's New · @deepseek-ai/dsh (${new_clean})"
  fi

  local lang script ufile rendered=""
  lang="$(_resolve_notes_lang)"
  script="$(_changelog_script || true)"
  ufile="$(_upstream_changelog_file "$lang" "$new_clean" || true)"
  if [ -n "$script" ] && [ -n "$ufile" ]; then
    local -a args=(local "$ufile" --to "$new_clean" --mode summary)
    if _dsh_semver_parts "$old_clean" >/dev/null 2>&1; then
      args+=(--since "$old_clean")
    fi
    args+=(
      --render --width "$TERM_COLS" --color "${USE_COLOR:-0}" --truecolor "${USE_TRUECOLOR:-0}"
      --title "$label" --footer-label "Full:" --footer-cmd "${cmd} update notes dsh" --footer-url "$link"
    )
    rendered="$(_run_changelog_node "$script" "${args[@]}" 2>/dev/null || true)"
  fi

  if [ -n "$rendered" ]; then
    printf '%s\n\n' "$rendered"
  else
    _render_fallback_link "$label" "$link"
  fi
  return 0
}

# One-time self-heal for v3.1.3 runtimes whose old dsh_install_machinery did not
# copy lib/changelog.mjs or CHANGELOG*.md during the first-hop upgrade.
_ensure_local_changelog_assets() {
  local work="$1"
  local have_script have_file heal_stage
  have_script="$(_changelog_script || true)"
  have_file="$(_changelog_file || true)"
  [ -n "$have_script" ] && [ -n "$have_file" ] && return 0
  [ "${DSH_NO_CHANGELOG:-0}" = "1" ] && return 1
  [ -z "$FROM_PATH" ] || return 1

  heal_stage="$work/heal-stage"
  stage_patch_set "$heal_stage" "$work" || return 1
  mkdir -p "$RUNTIME_DIR/lib" || return 1
  if [ -z "$have_script" ] && [ -f "$heal_stage/lib/changelog.mjs" ]; then
    dsh_atomic_install_file "$heal_stage/lib/changelog.mjs" "$RUNTIME_DIR/lib/changelog.mjs" || return 1
  fi
  if [ -f "$heal_stage/CHANGELOG.md" ]; then
    dsh_atomic_install_file "$heal_stage/CHANGELOG.md" "$RUNTIME_DIR/CHANGELOG.md" || return 1
  fi
  if [ -f "$heal_stage/CHANGELOG.en.md" ]; then
    dsh_atomic_install_file "$heal_stage/CHANGELOG.en.md" "$RUNTIME_DIR/CHANGELOG.en.md" || return 1
  fi
  [ -n "$(_changelog_script || true)" ] && [ -n "$(_changelog_file || true)" ]
}

cmd_notes() {
  ui_header "Release Notes"
  local lang script file target_ver out cmd="${DSH_CMD_NAME:-dsh}" work=""
  lang="$(_resolve_notes_lang)"
  script="$(_changelog_script || true)"

  if [ "$NOTES_TARGET" = "dsh" ]; then
    target_ver="${SPEC:-$(local_dsh_version 2>/dev/null || true)}"
    if [ -z "$target_ver" ] || [ "$target_ver" = "unknown" ]; then
      target_ver="$(_read_installed_dsh_version_fast 2>/dev/null || true)"
    fi
    local want_clean=""
    [ -n "$target_ver" ] && [ "$target_ver" != "unknown" ] && want_clean="${target_ver#v}"
    file="$(_upstream_changelog_file "$lang" "$want_clean" || true)"
    if [ -z "$script" ] || [ -z "$file" ]; then
      local url="https://github.com/${UPSTREAM_REPO}/releases"
      [ -n "$want_clean" ] && url="https://github.com/${UPSTREAM_REPO}/releases/tag/dsh-v${want_clean}"
      _render_fallback_link "Release Notes · @deepseek-ai/dsh${want_clean:+ (${want_clean})}" "$url"
      return 0
    fi
    local -a uargs=(local "$file" --mode full --fallback-latest)
    if [ "$SHOW_ALL" = "1" ]; then
      uargs+=(--all)
    elif [ -n "$SINCE_VER" ]; then
      uargs+=(--since "$SINCE_VER")
      [ -n "$SPEC" ] && uargs+=(--to "$SPEC")
    elif [ -n "$want_clean" ]; then
      uargs+=(--to "$want_clean")
    fi
    uargs+=(
      --render --width "$TERM_COLS" --color "${USE_COLOR:-0}" --truecolor "${USE_TRUECOLOR:-0}"
      --footer-label "Upstream:" --footer-url "https://github.com/${UPSTREAM_REPO}/releases"
    )
    out="$(_run_changelog_node "$script" "${uargs[@]}" 2>/dev/null || true)"
    if [ -z "$out" ]; then
      _render_fallback_link "Release Notes · @deepseek-ai/dsh" "https://github.com/${UPSTREAM_REPO}/releases"
      return 0
    fi
    printf '%s\n\n' "$out"
    return 0
  fi

  file="$(_changelog_file "$lang" || true)"
  if [ -z "$script" ] || [ -z "$file" ]; then
    make_work_dir work "notes-heal"
    run_with_spinner "Installing missing release notes..." "$work/heal.log" \
      _ensure_local_changelog_assets "$work" || true
    script="$(_changelog_script || true)"
    file="$(_changelog_file "$lang" || true)"
  fi
  if [ -z "$script" ] || [ -z "$file" ]; then
    ui_err "Notes" "Local CHANGELOG.md or lib/changelog.mjs not found."
    ui_hint "Run '${cmd} update patches --force' once, or view online: https://github.com/${REPO}/releases"
    exit 1
  fi

  target_ver="${SPEC:-$(local_project_version)}"
  local -a args=(local "$file" --mode full --fallback-latest)
  if [ "$SHOW_ALL" = "1" ]; then
    args+=(--all)
  elif [ -n "$SINCE_VER" ]; then
    args+=(--since "$SINCE_VER")
    [ -n "$SPEC" ] && args+=(--to "$SPEC")
  elif [ -n "$target_ver" ] && [ "$target_ver" != "unknown" ]; then
    args+=(--to "$target_ver")
  fi
  args+=(
    --render --width "$TERM_COLS" --color "${USE_COLOR:-0}" --truecolor "${USE_TRUECOLOR:-0}"
    --footer-label "Upstream dsh:" --footer-cmd "${cmd} update notes dsh" --footer-url "https://github.com/${UPSTREAM_REPO}/releases"
  )
  out="$(_run_changelog_node "$script" "${args[@]}" 2>/dev/null || true)"
  if [ -z "$out" ]; then
    ui_warn "Notes" "No matching entries in $(basename "$file")."
    exit 1
  fi
  printf '%s\n\n' "$out"
}

# --- Synchronous launch-time wrapper update check (_wrapper-check) -----------

_update_check_file() {
  printf '%s/.update-check\n' "$RUNTIME_DIR"
}

_read_installed_dsh_version_fast() {
  local pkg="$APP_DIR/node_modules/@deepseek-ai/dsh/package.json"
  [ -f "$pkg" ] || { printf 'unknown\n'; return 0; }
  sed '1s/^/ /' "$pkg" \
    | sed -n 's/.*[[:space:]{,]"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' \
    | head -n 1
}

_parse_dist_tag_field() {
  local json="$1" key="$2"
  printf '%s' "$json" \
    | sed -n "s/.*\"${key}\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p" \
    | head -n 1
}

_read_update_check_state() {
  local file="$1" k v
  CHECKED_AT=0
  CHECK_FAILED=0
  SEEN_TERMUX=""
  SEEN_DSH_LATEST=""
  SEEN_DSH_NEXT=""
  SEEN_DSH_ALPHA=""
  [ -f "$file" ] || return 0
  while IFS='=' read -r k v || [ -n "$k" ]; do
    case "$k" in
      CHECKED_AT)      [[ "$v" =~ ^[0-9]+$ ]] && CHECKED_AT="$v" ;;
      CHECK_FAILED)    [ "$v" != 1 ] || CHECK_FAILED=1 ;;
      SEEN_TERMUX)     SEEN_TERMUX="$v" ;;
      SEEN_DSH_LATEST) SEEN_DSH_LATEST="$v" ;;
      SEEN_DSH_NEXT)   SEEN_DSH_NEXT="$v" ;;
      SEEN_DSH_ALPHA)  SEEN_DSH_ALPHA="$v" ;;
    esac
  done < "$file"
}

_write_update_check_state() {
  local file="$1" dir tmp
  dir="$(dirname "$file")"
  mkdir -p "$dir" 2>/dev/null || return 0
  tmp="$(mktemp "$dir/.update-check.XXXXXX" 2>/dev/null)" || return 0
  {
    printf 'CHECKED_AT=%s\n' "${CHECKED_AT:-0}"
    printf 'CHECK_FAILED=%s\n' "${CHECK_FAILED:-0}"
    printf 'SEEN_TERMUX=%s\n' "${SEEN_TERMUX:-}"
    printf 'SEEN_DSH_LATEST=%s\n' "${SEEN_DSH_LATEST:-}"
    printf 'SEEN_DSH_NEXT=%s\n' "${SEEN_DSH_NEXT:-}"
    printf 'SEEN_DSH_ALPHA=%s\n' "${SEEN_DSH_ALPHA:-}"
  } > "$tmp" 2>/dev/null && mv "$tmp" "$file" 2>/dev/null || rm -f "$tmp" 2>/dev/null || true
}

_sync_update_check_snapshot() {
  local new_termux="${1:-}" tags_json="${2:-}" installed_dsh="${3:-}"
  local state_file CHECKED_AT CHECK_FAILED SEEN_TERMUX SEEN_DSH_LATEST SEEN_DSH_NEXT SEEN_DSH_ALPHA
  state_file="$(_update_check_file)"
  _read_update_check_state "$state_file"
  [ -n "$new_termux" ] && SEEN_TERMUX="v${new_termux#v}"
  if [ -n "$tags_json" ]; then
    local val
    val="$(_parse_dist_tag_field "$tags_json" latest || true)"; [ -n "$val" ] && SEEN_DSH_LATEST="$val"
    val="$(_parse_dist_tag_field "$tags_json" next || true)"; [ -n "$val" ] && SEEN_DSH_NEXT="$val"
    val="$(_parse_dist_tag_field "$tags_json" alpha || true)"; [ -n "$val" ] && SEEN_DSH_ALPHA="$val"
  elif [ -n "$installed_dsh" ] && [ "$installed_dsh" != "unknown" ]; then
    # Keep snapshots aligned when upgrading via -v without dist-tags JSON.
    [ "$SEEN_DSH_LATEST" = "$installed_dsh" ] || [ -z "$SEEN_DSH_LATEST" ] && SEEN_DSH_LATEST="$installed_dsh"
  fi
  CHECKED_AT="$(date +%s 2>/dev/null || echo 0)"
  CHECK_FAILED=0
  _write_update_check_state "$state_file"
}

cmd_wrapper_check() {
  [ "${DSH_NO_UPDATE_CHECK:-0}" = "1" ] && return 0
  [ -d "$RUNTIME_DIR" ] || return 0

  local state_file now ttl="${DSH_UPDATE_CHECK_TTL:-21600}"
  local CHECKED_AT CHECK_FAILED SEEN_TERMUX SEEN_DSH_LATEST SEEN_DSH_NEXT SEEN_DSH_ALPHA
  state_file="$(_update_check_file)"
  _read_update_check_state "$state_file"
  now="$(date +%s 2>/dev/null || echo 0)"
  [[ "$ttl" =~ ^(0|[1-9][0-9]*)$ ]] || ttl=21600
  if [ "$CHECK_FAILED" = 1 ] && [ "$ttl" -gt 300 ]; then ttl=300; fi
  if [ "$CHECKED_AT" -gt 0 ] && [ "$now" -ge "$CHECKED_AT" ] && [ $(( now - CHECKED_AT )) -lt "$ttl" ]; then
    return 0
  fi

  local latest_url tags_url loc remote_termux="" tags_json=""
  latest_url="${DSH_RELEASE_LATEST_URL:-https://github.com/$REPO/releases/latest}"
  tags_url="${DSH_NPM_DIST_TAGS_URL:-https://registry.npmjs.org/-/package/@deepseek-ai%2Fdsh/dist-tags}"
  loc="$(curl -sIo /dev/null --connect-timeout 2 --max-time 3 -w '%{redirect_url}' "$latest_url" 2>/dev/null || true)"
  case "${loc##*/}" in
    v*) remote_termux="${loc##*/}" ;;
  esac
  tags_json="$(curl -fsSL --connect-timeout 2 --max-time 3 "$tags_url" 2>/dev/null || true)"
  CHECK_FAILED=0
  if [ -z "$remote_termux" ] || [ -z "$tags_json" ]; then CHECK_FAILED=1; fi

  local local_ver installed_dsh cmd="${DSH_CMD_NAME:-dsh}" cols="${TERM_COLS:-60}"
  local_ver="$(local_project_version)"
  installed_dsh="$(_read_installed_dsh_version_fast)"
  [ -n "$installed_dsh" ] || installed_dsh="unknown"

  if [ -n "$remote_termux" ] && [ "$remote_termux" != "v${local_ver}" ] && [ "$remote_termux" != "$SEEN_TERMUX" ]; then
    local cmp_rc=0
    if _dsh_semver_parts "${remote_termux#v}" >/dev/null 2>&1 && _dsh_semver_parts "$local_ver" >/dev/null 2>&1; then
      dsh_version_cmp "${remote_termux#v}" "$local_ver" || cmp_rc=$?
      if [ "$cmp_rc" = "1" ]; then
        if [ "$cols" -lt 64 ]; then
          printf ' %s!%s %sdsh-termux%s %sv%s -> %s%s\n   %srun:%s %s%s update patches%s\n' \
            "$DS_AMBER" "$NC" "$DS_TEXT" "$NC" "$DS_MUTED" "$local_ver" "$remote_termux" "$NC" \
            "$DS_MUTED" "$NC" "$DS_BLUE_300" "$cmd" "$NC"
        else
          printf '  %s!%s  %sdsh-termux%s %sv%s -> %s%s  %s(run: %s update patches)%s\n' \
            "$DS_AMBER" "$NC" "$DS_TEXT" "$NC" "$DS_MUTED" "$local_ver" "$remote_termux" "$NC" \
            "$DS_MUTED" "$cmd" "$NC"
        fi
        SEEN_TERMUX="$remote_termux"
      fi
    fi
  fi

  if [ -n "$tags_json" ]; then
    local r_latest r_next r_alpha had_seed=0
    r_latest="$(_parse_dist_tag_field "$tags_json" latest || true)"
    r_next="$(_parse_dist_tag_field "$tags_json" next || true)"
    r_alpha="$(_parse_dist_tag_field "$tags_json" alpha || true)"
    if [ -n "$SEEN_DSH_LATEST" ] || [ -n "$SEEN_DSH_NEXT" ] || [ -n "$SEEN_DSH_ALPHA" ]; then
      had_seed=1
    fi
    if [ "$had_seed" = "0" ]; then
      [ -n "$r_latest" ] && SEEN_DSH_LATEST="$r_latest"
      [ -n "$r_next" ] && SEEN_DSH_NEXT="$r_next"
      [ -n "$r_alpha" ] && SEEN_DSH_ALPHA="$r_alpha"
    else
      local -a chg_tags=() chg_vers=()
      local t r_val s_val
      for t in latest next alpha; do
        case "$t" in
          latest) r_val="$r_latest"; s_val="$SEEN_DSH_LATEST" ;;
          next)   r_val="$r_next";   s_val="$SEEN_DSH_NEXT" ;;
          alpha)  r_val="$r_alpha";  s_val="$SEEN_DSH_ALPHA" ;;
        esac
        [ -n "$r_val" ] || continue
        if [ "$r_val" != "$s_val" ] && [ "$r_val" != "$installed_dsh" ]; then
          chg_tags+=("$t")
          chg_vers+=("$r_val")
          case "$t" in
            latest) SEEN_DSH_LATEST="$r_val" ;;
            next)   SEEN_DSH_NEXT="$r_val" ;;
            alpha)  SEEN_DSH_ALPHA="$r_val" ;;
          esac
        elif [ "$r_val" = "$installed_dsh" ]; then
          case "$t" in
            latest) SEEN_DSH_LATEST="$r_val" ;;
            next)   SEEN_DSH_NEXT="$r_val" ;;
            alpha)  SEEN_DSH_ALPHA="$r_val" ;;
          esac
        fi
      done
      if [ "${#chg_tags[@]}" -eq 1 ]; then
        if [ "$cols" -lt 64 ]; then
          printf ' %s!%s %sdsh %s%s -> %s%s%s\n   %srun:%s %s%s update -t %s%s\n' \
            "$DS_AMBER" "$NC" "$DS_TEXT" "${chg_tags[0]}" "$NC" "$DS_BLUE_300" "${chg_vers[0]}" "$NC" \
            "$DS_MUTED" "$NC" "$DS_BLUE_300" "$cmd" "${chg_tags[0]}" "$NC"
        else
          printf '  %s!%s  %sdsh update (%s):%s %s%s%s  %s(installed: %s · run: %s update -t %s)%s\n' \
            "$DS_AMBER" "$NC" "$DS_TEXT" "${chg_tags[0]}" "$NC" "$DS_BLUE_300" "${chg_vers[0]}" "$NC" \
            "$DS_MUTED" "$installed_dsh" "$cmd" "${chg_tags[0]}" "$NC"
        fi
      elif [ "${#chg_tags[@]}" -gt 1 ]; then
        local summary="" i
        for i in "${!chg_tags[@]}"; do
          [ -n "$summary" ] && summary+=", "
          summary+="${chg_tags[i]} ${chg_vers[i]}"
        done
        if [ "$cols" -lt 64 ]; then
          printf ' %s!%s %sdsh:%s %s\n   %srun:%s %s%s update%s\n' \
            "$DS_AMBER" "$NC" "$DS_TEXT" "$NC" "$summary" \
            "$DS_MUTED" "$NC" "$DS_BLUE_300" "$cmd" "$NC"
        else
          printf '  %s!%s  %sdsh updates:%s %s  %s(installed: %s · run: %s update)%s\n' \
            "$DS_AMBER" "$NC" "$DS_TEXT" "$NC" "$summary" \
            "$DS_MUTED" "$installed_dsh" "$cmd" "$NC"
        fi
      fi
    fi
  fi

  CHECKED_AT="$now"
  _write_update_check_state "$state_file"
  return 0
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

_apply_staged_patch_set() (
  local stage="$1"
  # shellcheck disable=SC1091
  source "$stage/lib/common.sh" || return 1
  # shellcheck disable=SC1091
  source "$stage/lib/patches.sh" || return 1
  dsh_apply_patch_set "$APP_DIR" "$stage/patches" || return 1
  configure_glibc_app_binaries "$APP_DIR"
)

cmd_patches() {
  ui_header "Patch Set Updater"
  require_runtime

  local work stage old_sig new_sig old_ver new_ver src_desc patch_summary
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
    src_desc="$(dsh_display_path "$FROM_PATH")"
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
  ui_ok "Staged" "v${new_ver} (Node.js patch engine verified)"

  old_sig="$(machinery_signature "$RUNTIME_DIR")"
  new_sig="$(machinery_signature "$stage")"

  # Auto-refresh installs the updater before the user chooses an app version.
  if [ "$old_sig" = "$new_sig" ] && [ "$FORCE" != 1 ] &&
     dsh_verify_patch_set "$APP_DIR" "$stage/patches" >/dev/null 2>&1; then
    ui_ok "Patch set" "already current (v${old_ver}; ${src_desc})"
    printf '     %s╰%s  %sPass --force to re-apply.%s\n\n' "$DS_DIM" "$NC" "$DS_MUTED" "$NC"
    return 0
  fi

  if ! run_with_spinner "Applying refreshed patch set..." "$work/apply.log" \
    _apply_staged_patch_set "$stage"; then
    ui_err "Patches" "Failed to apply refreshed patch set."
    dump_log_on_error "$work/apply.log"
    if grep -qF 'appears already patched without a matching manifest' "$work/apply.log" 2>/dev/null; then
      ui_hint "Legacy v2 patches detected without a v3 manifest. Run '${DSH_CMD_NAME:-dsh} update -v $(local_dsh_version) -y' (or '-t alpha -y') to refresh pristine packages."
    else
      ui_hint "See PATCHES.md to update any drifted rule."
    fi
    exit 1
  fi
  patch_summary="$(dsh_summarize_patch_log "$work/apply.log")"
  ui_ok "Patches" "$patch_summary"

  install_machinery_from_stage "$stage"
  ui_ok "Machinery" "v${old_ver} -> v${new_ver}"
  # shellcheck disable=SC1091
  source "$RUNTIME_DIR/lib/common.sh"
  rewrite_launcher
  if [ "${DSH_SKIP_LAUNCHER_REWRITE:-0}" = "1" ]; then
    ui_ok "Launcher" "preserved (${DSH_CMD_NAME:-dsh-staging})"
  else
    ui_ok "Launcher" "$(dsh_display_path "$BIN_DIR/dsh") -> $(dsh_display_path "$RUNTIME_DIR/bin/dsh")"
  fi

  print_completion "$new_ver" "patches v${old_ver} -> v${new_ver}" \
    "dsh $(local_dsh_version) · Node v$(local_node_version)" "patches"
  _sync_update_check_snapshot "$new_ver" "" "" || true
  show_termux_update_notes "$old_ver" "$new_ver" || true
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
    v="$(curl -fsSL --retry 2 --connect-timeout 10 --max-time 20 \
      "https://raw.githubusercontent.com/$REPO/main/NODE_VERSION" 2>/dev/null \
      | tr -d '[:space:]' || true)"
  fi
  v="${v#v}"
  [ -n "$v" ] || return 1
  printf '%s' "$v"
}

cmd_node() {
  ui_header "Node.js Updater"
  if [ -n "$TAG" ]; then
    ui_err "Usage" "-t/--tag is not supported with 'update node' (use -v <X.Y.Z>)."
    ui_hint "Run '${DSH_CMD_NAME:-dsh} update -h' for usage."
    exit 2
  fi
  if [ ! -d "$RUNTIME_DIR" ]; then
    ui_err "Runtime" "Runtime directory not found at $(dsh_display_path "$RUNTIME_DIR")"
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
    if ! ask_yes_no "Install Node.js from $(dsh_display_path "$FROM_PATH")?"; then
      ui_info "Status" "Aborted by user."
      exit 1
    fi
    staged="$RUNTIME_DIR/node.new.$$"
    CLEANUP_DIRS+=("$staged")
    if ! run_with_spinner "Staging & verifying Node.js from $(dsh_display_path "$FROM_PATH")..." "$work/install.log" \
      dsh_stage_and_swap_node "$work" "$FROM_PATH" "$target_ver" "$staged" "$NODE_ROOT" 0; then
      ui_err "Node.js" "Failed to install Node.js from $(dsh_display_path "$FROM_PATH")."
      dump_log_on_error "$work/install.log"
      exit 1
    fi
    ui_ok "Node.js" "installed from $(dsh_display_path "$FROM_PATH") (${LAST_ELAPSED}s)"
  else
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

    local node_archive
    node_archive="$(dsh_node_archive_name "$target_ver")"
    if [[ "$node_archive" == *.tar.gz ]]; then
      ui_info "Node.js" "xz not found; using .tar.gz fallback (install xz-utils for smaller downloads)"
    fi
    if ! run_with_spinner "Downloading & verifying Node.js v${target_ver}..." "$work/dl.log" \
      dsh_download_and_verify_node "$target_ver" "$work"; then
      ui_err "Download" "Failed to download or verify Node.js v${target_ver}."
      dump_log_on_error "$work/dl.log"
      ui_hint "You can set DSH_NODE_MIRROR=<mirror> or pass --from <local-tarball>."
      exit 1
    fi
    ui_ok "Verified" "${node_archive} (SHA-256 OK, ${LAST_ELAPSED}s)"

    staged="$RUNTIME_DIR/node.new.$$"
    CLEANUP_DIRS+=("$staged")
    if ! run_with_spinner "Installing & verifying Node.js v${target_ver}..." "$work/install.log" \
      dsh_stage_and_swap_node "$work" "$work/${node_archive}" "$target_ver" "$staged" "$NODE_ROOT" 0; then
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

  local latest_tag="" remote_ver="" ver_cmp_rc=0
  run_with_spinner "Checking latest dsh-termux release..." "$work/rel.log" \
    latest_release_tag || true
  latest_tag="$(tr -d '[:space:]' < "$work/rel.log" 2>/dev/null || true)"
  [ -n "$latest_tag" ] || return 0

  remote_ver="${latest_tag#v}"
  if _dsh_semver_parts "$remote_ver" >/dev/null 2>&1 && _dsh_semver_parts "$local_ver" >/dev/null 2>&1; then
    dsh_version_cmp "$remote_ver" "$local_ver" || ver_cmp_rc=$?
    case "$ver_cmp_rc" in
      0)
        ui_ok "Patch set" "current (${latest_tag})"
        return 0 ;;
      2)
        ui_ok "Patch set" "ahead of latest (v${local_ver} > ${latest_tag})"
        return 0 ;;
    esac
  else
    if [ "$latest_tag" = "v${local_ver}" ]; then
      ui_ok "Patch set" "current (${latest_tag})"
      return 0
    fi
    if [ "$local_ver" != "unknown" ]; then
      ui_ok "Patch set" "keeping local v${local_ver} (non-semver vs ${latest_tag})"
      return 0
    fi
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
  export DSH_UPDATER_REFRESHED_FROM="$local_ver"
  exec bash "$RUNTIME_DIR/scripts/update.sh" "${ORIG_ARGV[@]}"
}

_highest_dist_tag_ver() {
  local tags_json="${1:-}" best="" k v cmp_rc
  [ -n "$tags_json" ] || return 1
  for k in latest next alpha; do
    v="$(_parse_dist_tag_field "$tags_json" "$k" || true)"
    [ -n "$v" ] || continue
    _dsh_semver_parts "$v" >/dev/null 2>&1 || continue
    if [ -z "$best" ]; then
      best="$v"
    else
      cmp_rc=0; dsh_version_cmp "$v" "$best" || cmp_rc=$?
      [ "$cmp_rc" = "1" ] && best="$v"
    fi
  done
  [ -n "$best" ] || return 1
  printf '%s\n' "$best"
}

pick_target_spec() {
  local tags_json="$1" current_ver="${2:-}"
  local default_spec="${DSH_DEFAULT_SPEC:-latest}"
  if [ "$default_spec" = "highest" ]; then
    default_spec="$(_highest_dist_tag_ver "$tags_json" || echo "latest")"
  fi
  if [ -n "$SPEC" ]; then
    printf '@deepseek-ai/dsh@%s\n' "$SPEC"
    return
  fi
  if [ -n "$TAG" ]; then
    printf '@deepseek-ai/dsh@%s\n' "$TAG"
    return
  fi
  if [ "$DSH_ASSUME_YES" = "1" ]; then
    printf '@deepseek-ai/dsh@%s\n' "$default_spec"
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
      elif [ "${DSH_BOOTSTRAP_INSTALL:-0}" = "1" ] && { [ "$v" = "$default_spec" ] || [ "$k" = "$default_spec" ]; }; then
        badge="  ${DS_GREEN}(recommended)${NC}"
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
  if ! read -r -p "  ${DS_BLUE_450}▸${NC} Select [1-$((i - 1)), 0=exact, Enter=${default_spec}]: " choice; then
    ui_err "Input" "Unexpected EOF while reading selection (pass -y, -t <tag>, or -v <ver>)."
    exit 1
  fi
  if [ -z "$choice" ]; then
    printf '@deepseek-ai/dsh@%s\n' "$default_spec"
    return
  fi
  if [ "$choice" = "0" ]; then
    if ! read -r -p "  ${DS_BLUE_450}▸${NC} Exact version (e.g. ${DSH_NPM_SUPPORT_FLOOR}): " SPEC; then
      ui_err "Input" "Unexpected EOF while reading version (pass -v <ver>)."
      exit 1
    fi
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
  ui_warn "Select" "unrecognized choice '$choice'; defaulting to ${default_spec}"
  printf '@deepseek-ai/dsh@%s\n' "$default_spec"
}

cmd_dsh() {
  local is_bootstrap="${DSH_BOOTSTRAP_INSTALL:-0}"
  if [ "$is_bootstrap" = "1" ]; then
    ui_stage_header "dsh Install"
    if [ ! -x "$NODE_BIN" ]; then
      ui_err "Runtime" "glibc Node not found at $(dsh_display_path "$NODE_BIN")"
      exit 1
    fi
    mkdir -p "$APP_DIR"
    [ -f "$APP_DIR/package.json" ] || printf '{"private":true}\n' > "$APP_DIR/package.json"
  else
    ui_header "Updater"
    require_runtime
  fi

  local work node_ver old_node_ver target_node_ver node_archive staged proj_ver current_ver tags_json target_spec target_ver floor_rc new_ver patch_summary mig_warn mig_warn_v04
  make_work_dir work "dsh"

  if ! run_with_spinner "Checking glibc Node..." "$work/node.log" configure_glibc_node "$NODE_BIN"; then
    ui_err "Runtime" "Failed to configure glibc Node."
    dump_log_on_error "$work/node.log"
    exit 1
  fi

  if [ "$is_bootstrap" != "1" ]; then
    auto_refresh_machinery "$work"
  fi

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
    node_archive="$(dsh_node_archive_name "$target_node_ver")"
    if ! run_with_spinner "Downloading & verifying Node.js v${target_node_ver}..." "$work/node-dl.log" \
      dsh_download_and_verify_node "$target_node_ver" "$work"; then
      ui_err "Node.js" "Failed to download or verify Node.js v${target_node_ver}."
      dump_log_on_error "$work/node-dl.log"
      ui_hint "Try again with DSH_NODE_MIRROR=<mirror> or '${DSH_CMD_NAME:-dsh} update node --from <tarball>'."
      exit 1
    fi
    staged="$RUNTIME_DIR/node.new.$$"
    CLEANUP_DIRS+=("$staged")
    if ! run_with_spinner "Installing & verifying Node.js v${target_node_ver}..." "$work/node-install.log" \
      dsh_stage_and_swap_node "$work" "$work/${node_archive}" "$target_node_ver" "$staged" "$NODE_ROOT" 0; then
      ui_err "Node.js" "Failed to configure or swap Node.js v${target_node_ver}."
      dump_log_on_error "$work/node-install.log"
      exit 1
    fi
    node_ver="$(local_node_version)"
    ui_ok "Node.js" "v${old_node_ver} -> v${node_ver}"
  fi

  proj_ver="$(local_project_version)"
  if [ "$is_bootstrap" = "1" ] && [ ! -f "$APP_DIR/node_modules/@deepseek-ai/dsh/lib/bin.js" ]; then
    current_ver="none"
  else
    current_ver="$(local_dsh_version)"
    ui_info "Installed" "dsh ${current_ver} (dsh-termux v${proj_ver} · Node v${node_ver})"
  fi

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

  # Downgrade guard: prevent `dsh update -y` from silently pulling 0.4.x/next
  # back to an older `latest` (0.3.x rejects v3 workspace/schedule stores).
  local down_rc=0 cur_v04=0 tgt_v04=0
  if _dsh_semver_parts "$current_ver" >/dev/null 2>&1; then
    dsh_version_cmp "$target_ver" "$current_ver" || down_rc=$?
    if [ "$down_rc" = "2" ]; then
      ui_warn "Downgrade" "target dsh ${target_ver} is older than installed ${current_ver}"
      dsh_version_cmp "$current_ver" "0.4.0-alpha.1" || cur_v04=$?
      dsh_version_cmp "$target_ver" "0.4.0-alpha.1" || tgt_v04=$?
      if { [ "$cur_v04" = "0" ] || [ "$cur_v04" = "1" ]; } && [ "$tgt_v04" = "2" ]; then
        ui_warn "Storage" "dsh 0.3.x rejects v3 workspace.json / schedule.json written by 0.4.0+ ('version-mismatch')."
      fi
      if [ "$FORCE" != "1" ]; then
        if [ "$DSH_ASSUME_YES" = "1" ]; then
          ui_err "Downgrade" "Refusing silent downgrade ${current_ver} -> ${target_ver} under -y."
          ui_hint "Pass --force to downgrade, or target a newer release (e.g. -t alpha or -v <ver>)."
          exit 1
        fi
        prompted_menu=0
        if ! ask_yes_no "Downgrade dsh ${current_ver} -> ${target_ver}?" no; then
          ui_info "Status" "Aborted by user."
          exit 1
        fi
        prompted_menu=1
      fi
    fi
  fi

  ui_info "Target" "@deepseek-ai/dsh@${target_ver}"
  if [ "$prompted_menu" = "0" ] && ! ask_yes_no "Install @deepseek-ai/dsh@${target_ver}?"; then
    ui_info "Status" "Aborted by user."
    exit 1
  fi

  local unmanifested_pkgs="" unmanifested_bak="" pkg bak_pkg pkg_name
  if ! unmanifested_pkgs="$(dsh_list_unmanifested_packages "$APP_DIR" "$PATCHES_DIR")"; then
    ui_err "Patches" "Cannot inspect installed patches; npm install was not started."
    exit 1
  fi
  if [ -n "$unmanifested_pkgs" ]; then
    unmanifested_bak="$work/unmanifested-bak"
    mkdir -p "$unmanifested_bak"
    while IFS= read -r pkg; do
      [ -n "$pkg" ] || continue
      if [ -d "$APP_DIR/node_modules/@deepseek-ai/$pkg" ]; then
        mv "$APP_DIR/node_modules/@deepseek-ai/$pkg" "$unmanifested_bak/$pkg"
      fi
    done <<< "$unmanifested_pkgs"
    ui_info "Migrate" "refreshing legacy-patched packages for v3 patch manifest"
  fi

  cd "$APP_DIR"
  if ! run_with_spinner "Installing @deepseek-ai/dsh@${target_ver} ..." "$work/npm.log" \
    run_glibc_node "$NODE_BIN" "$NPM_CLI" install "@deepseek-ai/dsh@${target_ver}" --ignore-scripts --no-audit --no-fund; then
    if [ -n "$unmanifested_bak" ] && [ -d "$unmanifested_bak" ]; then
      for bak_pkg in "$unmanifested_bak"/*; do
        [ -e "$bak_pkg" ] || continue
        pkg_name="$(basename "$bak_pkg")"
        rm -rf "$APP_DIR/node_modules/@deepseek-ai/$pkg_name"
        mv "$bak_pkg" "$APP_DIR/node_modules/@deepseek-ai/$pkg_name" 2>/dev/null || true
      done
    fi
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
    if _dsh_semver_parts "$current_ver" >/dev/null 2>&1 && [ "$current_ver" != "$target_ver" ]; then
      ui_hint "App files were updated to ${target_ver} without patches. Roll back with: ${DSH_CMD_NAME:-dsh} update -v ${current_ver} -y --force"
    fi
    ui_hint "See PATCHES.md to update the failing patch."
    exit 1
  fi
  patch_summary="$(dsh_summarize_patch_log "$work/patches.log")"
  ui_ok "Patches" "$patch_summary"

  if ! run_with_spinner "Configuring glibc ELFs..." "$work/elf.log" \
    configure_glibc_app_binaries "$APP_DIR"; then
    ui_err "Runtime" "Failed to configure bundled glibc ELFs."
    dump_log_on_error "$work/elf.log"
    exit 1
  fi
  if [ "$is_bootstrap" != "1" ]; then
    rewrite_launcher
    ui_ok "Runtime" "glibc ELFs & launcher updated"
  else
    ui_ok "Runtime" "glibc ELFs configured"
  fi

  new_ver="$(local_dsh_version)"
  mig_warn="$(dsh_warn_removed_agent_loop_agents "$target_ver" "${DSH_HOME:-$HOME/.dsh}" 2>&1 || true)"
  if [ -n "$mig_warn" ]; then
    ui_warn "Migration" "legacy agent-loop 'agents:' detected (not modified)"
    dump_warn_text "$mig_warn"
  fi
  mig_warn_v04="$(dsh_warn_v04_migrations "$target_ver" "${DSH_HOME:-$HOME/.dsh}" "$current_ver" 2>&1 || true)"
  if [ -n "$mig_warn_v04" ]; then
    ui_warn "Migration" "dsh 0.4.0+ storage/config migration notices (not modified)"
    dump_warn_text "$mig_warn_v04"
  fi

  _sync_update_check_snapshot "$proj_ver" "${tags_json:-}" "$new_ver" || true
  if [ "$is_bootstrap" = "1" ]; then
    return 0
  fi

  print_completion "$proj_ver" "dsh ${current_ver} -> ${new_ver}" \
    "Node v${node_ver} · Termux arm64" "dsh"
  if [ "${DSH_UPDATER_REFRESHED:-0}" = "1" ] && { [ -z "$(_changelog_script || true)" ] || [ -z "$(_changelog_file || true)" ]; }; then
    _ensure_local_changelog_assets "$work" >/dev/null 2>&1 || true
  fi
  if [ -n "${DSH_UPDATER_REFRESHED_FROM:-}" ] && [ "$DSH_UPDATER_REFRESHED_FROM" != "$proj_ver" ]; then
    show_termux_update_notes "$DSH_UPDATER_REFRESHED_FROM" "$proj_ver" || true
  fi
  if [ "$current_ver" != "$new_ver" ] && [ "$down_rc" != "2" ]; then
    show_upstream_update_notes "$current_ver" "$new_ver" || true
  fi
}

# Single compound block so bash parses through exit before self-updates run.
{
  case "$SUBCMD" in
    check)          cmd_check ;;
    node)           cmd_node ;;
    patches)        cmd_patches ;;
    notes)          cmd_notes ;;
    _wrapper-check) cmd_wrapper_check ;;
    dsh)            cmd_dsh ;;
  esac
  exit $?
}
