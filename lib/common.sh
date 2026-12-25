#!/data/data/com.termux/files/usr/bin/bash
# common.sh — shared helpers for the dsh-termux install, runtime, and update scripts.
# Sourced by scripts/* and packaging/install.sh. No shebang execution.

# --- Terminal UI (DeepSeek Harness palette) --------------------------------
# Single source of truth for the CLI look. The block between the
# dsh-ui-embed markers below is copied VERBATIM into packaging/install.sh,
# which must render its header/download/progress standalone before any
# tarball exists; tests/static.sh fails if the two copies ever drift.
# Every other script sources this file and calls the shared helpers.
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

# Indent captured WARNING lines in amber under the same rail.
dump_warn_text() {
  local text="$1" line trimmed
  [ -n "$text" ] || return 0
  while IFS= read -r line || [ -n "$line" ]; do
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

# Lightweight section header for sub-stages invoked by setup.sh / staging.sh.
# Standalone runs get the full ui_header banner; orchestrated runs (DSH_SUBSTAGE=1)
# get a compact section divider instead of repeating the full brand header.
ui_stage_header() {
  local title="$1"
  if [ "${DSH_SUBSTAGE:-0}" = "1" ]; then
    printf '\n  %s▸%s %s%s%s%s\n' "$DS_BLUE_450" "$NC" "$BOLD" "$DS_TEXT" "$title" "$NC"
  else
    ui_header "$title"
  fi
}

# --- Prompt helpers -------------------------------------------------------

# Ask a yes/no question. Default is YES. Returns 0 (yes) or 1 (no).
# Honors DSH_ASSUME_YES=1 (from the -y flag): returns the default without asking.
ask_yes_no() {
  local prompt="$1"
  local default="${2:-yes}"   # yes | no
  if [ "${DSH_ASSUME_YES:-0}" = "1" ]; then
    printf '  %s·%s  %s%-11s%s %s%s%s\n' \
      "$DS_BLUE_300" "$NC" "$DS_MUTED" "Auto-yes" "$NC" \
      "$DS_MUTED" "$prompt" "$NC"
    [ "$default" = "yes" ]
    return $?
  fi
  local ans hint="Y/n"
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

# Ask for a value with a default; validates input with a validator function.
#   ask_input <var_name> <prompt> <default> <validator_func>
# The validator receives the candidate as $1 and returns 0 if valid.
ask_input() {
  local var="$1" prompt="$2" default="$3" validator="$4"
  if [ "${DSH_ASSUME_YES:-0}" = "1" ]; then
    printf -v "$var" '%s' "$default"
    printf '  %s·%s  %s%-11s%s %s%s -> %s%s%s\n' \
      "$DS_BLUE_300" "$NC" "$DS_MUTED" "Auto-yes" "$NC" \
      "$DS_MUTED" "$prompt" "$DS_TEXT" "$default" "$NC"
    return 0
  fi
  local val err=""
  while :; do
    printf '  %s?%s  %s%s%s %s[%s]:%s ' \
      "$DS_BLUE_450" "$NC" "$DS_TEXT" "$prompt" "$NC" \
      "$DS_MUTED" "$default" "$NC"
    if ! read -r val; then
      ui_err "Input" "Unexpected EOF while reading input (pass -y for defaults)."
      return 1
    fi
    val="${val:-$default}"
    # 空默认 + 空输入 = 用户接受「无值」语义: 直接放行, 由调用方归一 (如
    # setup.sh 的 ${DSH_APP_DIR:-$DSH_RUNTIME_DIR/app})。空串此刻若再交给
    # validator (validate_abs_path 等) 必被拒, 提示里「empty = 默认」的承诺
    # 就成了交互死循环 (architecture 审计实测确认)。default 非空时 val 已
    # 回落为 default, 不会走到这里, 各原有调用点行为不变。
    if [ -z "$val" ]; then
      printf -v "$var" '%s' "$val"
      return 0
    fi
    if [ -z "$validator" ]; then
      printf -v "$var" '%s' "$val"
      return 0
    fi
    if err="$("$validator" "$val" 2>&1)"; then
      printf -v "$var" '%s' "$val"
      return 0
    fi
    ui_warn "Input" "Invalid input, please try again."
    err="${err#"${err%%[![:space:]]*}"}"
    [ -n "$err" ] && ui_hint "$err"
  done
}

# --- Validators -----------------------------------------------------------

# Absolute path, no whitespace or shell/wrapper metacharacters.
validate_abs_path() {
  local p="$1"
  [[ "$p" =~ ^/ ]] || { echo "   (must be an absolute path starting with /)"; return 1; }
  [[ ! "$p" =~ [[:space:]] ]] || { echo "   (must not contain whitespace — npm and the ELF loader path dislike it)"; return 1; }
  case "$p" in
    *'$'*|*'`'*|*'"'*|*'\'*)
      echo "   (must not contain shell metacharacters: \$ \` \" \\)"
      return 1 ;;
  esac
  return 0
}

# Supported Node.js version range (dsh 0.2.3+ engines + CVE-2026-143945 floor
# for the 26.x line: JSON.parse() V8 UAF affects 26.x < 26.15.1; 24.x unaffected).
DSH_NODE_VERSION_REQ="^24.22.3 || >=26.15.1"

# Semantic version X.Y.Z matching DSH_NODE_VERSION_REQ (^24.22.3 || >=26.15.1).
validate_node_version() {
  local v="${1#v}"
  if ! [[ "$v" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "   (expected X.Y.Z, e.g. 24.24.0)"
    return 1
  fi
  local major minor patch
  IFS=. read -r major minor patch <<<"$v"
  if [ "$major" -eq 24 ]; then
    if [ "$minor" -gt 22 ] || { [ "$minor" -eq 22 ] && [ "$patch" -ge 3 ]; }; then
      return 0
    fi
  elif [ "$major" -eq 26 ]; then
    if [ "$minor" -gt 15 ] || { [ "$minor" -eq 15 ] && [ "$patch" -ge 1 ]; }; then
      return 0
    fi
  elif [ "$major" -gt 26 ]; then
    return 0
  fi
  echo "   (dsh-termux requires Node ${DSH_NODE_VERSION_REQ}; you entered ${v})"
  return 1
}

# A bare port number 1..65535.
validate_port() {
  local p="$1"
  [[ "$p" =~ ^[0-9]+$ ]] && [ "$p" -ge 1 ] && [ "$p" -le 65535 ]
}

# --- glibc Node ------------------------------------------------------------

# Termux's glibc prefix; exported inside a glibc-runner shell, defaulted here.
glibc_prefix() {
  echo "${GLIBC_PREFIX:-/data/data/com.termux/files/usr/glibc}"
}

# Run the configured Node the same way the generated `dsh` wrapper does.
#   run_glibc_node <node_bin> [args...]
run_glibc_node() {
  local node_bin="$1"; shift
  env -u LD_PRELOAD PATH="$PATH:$(glibc_prefix)/bin" "$node_bin" "$@"
}

# Point the official Node binary's ELF interpreter at Termux's glibc loader so
# the kernel can exec node DIRECTLY instead of running it through `grun`.
#
# Why this matters: grun launches a glibc binary as `ld.so <binary>` (the final
# `exec ... ld.so $@` in glibc-runner.sh). The program the kernel executed is
# then the LOADER, so `/proc/self/exe` — and therefore Node's
# `process.execPath` — is `ld-linux-aarch64.so.1`, not node. dsh re-spawns
# `process.execPath` to run helpers, including the `dsh web` browser handoff,
# which therefore died with:
#     ld-linux-aarch64.so.1: unrecognized option '--input-type=module'
# grun additionally word-splits its arguments (`source ... $@` and
# `exec ld.so $@`, both unquoted), so `dsh "two words"` arrived as two argv
# entries. Exec'ing node directly fixes both.
#
# ONLY --set-interpreter. Combining it with --set-rpath in a single patchelf run
# produces a Node binary that SEGFAULTS (verified on node 22.20.0 + patchelf
# 0.19.1/aarch64: either option alone is fine, the two together are not). No
# rpath is needed anyway — Termux's glibc loader already searches its own lib dir.
#
# The swap is copy -> patch -> verify -> atomic rename, never an in-place
# rewrite. A running dsh has this binary mmap'd, and rewriting those pages under
# it raises SIGBUS/SIGSEGV and kills the live process (this is exactly how an
# in-place `grun -c` killed a running `dsh web` during development). `mv` only
# replaces the directory entry, so running processes keep their inode untouched,
# and verifying the patched copy first means a bad patch can never replace a
# working node.
#
# Shared copy -> patchelf --set-interpreter -> optional probe -> atomic mv.
# ONLY --set-interpreter (never pass the rpath flag alongside it: segfaults arm64 Node).
_dsh_patchelf_set_interpreter() {
  local bin="$1" loader="$2" verify_exec="${3:-0}"
  local current staged version=""
  current="$(patchelf --print-interpreter "$bin" 2>/dev/null || true)"
  if [ "$current" = "$loader" ]; then
    echo "    ELF already configured for direct exec: $(basename "$bin")"
    return 0
  fi
  staged="$bin.dsh-configure.$$"
  rm -f "$staged"
  echo "    Configuring $(basename "$bin") for direct exec (interpreter -> $loader) ..."
  if ! cp "$bin" "$staged"; then
    rm -f "$staged"
    echo "!! patchelf helper: could not stage copy of $bin" >&2
    return 1
  fi
  chmod +x "$staged"
  if ! patchelf --set-interpreter "$loader" "$staged"; then
    rm -f "$staged"
    echo "!! patchelf helper: patchelf failed on $bin" >&2
    return 1
  fi
  if [ "$verify_exec" = "1" ]; then
    version="$(env -u LD_PRELOAD "$staged" --version 2>/dev/null || true)"
    if [ -z "$version" ]; then
      rm -f "$staged"
      echo "!! patchelf helper: patched binary does not run: $bin" >&2
      return 1
    fi
  fi
  if ! mv -f "$staged" "$bin"; then
    rm -f "$staged"
    echo "!! patchelf helper: failed to replace $bin" >&2
    return 1
  fi
  [ -n "$version" ] && echo "    Configured $(basename "$bin") for direct exec: $version"
  return 0
}

#   configure_glibc_node <node_bin>
configure_glibc_node() {
  local node_bin="$1" prefix loader
  prefix="$(glibc_prefix)"
  if [ ! -x "$node_bin" ]; then
    echo "!! configure_glibc_node: '$node_bin' is missing or not executable" >&2
    return 1
  fi
  if ! command -v patchelf >/dev/null 2>&1; then
    echo "!! configure_glibc_node: patchelf not found (it ships with glibc-runner)" >&2
    return 1
  fi
  loader="$(ls "$prefix"/lib/ld-linux-*.so.* 2>/dev/null | head -1 || true)"
  if [ -z "$loader" ]; then
    echo "!! configure_glibc_node: no glibc loader found in $prefix/lib" >&2
    return 1
  fi
  _dsh_patchelf_set_interpreter "$node_bin" "$loader" 1
}

# Point bundled glibc ELF executables inside app/node_modules (such as dsh
# 0.2.3+'s @deepseek-ai/libreoffice-kit-linux-arm64-glibc/bin/dsoffice) at
# Termux's glibc loader using the same atomic pattern. Static binaries are untouched.
#
#   configure_glibc_app_binaries <app_dir>
configure_glibc_app_binaries() {
  local app_dir="$1" prefix loader bin current
  prefix="$(glibc_prefix)"
  command -v patchelf >/dev/null 2>&1 || return 0
  loader="$(ls "$prefix"/lib/ld-linux-*.so.* 2>/dev/null | head -1 || true)"
  [ -n "$loader" ] || return 0

  local candidates=(
    "$app_dir/node_modules/@deepseek-ai/libreoffice-kit-linux-arm64-glibc/bin/dsoffice"
  )
  for bin in "${candidates[@]}"; do
    [ -f "$bin" ] || continue
    current="$(patchelf --print-interpreter "$bin" 2>/dev/null || true)"
    [ -n "$current" ] || continue
    _dsh_patchelf_set_interpreter "$bin" "$loader" 0 || return 1
  done
}

# --- Node.js fetch, SHA-256 verification & atomic swap ----------------------

dsh_sha256_file() {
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

# Verify a downloaded release asset against a published SHA256SUMS file.
# Returns:
#   0 — SHA-256 matched
#   1 — verification failed (network/HTTP error != 404, missing entry, mismatch,
#       or HTTP 404 with DSH_REQUIRE_CHECKSUM=1)
#   2 — SHA256SUMS not published (HTTP 404) and DSH_REQUIRE_CHECKSUM != 1
dsh_verify_release_sha256() {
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
  actual="$(dsh_sha256_file "$file")" || return 1
  if [ "${actual,,}" != "${expected,,}" ]; then
    echo "!! SHA-256 mismatch for $asset_name" >&2
    echo "   expected: $expected" >&2
    echo "   actual  : $actual" >&2
    return 1
  fi
  echo "    SHA-256 verified: $actual"
  return 0
}

dsh_extract_node_archive() {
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

# Download node-v<ver>-linux-arm64.tar.xz and verify its SHA-256 against SHASUMS256.txt.
dsh_download_and_verify_node() {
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

  if ! curl -fsSL --retry 2 --retry-delay 2 --connect-timeout 15 --max-time 300 \
    -o "$tarball" "${mirror}/v${target_ver}/${tarball_name}"; then
    echo "!! failed to download ${mirror}/v${target_ver}/${tarball_name}" >&2
    return 1
  fi
  if ! curl -fsSL --retry 2 --retry-delay 2 --connect-timeout 15 --max-time 30 \
    -o "$shasums" "${mirror}/v${target_ver}/SHASUMS256.txt"; then
    echo "!! failed to download ${mirror}/v${target_ver}/SHASUMS256.txt" >&2
    return 1
  fi

  expected="$(awk -v f="$tarball_name" '$2 == f || $2 == ("*" f) { print $1; exit }' "$shasums")"
  if ! [[ "$expected" =~ ^[0-9a-fA-F]{64}$ ]]; then
    echo "!! SHASUMS256.txt missing valid SHA-256 entry for $tarball_name" >&2
    return 1
  fi
  actual="$(dsh_sha256_file "$tarball")" || return 1
  if [ "${actual,,}" != "${expected,,}" ]; then
    echo "!! SHA-256 mismatch for $tarball_name" >&2
    echo "   expected: $expected" >&2
    echo "   actual  : $actual" >&2
    return 1
  fi
  echo "    SHA-256 verified: $actual"
}

# Stage a Node.js archive/dir, optionally configure ELF interpreter, verify
# version + npm-cli.js, and atomically swap into <target_node_root>.
#   dsh_stage_and_swap_node <work> <src> <expected_ver> <staged> <node_root> [skip_configure=0]
dsh_stage_and_swap_node() {
  local work="$1" src="$2" expected_ver="$3" staged="$4" target_root="$5" skip_cfg="${6:-0}"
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
    if ! dsh_extract_node_archive "$src" "$extract_dir"; then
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
  if [ ! -f "$staged/lib/node_modules/npm/bin/npm-cli.js" ]; then
    rm -rf "$staged"
    echo "!! staged Node.js missing bundled npm (lib/node_modules/npm/bin/npm-cli.js)" >&2
    return 1
  fi

  if [ "$skip_cfg" != "1" ]; then
    if ! configure_glibc_node "$staged/bin/node"; then
      rm -rf "$staged"
      return 1
    fi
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

  mkdir -p "$(dirname "$target_root")"
  backup="${target_root}.old.$$"
  rm -rf "$backup"
  if [ -e "$target_root" ]; then
    if ! mv "$target_root" "$backup"; then
      rm -rf "$staged"
      echo "!! failed to back up existing $target_root" >&2
      return 1
    fi
  fi
  if ! mv "$staged" "$target_root"; then
    [ -e "$backup" ] && mv "$backup" "$target_root" 2>/dev/null || true
    rm -rf "$staged"
    echo "!! failed to swap staged Node.js into $target_root (rolled back)" >&2
    return 1
  fi
  rm -rf "$backup"
  echo "    Swapped Node.js -> v${actual_ver}"
}

# --- dsh wrapper ----------------------------------------------------------

# Write the Termux `$BROWSER` opener the wrapper points at.
#
# dsh reaches $BROWSER from two call sites that need DIFFERENT Android intents:
#   - `dsh web` passes an http(s) URL, through the `open` package's bundled
#     freedesktop xdg-open (which consults $BROWSER before any desktop probe);
#   - host.openPath passes a FILE PATH for .html/.htm/.xhtml/.svg, because
#     dsh's native-path-opener prefers a named browser for documents a browser
#     renders and reads $BROWSER directly to find one.
# `am start -d <bare path>` cannot resolve an Intent (no scheme, exits 1), while
# TermuxOpenReceiver builds the content:// URI a file needs. So dispatch on the
# argument instead of forcing either tool to cover both.
#
#   write_dsh_opener <opener_path>
write_dsh_opener() {
  local opener="$1"
  cat > "$opener" << 'DSH_OPENER'
#!/data/data/com.termux/files/usr/bin/sh
# dsh-open — the $BROWSER opener the dsh wrapper installs on Termux.
# Generated by dsh-termux; regenerated by every install/update, so do not edit.
#
# `dsh web` hands this an http(s) URL, while dsh's native path opener hands it a
# FILE PATH for .html/.htm/.xhtml/.svg documents. Those need different Android
# intents: `am start -d <bare path>` cannot resolve an Intent, and only
# TermuxOpenReceiver builds the content:// URI a local file needs.
set -u

target="${1:-}"
if [ -z "$target" ]; then
  echo "dsh-open: expected one URL or file path" >&2
  exit 2
fi

case "$target" in
  # What a browser handoff actually means: am start -a VIEW -d <url>.
  http://*|https://*) tool=termux-open-url ;;
  # File paths (and any other scheme): termux-open handles both, and is what
  # Termux's own /usr/bin/xdg-open symlink points at.
  *) tool=termux-open ;;
esac

if ! command -v "$tool" >/dev/null 2>&1; then
  echo "dsh-open: $tool not found; it ships in Termux's termux-tools package" >&2
  exit 127
fi

exec "$tool" "$target"
DSH_OPENER
  chmod +x "$opener"
}

# Write the `dsh` launcher: it execs the configured Node DIRECTLY (never
# through grun) and teaches the browser handoff about Android. Emits the opener
# above next to it.
#
# Why not grun: see configure_glibc_node. grun runs `ld.so <node>`, which makes
# `process.execPath` the loader and breaks every dsh helper that re-spawns it —
# the `dsh web` browser handoff most visibly — and it word-splits arguments.
# This wrapper reproduces the minimal environment glibc-runner provided for
# node: no bionic LD_PRELOAD, Android TZ propagation, and glibc/bin appended as
# fallback on PATH.
#
# Why the $BROWSER line: `process.platform` is "linux" under glibc Node, so the
# `open` package that dsh hands `dsh web` URLs to prefers its own bundled
# freedesktop `xdg-open`. Android has no freedesktop desktop, so that script
# walks x-www-browser/firefox/lynx/w3m..., finds none, and exits 3 with
# "no method available". `$BROWSER` is the first hook it consults, and dsh's own
# native-path-opener reads it directly, so one variable fixes both without
# patching dsh.
#
#   write_dsh_wrapper <wrapper_path> <node_bin> <dsh_bin> [updater_path] [bin_dir]
#
# With <updater_path> set, the wrapper also owns a `dsh update` shortcut: when
# the FIRST argument is exactly "update", it execs bash on that updater with
# the remaining argv, so `dsh update -t next -y` runs the bundled
# update.sh with no repo checkout. Upstream dsh has no `update`
# subcommand or --update option (the CLI top level is only `web` and
# `plugin`, see upstream apps/cli/src/args.ts) and a bare `dsh update`
# previously died with "error: --profile <name> is required", so matching $1
# shadows nothing. Only $1 is ever inspected — inner arguments such as
# `--profile tui update ...` still pass through to the booted app untouched.
# Callers without an updater (e.g. CI's three-argument check) simply get no
# branch emitted; a surplus positional argument would be ignored regardless.
#
# packaging/install.sh sources this file out of the release tarball, so there is
# exactly one copy of these texts — no need to mirror them (CI verifies
# install.sh delegates instead of duplicating).
write_dsh_wrapper() {
  local wrapper="$1" node_bin="$2" dsh_bin="$3" updater="${4:-}" bin_dir_arg="${5:-}"
  local bin_dir opener runtime_dir app_dir
  bin_dir="$(dirname "$wrapper")"
  mkdir -p "$bin_dir"
  opener="$(cd "$bin_dir" && pwd)/dsh-open"
  runtime_dir="$(cd "$bin_dir/.." && pwd)"
  case "$dsh_bin" in
    */node_modules/@deepseek-ai/dsh/lib/bin.js)
      app_dir="${dsh_bin%/node_modules/@deepseek-ai/dsh/lib/bin.js}" ;;
    *)
      app_dir="$runtime_dir/app" ;;
  esac
  write_dsh_opener "$opener"
  cat > "$wrapper" << 'DSH_WRAPPER_HEAD'
#!/data/data/com.termux/files/usr/bin/bash
# dsh wrapper generated by dsh-termux (glibc Node, exec'd directly).
# Accepts the same arguments as the original dsh CLI.

# Node is exec'd DIRECTLY, not through grun. grun runs `ld.so <node>`, so
# /proc/self/exe — and thus process.execPath — became the glibc loader instead
# of node; dsh re-spawns process.execPath for helpers such as the `dsh web`
# browser handoff, which then failed with
# "ld-linux-aarch64.so.1: unrecognized option '--input-type=module'". grun also
# word-split its arguments, so `dsh "two words"` arrived as two argv entries.
# Node's ELF interpreter was pointed at Termux's glibc loader at install time
# (configure_glibc_node), so the two lines below are all the environment
# glibc-runner actually provided.

# Termux's bionic preload must not leak into a glibc process.
unset LD_PRELOAD
# Keep Termux's bionic bin dir ahead of glibc/bin so userland tools like `date`
# and `bash` use Android's tzdata/system integration; glibc binaries (node,
# dsoffice) find glibc libs directly via their patched ELF interpreter.
DSH_WRAPPER_HEAD
  printf 'export PATH="$PATH:%s/bin"\n' "$(glibc_prefix)" >> "$wrapper"
  cat >> "$wrapper" << 'DSH_WRAPPER_TZ'

# Propagate Android's system timezone into $TZ when unset: glibc Node.js does
# not read Android's persist.sys.timezone property on its own, so without $TZ
# both Node's Intl/Date APIs and scheduled tasks default to UTC. An inherited
# $TZ always wins.
if [ -z "${TZ:-}" ]; then
  _dsh_tz="$(getprop persist.sys.timezone 2>/dev/null || /system/bin/getprop persist.sys.timezone 2>/dev/null || true)"
  _dsh_tz="${_dsh_tz%$'\r'}"
  [ -n "$_dsh_tz" ] && export TZ="$_dsh_tz"
  unset _dsh_tz
fi

# Termux browser handoff: Android has no freedesktop desktop, so the bundled
# xdg-open that dsh's `open` dependency runs exits 3 with "no method available"
# and `dsh web` never reaches a browser. $BROWSER is the hook xdg-open consults
# first, and dsh's native path opener reads it directly; point both at the
# Android-intent opener beside this wrapper. An inherited $BROWSER always wins.
DSH_WRAPPER_TZ
  if [ -n "${DSH_WRAPPER_DSH_HOME:-}" ]; then
    printf 'export DSH_HOME="%s"\n' "$DSH_WRAPPER_DSH_HOME" >> "$wrapper"
  fi
  printf 'if [ -z "${BROWSER:-}" ] && [ -x "%s" ]; then export BROWSER="%s"; fi\n\n' \
    "$opener" "$opener" >> "$wrapper"
  # Update shortcut (see the function header): only $1 is intercepted; every
  # other invocation falls through to the real dsh untouched. The branch sits
  # after "unset LD_PRELOAD", so the updater inherits exactly the environment
  # the wrapper keeps for node. A missing updater script fails with its own
  # explicit message instead of dsh's unrelated "--profile required" error.
  if [ -n "$updater" ]; then
    cat >> "$wrapper" << DSH_WRAPPER_UPDATE
if [ "\${1:-}" = "update" ]; then
  if [ -f "${updater}" ]; then
    shift
    export DSH_RUNTIME_DIR="${runtime_dir}"
    export DSH_APP_DIR="${app_dir}"
DSH_WRAPPER_UPDATE
    if [ -n "$bin_dir_arg" ]; then
      printf '    export DSH_BIN_DIR="%s"\n' "$bin_dir_arg" >> "$wrapper"
    fi
    if [ "${DSH_WRAPPER_SKIP_LAUNCHER_REWRITE:-0}" = "1" ]; then
      printf '    export DSH_SKIP_LAUNCHER_REWRITE=1\n' >> "$wrapper"
    fi
    if [ -n "${DSH_WRAPPER_CMD_NAME:-}" ]; then
      printf '    export DSH_CMD_NAME="%s"\n' "$DSH_WRAPPER_CMD_NAME" >> "$wrapper"
    fi
    if [ -n "${DSH_WRAPPER_WEB_PORT:-}" ]; then
      printf '    export DSH_WEB_PORT="\${DSH_WEB_PORT:-%s}"\n' "$DSH_WRAPPER_WEB_PORT" >> "$wrapper"
    fi
    cat >> "$wrapper" << DSH_WRAPPER_UPDATE_EXEC
    exec bash "${updater}" "\$@"
  fi
  echo "dsh update: updater script not found at ${updater}" >&2
  echo "       reinstall the runtime, or run scripts/update.sh directly." >&2
  exit 127
fi

DSH_WRAPPER_UPDATE_EXEC
  fi
  printf 'exec "%s" --expose-internals "%s" "$@"\n' "$node_bin" "$dsh_bin" >> "$wrapper"
  chmod +x "$wrapper"
}

# --- npm support floor (ADR-001) ---------------------------------------------
# The npm install/update path only moves dsh to >= this version; earlier dsh is
# installed from its own release tarball instead. Below the floor, upstream lib
# shapes (fs-local, sandbox-local, client-connection, and pre-0.1.5 native
# addons) belong to retired patch generations that this patch set no longer
# carries. Both entry points resolve the requested target to ONE exact version
# and refuse it here, before npm rewrites anything.
DSH_NPM_SUPPORT_FLOOR="0.2.2-rc.5"
DSH_REPO="${DSH_REPO:-ErEbusE/dsh-termux}"

# _dsh_semver_parts <version> -> "<major> <minor> <patch> <prerelease>"
# Accepts plain X.Y.Z[-pre][+build]; drops build metadata (SemVer §10: it takes
# no part in precedence). Returns 1 when the shape is anything else.
_dsh_semver_parts() {
  local v="${1:-}" core pre maj min pat
  v="${v%%+*}"
  case "$v" in
    *-*) core="${v%%-*}"; pre="${v#*-}"; [ -n "$pre" ] || return 1 ;;
    *)   core="$v"; pre="" ;;
  esac
  [[ $core =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || return 1
  # Prerelease must be dot-separated non-empty [0-9A-Za-z-] identifiers: this is
  # what rejects "1.2.3-", "1.2.3-rc..1" and similar SemVer-invalid shapes.
  [ -z "$pre" ] || [[ $pre =~ ^[0-9A-Za-z-]+(\.[0-9A-Za-z-]+)*$ ]] || return 1
  IFS=. read -r maj min pat <<<"$core"   # IFS is scoped to `read`, never leaked
  printf '%s %s %s %s\n' "$maj" "$min" "$pat" "$pre"
}

# _dsh_prerelease_cmp <a> <b> -> 0 equal / 1 a>b / 2 a<b (SemVer §11.4).
# `local LC_ALL=C` is load-bearing: [[ < ]] collates through the locale, and
# prerelease identifiers must sort by ASCII, not by the user's collation.
_dsh_prerelease_cmp() {
  local LC_ALL=C
  local -a A B
  local i n x y
  IFS=. read -r -a A <<<"$1"
  IFS=. read -r -a B <<<"$2"
  n="${#A[@]}"; [ "${#B[@]}" -ge "$n" ] || n="${#B[@]}"
  for ((i = 0; i < n; i++)); do
    x="${A[i]}"; y="${B[i]}"
    if [[ $x =~ ^[0-9]+$ && $y =~ ^[0-9]+$ ]]; then
      [ "$x" -lt "$y" ] && return 2
      [ "$x" -gt "$y" ] && return 1
    elif [[ $x =~ ^[0-9]+$ ]]; then
      return 2                      # numeric identifiers rank below alphanumeric
    elif [[ $y =~ ^[0-9]+$ ]]; then
      return 1
    else
      [[ $x < $y ]] && return 2
      [[ $x > $y ]] && return 1
    fi
  done
  [ "${#A[@]}" -lt "${#B[@]}" ] && return 2
  [ "${#A[@]}" -gt "${#B[@]}" ] && return 1
  return 0
}

# dsh_version_cmp <a> <b> -> 0 equal / 1 a>b / 2 a<b / 3 either is not a version.
# Deliberately NOT `sort -V`, string compare, or npm's range matching: npm's
# range rules exclude prereleases in a way that is not precedence comparison.
dsh_version_cmp() {
  local pa pb am aj ap ao bm bj bp bo ca cb
  pa="$(_dsh_semver_parts "$1")" || return 3
  pb="$(_dsh_semver_parts "$2")" || return 3
  read -r am aj ap ao <<<"$pa"
  read -r bm bj bp bo <<<"$pb"
  # Zero-padded so a plain string compare IS a numeric compare.
  ca="$(printf '%010d.%010d.%010d' "$am" "$aj" "$ap")"
  cb="$(printf '%010d.%010d.%010d' "$bm" "$bj" "$bp")"
  [ "$ca" = "$cb" ] || { [[ $ca < $cb ]] && return 2 || return 1; }
  # Equal cores: an absent prerelease ranks HIGHER (SemVer §11.3).
  if [ -z "$ao" ] && [ -z "$bo" ]; then return 0; fi
  [ -n "$ao" ] || return 1
  [ -n "$bo" ] || return 2
  _dsh_prerelease_cmp "$ao" "$bo"
}

# dsh_version_below_floor <version> -> 0 below / 1 at or above / 3 unparsable.
dsh_version_below_floor() {
  local rc=0
  dsh_version_cmp "${1:-}" "$DSH_NPM_SUPPORT_FLOOR" || rc=$?
  case "$rc" in
    2) return 0 ;;
    0|1) return 1 ;;
    *) return 3 ;;
  esac
}

# dsh_floor_refusal <resolved-version> <verb> — the refusal both entry points
# print. It must name the version, the floor, the reason, and a path that
# actually exists: npm having a version says NOTHING about a matching project
# release, so the alternative is stated with that condition instead of a tag we
# would have to invent.
dsh_floor_refusal() {
  local v="$1" verb="${2:-install}"
  {
    echo "!! Refusing to $verb dsh $v: it is below the supported floor ($DSH_NPM_SUPPORT_FLOOR)."
    echo "   Nothing has been changed yet. The npm path of this project only supports dsh"
    echo "   >= $DSH_NPM_SUPPORT_FLOOR: earlier versions belong to retired patch"
    echo "   generations (and pre-0.1.5 builds also need retired native addons)."
    echo "   An older dsh installs from its own release tarball — first confirm that a"
    echo "   release carrying that dsh version (and its runtime asset) exists:"
    echo "     https://github.com/$DSH_REPO/releases"
    echo "   then install by release tag:         DSH_RELEASE=<release-tag> bash install.sh"
    echo "   or from a downloaded tarball:        bash install.sh -p <tarball>"
    echo "   A version on npm does not imply a matching release; without one that dsh"
    echo "   version cannot be installed by this project at all."
    echo "   Otherwise choose a version at or above $DSH_NPM_SUPPORT_FLOOR."
  } >&2
}

# dsh_spec_version <spec> -> the version/tag part of "@deepseek-ai/dsh@X".
# Prints nothing (rc 0) when the spec names the package without a version part,
# and returns 1 for anything that is not a scoped package spec.
dsh_spec_version() {
  local spec="${1:-}" rest
  case "$spec" in
    *@*) ;;
    *) return 1 ;;
  esac
  rest="${spec#*@}"                 # drop the scope's leading @
  case "$rest" in
    *@*) printf '%s' "${rest#*@}" ;;
    *) printf '%s' "" ;;            # "@deepseek-ai/dsh" == the latest dist-tag
  esac
}

# dsh_dist_tag_version <tag> <npm-dist-tags-output> -> the version that tag
# points at, or 1 when it is absent/unparsable. Parses npm's human-facing
# `{ latest: '0.1.5-rc.1', ... }`, which is what `npm view ... dist-tags` prints.
dsh_dist_tag_version() {
  local tag="$1" blob="${2:-}" line k v
  [ -n "$blob" ] || return 1
  while IFS= read -r line; do
    line="${line#\{}"; line="${line%\}*}"
    k="${line%%:*}"; v="${line#*:}"
    k="${k//[\"\' ]/}"; v="${v//[\"\' ]/}"
    [ -n "$k" ] || continue
    [ "$k" = "$tag" ] || continue
    _dsh_semver_parts "$v" >/dev/null 2>&1 || return 1
    printf '%s' "$v"
    return 0
  done < <(printf '%s\n' "$blob" | tr ',' '\n')
  return 1
}

# dsh_registry_version <node_bin> <npm_cli> <tag-or-range> -> exact version.
# One registry query; returns 1 when npm cannot resolve it. Never used as a
# fallback path for "we could not decide" — an unresolvable target is refused.
dsh_registry_version() {
  local out
  if command -v timeout >/dev/null 2>&1; then
    out="$(timeout 30 env -u LD_PRELOAD PATH="$PATH:$(glibc_prefix)/bin" "$1" "$2" \
      view "@deepseek-ai/dsh@$3" version --fetch-timeout=15000 --fetch-retries=2 2>/dev/null \
      | tr -d "\r'\" " || true)"
  else
    out="$(run_glibc_node "$1" "$2" view "@deepseek-ai/dsh@$3" version \
      --fetch-timeout=15000 --fetch-retries=2 2>/dev/null \
      | tr -d "\r'\" " || true)"
  fi
  [ -n "$out" ] || return 1
  _dsh_semver_parts "$out" >/dev/null 2>&1 || return 1
  printf '%s' "$out"
}

# dsh_resolve_target_version <spec> <node_bin> <npm_cli> [dist-tags-blob]
# The one place that turns a requested target into a single exact version:
#   * already a plain version  -> used as-is, no network;
#   * a dist-tag               -> looked up in the blob when given, else asked
#                                 of the registry;
#   * anything unresolvable    -> rc 1 (the caller refuses; it must never hand
#                                 the original spec back to npm).
dsh_resolve_target_version() {
  local spec="$1" node_bin="$2" npm_cli="$3" blob="${4:-}" want="" v=""
  want="$(dsh_spec_version "$spec")" || return 1
  [ -n "$want" ] || want="latest"
  if _dsh_semver_parts "$want" >/dev/null 2>&1; then
    printf '%s' "$want"
    return 0
  fi
  if [ -n "$blob" ]; then v="$(dsh_dist_tag_version "$want" "$blob" || true)"; fi
  if [ -z "$v" ]; then v="$(dsh_registry_version "$node_bin" "$npm_cli" "$want" || true)"; fi
  [ -n "$v" ] || return 1
  printf '%s' "$v"
}

# --- Post-update migration hints (read-only, never mutates $DSH_HOME) --------

# dsh_warn_removed_agent_loop_agents <target-version> [dsh-home]
# Upstream dsh 0.3.0-alpha.1 removed @deepseek-ai/dsh-agent-loop's config.agents
# field and rejected profiles that still declared `agents:` (even `agents: []`,
# which older Settings UI saves persisted alongside maxParallelToolCalls).
# Upstream dsh 0.3.0-rc.2 (#10488) restored startup compatibility: falsy values
# and empty arrays are silently ignored, and non-empty values log a deprecation
# warning without failing startup. Therefore only warn when updating into
# [0.3.0-alpha.1, 0.3.0-rc.2). Inspects user profile configs read-only; always
# returns 0.
dsh_warn_removed_agent_loop_agents() {
  local ver="${1:-}" dsh_home="${2:-${DSH_HOME:-$HOME/.dsh}}"
  local rc=0 f
  local -a hits=()
  dsh_version_cmp "$ver" "0.3.0-alpha.1" || rc=$?
  [ "$rc" -eq 0 ] || [ "$rc" -eq 1 ] || return 0
  rc=0
  dsh_version_cmp "$ver" "0.3.0-rc.2" || rc=$?
  [ "$rc" -eq 2 ] || return 0
  [ -d "$dsh_home" ] || return 0

  for f in \
    "$dsh_home/cordis.patch.yml" \
    "$dsh_home"/profiles/*/cordis.patch.yml \
    "$dsh_home"/profiles/*/cordis.yml; do
    [ -f "$f" ] || continue
    if awk '
      /^- / { in_loop = 0 }
      /^-?[[:space:]]*id:[[:space:]]*["'\'']?agent-loop["'\'']?([[:space:]]*(#.*)?)?$/ { in_loop = 1 }
      /^-?[[:space:]]*name:[[:space:]]*["'\'']?@deepseek-ai\/dsh-agent-loop["'\'']?([[:space:]]*(#.*)?)?$/ { in_loop = 1 }
      in_loop && /^[[:space:]]+agents:[[:space:]]*($|[^[:space:]])/ { found = 1; exit 0 }
      END { exit(found ? 0 : 1) }
    ' "$f"; then
      hits+=("$f")
    fi
  done

  [ "${#hits[@]}" -gt 0 ] || return 0
  echo
  echo "WARNING: dsh ${ver} removed @deepseek-ai/dsh-agent-loop's config.agents field"
  echo "         (including empty 'agents: []' written by older Settings UI saves)."
  echo "         Startup will fail with '$.agents expected nullable' until removed."
  echo "         Detected 'agents:' under agent-loop in (not modified automatically):"
  for f in "${hits[@]}"; do
    echo "           - $f"
  done
  echo "         Fix: remove the 'agents:' line/block under agent-loop (keep maxParallelToolCalls)."
  return 0
}

# dsh_warn_v04_migrations <target-version> [dsh-home] [prev-version]
# Upstream dsh 0.4.0-alpha.1 introduced two breaking local-state changes:
#   1. <DSH_HOME>/storages/workspace.json and schedule.json upgrade from v2 to
#      v3 on first launch (and sessions record `environment/change`), which
#      earlier 0.3.x builds reject with `version-mismatch`.
#   2. Legacy auxiliary-model fields in cordis.patch.yml / cordis.yml prevent
#      timeline-experimental, translator/cot-translation, and session-title-llm
#      from starting until migrated to `auxiliary-model-*` / `provider: llm`.
# When optional `prev-version` is >= 0.4.0-alpha.1, stays silent so 0.4.x -> 0.4.x
# upgrades do not repeat migration notices. Inspects user files read-only;
# always returns 0.
dsh_warn_v04_migrations() {
  local ver="${1:-}" dsh_home="${2:-${DSH_HOME:-$HOME/.dsh}}" prev_ver="${3:-}"
  local rc=0 prev_rc=0 f
  local -a storage_hits=() aux_hits=()
  dsh_version_cmp "$ver" "0.4.0-alpha.1" || rc=$?
  [ "$rc" -eq 0 ] || [ "$rc" -eq 1 ] || return 0
  if [ -n "$prev_ver" ] && _dsh_semver_parts "$prev_ver" >/dev/null 2>&1; then
    dsh_version_cmp "$prev_ver" "0.4.0-alpha.1" || prev_rc=$?
    if [ "$prev_rc" -eq 0 ] || [ "$prev_rc" -eq 1 ]; then
      return 0
    fi
  fi
  [ -d "$dsh_home" ] || return 0

  for f in \
    "$dsh_home/storages/workspace.json" \
    "$dsh_home/storages/schedule.json"; do
    [ -f "$f" ] || continue
    if ! grep -Eq '"version"[[:space:]]*:[[:space:]]*3([^0-9]|$)' "$f"; then
      storage_hits+=("$f")
    fi
  done

  for f in \
    "$dsh_home/cordis.patch.yml" \
    "$dsh_home"/profiles/*/cordis.patch.yml \
    "$dsh_home"/profiles/*/cordis.yml; do
    [ -f "$f" ] || continue
    if awk '
      /^- / || /^[[:space:]]*-[[:space:]]+(id|name):/ { plugin = "" }
      /^[[:space:]]*(-[[:space:]]+)?id:[[:space:]]*["'\'']?timeline-experimental["'\'']?([[:space:]]*(#.*)?)?$/ { plugin = "timeline" }
      /^[[:space:]]*(-[[:space:]]+)?name:[[:space:]]*["'\'']?@deepseek-ai\/dsh-timeline["'\'']?([[:space:]]*(#.*)?)?$/ { plugin = "timeline" }
      /^[[:space:]]*(-[[:space:]]+)?id:[[:space:]]*["'\'']?(translator|cot-translation)["'\'']?([[:space:]]*(#.*)?)?$/ { plugin = "translator" }
      /^[[:space:]]*(-[[:space:]]+)?name:[[:space:]]*["'\'']?@deepseek-ai\/dsh-experimental-(translator|client-ui-cot-translation)["'\'']?([[:space:]]*(#.*)?)?$/ { plugin = "translator" }
      /^[[:space:]]*(-[[:space:]]+)?id:[[:space:]]*["'\'']?session-title-llm["'\'']?([[:space:]]*(#.*)?)?$/ { plugin = "title" }
      /^[[:space:]]*(-[[:space:]]+)?name:[[:space:]]*["'\'']?@deepseek-ai\/dsh-session-title-(llm|first-prompt-llm|all-prompts-llm)["'\'']?([[:space:]]*(#.*)?)?$/ { plugin = "title" }
      plugin == "timeline" && /^[[:space:]]+reportReasoningEffort:[[:space:]]*($|[^[:space:]])/ { found = 1; exit 0 }
      plugin == "translator" && /^[[:space:]]+provider:[[:space:]]*["'\'']?(deepseek-account|deepseek-official)["'\'']?([[:space:]]*(#.*)?)?$/ { found = 1; exit 0 }
      plugin == "translator" && /^[[:space:]]+(deepseekTimeoutMs|deepseekMaxOutputTokens):[[:space:]]*($|[^[:space:]])/ { found = 1; exit 0 }
      plugin == "title" && /^[[:space:]]+(provider|model):[[:space:]]*($|[^[:space:]])/ { found = 1; exit 0 }
      END { exit(found ? 0 : 1) }
    ' "$f"; then
      aux_hits+=("$f")
    fi
  done

  if [ "${#storage_hits[@]}" -gt 0 ]; then
    echo
    echo "WARNING: dsh ${ver} upgrades workspace and schedule stores to version 3 on first launch"
    echo "         (and writes 'environment/change' session events). Earlier 0.3.x builds reject"
    echo "         v3 stores with 'version-mismatch' and cannot roll back without backups."
    echo "         Detected pre-v3 storage files (not modified automatically):"
    for f in "${storage_hits[@]}"; do
      echo "           - $f"
    done
    echo "         Tip: back up these files before starting dsh ${ver} if you may roll back to 0.3.x."
  fi

  if [ "${#aux_hits[@]}" -gt 0 ]; then
    echo
    echo "WARNING: dsh ${ver} replaced legacy auxiliary model config fields; leaving them in"
    echo "         place can prevent timeline, translation, or session-title plugins from starting."
    echo "         Detected legacy fields in (not modified automatically):"
    for f in "${aux_hits[@]}"; do
      echo "           - $f"
    done
    echo "         Fix: migrate to auxiliary-model-* rows (provider: llm, llmTimeoutMs,"
    echo "              llmMaxOutputTokens); see docs/upgrade-guide/v0.4.0-alpha.1/auxiliary-models."
  fi
  return 0
}

# --- Shell PATH helpers ------------------------------------------------------
# Shared by packaging/install.sh and scripts/wire-launcher.sh so both install
# paths emit the exact same runtime-conditional PATH guard (never an
# install-time PATH check that skips writing or an unconditional export that
# duplicates PATH entries on re-source).

# dsh_format_path_expr <bin_dir> -> portable path expression for RC snippets.
# Paths under $HOME render as $HOME/... so RC files stay clean and portable;
# external paths render literally.
dsh_format_path_expr() {
  local p="${1:-}" home="${HOME:-}"
  while [ "${#p}" -gt 1 ] && [[ "$p" == */ ]]; do
    p="${p%/}"
  done
  while [ "${#home}" -gt 1 ] && [[ "$home" == */ ]]; do
    home="${home%/}"
  done
  if [ -n "$home" ] && [ "$p" = "$home" ]; then
    # shellcheck disable=SC2016
    printf '%s' '$HOME'
  elif [ -n "$home" ] && [[ "$p" == "$home/"* ]]; then
    # shellcheck disable=SC2016
    printf '$HOME/%s' "${p#"$home/"}"
  else
    printf '%s' "$p"
  fi
}

# dsh_detect_shell_rc -> prints "<shell_kind>\t<rc_file>".
# Honors DSH_SHELL (for tests/overrides) before SHELL, defaulting to bash.
dsh_detect_shell_rc() {
  local raw_shell shell_name zdot xdg
  raw_shell="${DSH_SHELL:-${SHELL:-bash}}"
  shell_name="$(basename "$raw_shell")"
  zdot="${ZDOTDIR:-$HOME}"
  xdg="${XDG_CONFIG_HOME:-$HOME/.config}"

  case "$shell_name" in
    bash)
      printf 'posix\t%s\n' "$HOME/.bashrc"
      ;;
    zsh)
      printf 'posix\t%s\n' "$zdot/.zshrc"
      ;;
    fish)
      printf 'fish\t%s\n' "$xdg/fish/config.fish"
      ;;
    ash)
      if [ -f "$HOME/.ashrc" ]; then
        printf 'posix\t%s\n' "$HOME/.ashrc"
      else
        printf 'posix\t%s\n' "$HOME/.profile"
      fi
      ;;
    sh|dash)
      printf 'posix\t%s\n' "$HOME/.profile"
      ;;
    *)
      printf 'posix\t%s\n' "$HOME/.bashrc"
      ;;
  esac
}

# dsh_render_path_snippet <shell_kind> <bin_dir> [tag]
# Emits a tagged, runtime-conditional PATH guard (POSIX case or fish contains).
dsh_render_path_snippet() {
  local kind="$1" bin_dir="$2" tag="${3:-# dsh-termux}"
  local path_expr
  path_expr="$(dsh_format_path_expr "$bin_dir")"
  if [ "$kind" = "fish" ]; then
    # shellcheck disable=SC2016
    printf '%s\nif not contains -- "%s" $PATH\n  set -gx PATH "%s" $PATH\nend\n' \
      "$tag" "$path_expr" "$path_expr"
  else
    # shellcheck disable=SC2016
    printf '%s\ncase ":$PATH:" in\n  *":%s:"*) ;;\n  *) export PATH="%s:$PATH" ;;\nesac\n' \
      "$tag" "$path_expr" "$path_expr"
  fi
}

# dsh_rc_has_path_guard <bin_dir> <rc_file> <shell_kind>
# Returns 0 iff <rc_file> contains a standard "# dsh-termux" guard referencing
# the formatted <bin_dir> expression.
dsh_rc_has_path_guard() {
  local bin_dir="$1" rc_file="$2" shell_kind="$3"
  local tag="# dsh-termux" path_expr expected
  [ -f "$rc_file" ] || return 1
  path_expr="$(dsh_format_path_expr "$bin_dir")"
  if [ "$shell_kind" = "fish" ]; then
    expected="if not contains -- \"${path_expr}\" \$PATH"
  else
    expected="  *\":${path_expr}:\"*) ;;"
  fi
  awk -v tag="$tag" -v want="$expected" -v kind="$shell_kind" '
    $0 == tag { in_blk = 1; n = 0; next }
    in_blk {
      n++
      if (n == 1) {
        if (kind == "fish") {
          if ($0 == want) { found = 1; exit 0 }
          in_blk = 0
        } else if ($0 != "case \":$PATH:\" in") {
          in_blk = 0
        }
      } else if (n == 2 && kind != "fish") {
        if ($0 == want) { found = 1; exit 0 }
        in_blk = 0
      } else {
        in_blk = 0
      }
    }
    END { exit(found ? 0 : 1) }
  ' "$rc_file"
}

# _dsh_replace_path_guard <rc_file> <shell_kind> <bin_dir> <tag>
# Replaces a single standard "# dsh-termux" guard block in-place via sibling
# temp file + atomic mv. Returns 1 if no standard guard block is recognized.
_dsh_replace_path_guard() {
  local rc_file="$1" shell_kind="$2" bin_dir="$3" tag="$4"
  local rc_dir tmp_file replacement mode replaced_rc=0
  rc_dir="$(dirname "$rc_file")"
  tmp_file="$(mktemp "$rc_dir/.dsh-rc.XXXXXXXX")" || return 1
  replacement="$(dsh_render_path_snippet "$shell_kind" "$bin_dir" "$tag")"
  awk -v tag="$tag" -v repl="$replacement" '
    { lines[++count] = $0 }
    END {
      replaced = 0
      for (i = 1; i <= count; i++) {
        if (!replaced && lines[i] == tag) {
          if (i + 3 <= count &&
              lines[i+1] == "case \":$PATH:\" in" &&
              index(lines[i+2], "  *\":") == 1 &&
              lines[i+3] ~ /^[[:space:]]*\*\) export PATH="/ &&
              i + 4 <= count &&
              lines[i+4] == "esac") {
            print repl
            i += 4
            replaced = 1
            continue
          }
          if (i + 3 <= count &&
              index(lines[i+1], "if not contains -- \"") == 1 &&
              index(lines[i+2], "  set -gx PATH \"") == 1 &&
              lines[i+3] == "end") {
            print repl
            i += 3
            replaced = 1
            continue
          }
        }
        print lines[i]
      }
      exit(replaced ? 0 : 1)
    }
  ' "$rc_file" > "$tmp_file" || replaced_rc=$?
  if [ "$replaced_rc" -ne 0 ]; then
    rm -f "$tmp_file"
    return 1
  fi
  mode="$(stat -c '%a' "$rc_file" 2>/dev/null || stat -f '%Lp' "$rc_file" 2>/dev/null || true)"
  [ -n "$mode" ] && chmod "$mode" "$tmp_file" 2>/dev/null || true
  if ! mv -f "$tmp_file" "$rc_file"; then
    rm -f "$tmp_file"
    return 1
  fi
  return 0
}

# dsh_ensure_path_in_rc <bin_dir> [rc_file] [shell_kind]
# Appends or updates the tagged conditional PATH guard in the detected/given
# shell RC. Deliberately writes the guard regardless of whether <bin_dir> is
# currently on $PATH at install time. When an existing "# dsh-termux" block
# points at a different bin_dir, replaces it in-place (preserving surrounding
# lines) or reports "conflict" if the block was manually customized.
# Sets DSH_PATH_STATUS (added | updated | exists | conflict | unwritable),
# DSH_PATH_RC_FILE, and DSH_PATH_SHELL_KIND. Returns 0 on added/updated/exists,
# 1 on conflict/unwritable.
dsh_ensure_path_in_rc() {
  local bin_dir="$1" rc_file="${2:-}" shell_kind="${3:-}"
  local tag="# dsh-termux"
  if [ -z "$rc_file" ] || [ -z "$shell_kind" ]; then
    local det_kind det_rc
    IFS=$'\t' read -r det_kind det_rc < <(dsh_detect_shell_rc)
    [ -n "$shell_kind" ] || shell_kind="$det_kind"
    [ -n "$rc_file" ] || rc_file="$det_rc"
  fi
  # shellcheck disable=SC2034
  DSH_PATH_RC_FILE="$rc_file"
  # shellcheck disable=SC2034
  DSH_PATH_SHELL_KIND="$shell_kind"
  # shellcheck disable=SC2034
  DSH_PATH_STATUS=""

  if dsh_rc_has_path_guard "$bin_dir" "$rc_file" "$shell_kind"; then
    DSH_PATH_STATUS="exists"
    return 0
  fi

  local rc_dir
  rc_dir="$(dirname "$rc_file")"
  if ! mkdir -p "$rc_dir" 2>/dev/null; then
    DSH_PATH_STATUS="unwritable"
    return 1
  fi
  if [ ! -e "$rc_file" ]; then
    if ! : >> "$rc_file" 2>/dev/null; then
      DSH_PATH_STATUS="unwritable"
      return 1
    fi
  fi
  if [ ! -w "$rc_file" ]; then
    DSH_PATH_STATUS="unwritable"
    return 1
  fi

  if grep -qF "$tag" "$rc_file" 2>/dev/null; then
    if _dsh_replace_path_guard "$rc_file" "$shell_kind" "$bin_dir" "$tag"; then
      # shellcheck disable=SC2034
      DSH_PATH_STATUS="updated"
      return 0
    fi
    # shellcheck disable=SC2034
    DSH_PATH_STATUS="conflict"
    return 1
  fi

  if [ -s "$rc_file" ]; then
    printf '\n' >> "$rc_file"
  fi
  dsh_render_path_snippet "$shell_kind" "$bin_dir" "$tag" >> "$rc_file"
  # shellcheck disable=SC2034
  DSH_PATH_STATUS="added"
  return 0
}

# --- Atomic machinery installation -----------------------------------------

# dsh_atomic_install_file <src> <dst>
# Stages a fresh copy of <src> inside a sibling temp directory and atomically
# replaces <dst> via rename(2). Because <dst> gets a brand-new inode (and the
# copy lands on a non-existent path so POSIX cp preserves +x masked by umask),
# any running bash process reading the previous script stays bound to the old
# unlinked inode and hits clean EOF.
dsh_atomic_install_file() {
  local src="$1" dst="$2" dst_dir base tmp_dir
  if [ ! -f "$src" ]; then
    echo "!! dsh_atomic_install_file: source file not found: $src" >&2
    return 1
  fi
  dst_dir="$(dirname "$dst")"
  base="$(basename "$dst")"
  mkdir -p "$dst_dir"
  tmp_dir="$(mktemp -d "$dst_dir/.dsh-install.XXXXXXXX")" || return 1
  if ! cp "$src" "$tmp_dir/$base"; then
    rm -rf "$tmp_dir"
    return 1
  fi
  if ! mv -f "$tmp_dir/$base" "$dst"; then
    rm -rf "$tmp_dir"
    return 1
  fi
  rmdir "$tmp_dir" 2>/dev/null || rm -rf "$tmp_dir"
}

# dsh_atomic_install_dir <src_dir> <dst_dir>
# Stages a fresh copy of <src_dir> beside <dst_dir> and swaps it into place,
# rolling back to the previous <dst_dir> if the replacement move fails.
dsh_atomic_install_dir() {
  local src="$1" dst="$2" parent base staged_wrap
  if [ ! -d "$src" ]; then
    echo "!! dsh_atomic_install_dir: source directory not found: $src" >&2
    return 1
  fi
  [ "$src" = "/" ] || src="${src%/}"
  parent="$(dirname "$dst")"
  base="$(basename "$dst")"
  mkdir -p "$parent"
  staged_wrap="$(mktemp -d "$parent/.${base}.stage.XXXXXXXX")" || return 1
  if ! cp -R "$src" "$staged_wrap/new"; then
    rm -rf "$staged_wrap"
    return 1
  fi
  if [ -e "$dst" ] || [ -L "$dst" ]; then
    if ! mv "$dst" "$staged_wrap/old"; then
      rm -rf "$staged_wrap"
      return 1
    fi
  fi
  if ! mv "$staged_wrap/new" "$dst"; then
    if [ -e "$staged_wrap/old" ] || [ -L "$staged_wrap/old" ]; then
      mv "$staged_wrap/old" "$dst" 2>/dev/null || true
    fi
    rm -rf "$staged_wrap"
    return 1
  fi
  rm -rf "$staged_wrap"
}

# dsh_install_machinery <stage_dir> <target_dir>
# Atomically installs the runtime machinery (lib/, scripts/update.sh, patches/,
# VERSION, optional NODE_VERSION) from <stage_dir> into <target_dir>.
dsh_install_machinery() {
  local stage="$1" target="$2"
  mkdir -p "$target/lib" "$target/scripts" || return 1
  dsh_atomic_install_file "$stage/lib/common.sh" "$target/lib/common.sh" || return 1
  dsh_atomic_install_file "$stage/lib/patches.sh" "$target/lib/patches.sh" || return 1
  dsh_atomic_install_file "$stage/scripts/update.sh" "$target/scripts/update.sh" || return 1
  dsh_atomic_install_dir "$stage/patches" "$target/patches" || return 1
  dsh_atomic_install_file "$stage/VERSION" "$target/VERSION" || return 1
  if [ -f "$stage/NODE_VERSION" ]; then
    dsh_atomic_install_file "$stage/NODE_VERSION" "$target/NODE_VERSION" || return 1
  fi
}
