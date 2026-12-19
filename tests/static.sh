#!/usr/bin/env bash
# tests/static.sh — fast static checks (no network, no npm install).
# Consumed both locally (via tests/run.sh) and by CI (.github/workflows/verify.yml).
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO"

REQUIRE_SHELLCHECK=0
for arg in "$@"; do
  case "$arg" in
    --require-shellcheck) REQUIRE_SHELLCHECK=1 ;;
    *) echo "static.sh: unknown option: $arg" >&2; exit 2 ;;
  esac
done

# 1. Shell syntax (bash -n) over every tracked .sh file
rc=0
count=0
while IFS= read -r f; do
  [ -n "$f" ] || continue
  count=$((count + 1))
  bash -n "$f" || { echo "FAIL: bash -n failed on $f" >&2; rc=1; }
done < <(git ls-files '*.sh')
[ "$rc" = 0 ] || exit 1
echo "OK: bash -n clean ($count scripts)"

# 2. ShellCheck (severity=warning, following sourced helpers relative to SCRIPTDIR)
if command -v shellcheck >/dev/null 2>&1; then
  shellcheck --version | sed -n '/^version:/p'
  mapfile -t files < <(git ls-files '*.sh')
  shellcheck -s bash -x -P SCRIPTDIR -S warning "${files[@]}"
  echo "OK: shellcheck clean at severity=warning (${#files[@]} scripts)"
elif [ "$REQUIRE_SHELLCHECK" = 1 ]; then
  echo "FAIL: shellcheck is required but not found in PATH" >&2
  exit 1
else
  echo "SKIP: shellcheck not installed (pass --require-shellcheck to enforce)"
fi

# 3. Patch-set static integrity (DSH_PATCH_SET <-> patches/*.patch)
# shellcheck source=../lib/patches.sh
source "$REPO/lib/patches.sh"
rc=0
declare -A seen=()
for entry in "${DSH_PATCH_SET[@]}"; do
  IFS=: read -r file rel marker precondition extra <<<"$entry"
  if [ -z "$file" ] || [ -z "$rel" ] || [ -z "$marker" ] || [ -n "$extra" ]; then
    echo "FAIL: malformed DSH_PATCH_SET entry (want <patch>:<rel>:<marker>[:<precondition>]): $entry" >&2
    rc=1; continue
  fi
  seen["$file"]=1
  p="patches/$file"
  if [ ! -f "$p" ]; then
    echo "FAIL: $file is registered but missing from patches/" >&2
    rc=1; continue
  fi
  if ! grep -qxF "+++ b/$rel" "$p"; then
    echo "FAIL: $file does not patch '+++ b/$rel'" >&2
    rc=1
  fi
  added="$(grep -E '^\+' "$p" || true)"
  case "$added" in
    *"$marker"*) ;;
    *) echo "FAIL: $file never adds its registry marker '$marker'" >&2; rc=1 ;;
  esac
  if [ -n "$precondition" ]; then
    removed="$(grep -E '^-' "$p" || true)"
    case "$removed" in
      *"$precondition"*)
        echo "FAIL: $file removes its own precondition '$precondition' (applicability would flip)" >&2
        rc=1 ;;
    esac
  fi
  echo "  OK $file -> $rel (marker: $marker${precondition:+, when '$precondition'})"
done
for p in patches/*.patch; do
  [ -e "$p" ] || continue
  f="${p#patches/}"
  [ -n "${seen[$f]:-}" ] || { echo "FAIL: $p is not registered in DSH_PATCH_SET" >&2; rc=1; }
done
[ "$rc" = 0 ] || exit 1
echo "OK: DSH_PATCH_SET and patches/ agree (${#DSH_PATCH_SET[@]} patches)"

# 4. packaging/install.sh delegates to lib/common.sh (no duplicated helpers; --set-rpath trap guarded)
grep -qF 'source "$PREFIX/lib/common.sh"' packaging/install.sh \
  || { echo "FAIL: packaging/install.sh does not source lib/common.sh" >&2; exit 1; }
grep -qF 'configure_glibc_node "$NODE_BIN"' packaging/install.sh \
  || { echo "FAIL: packaging/install.sh does not call configure_glibc_node" >&2; exit 1; }
grep -qF 'write_dsh_wrapper "$WRAPPER" "$NODE_BIN" "$DSH_BIN"' packaging/install.sh \
  || { echo "FAIL: packaging/install.sh does not call write_dsh_wrapper" >&2; exit 1; }
grep -qF 'dsh_ensure_path_in_rc' packaging/install.sh \
  || { echo "FAIL: packaging/install.sh does not call dsh_ensure_path_in_rc" >&2; exit 1; }
grep -qF 'dsh_ensure_path_in_rc' scripts/wire-launcher.sh \
  || { echo "FAIL: scripts/wire-launcher.sh does not call dsh_ensure_path_in_rc" >&2; exit 1; }
for sig in 'configure_glibc_node()' 'write_dsh_wrapper()' 'write_dsh_opener()' \
           'DSH_OPENER' 'DSH_WRAPPER_HEAD' 'ask_yes_no()' '--set-interpreter'; do
  if grep -qF -- "$sig" packaging/install.sh; then
    echo "FAIL: packaging/install.sh contains duplicated '$sig' (should live only in lib/common.sh)" >&2
    exit 1
  fi
done
grep -qF -- '--set-interpreter' lib/common.sh \
  || { echo "FAIL: lib/common.sh does not set the ELF interpreter" >&2; exit 1; }
non_comment_common="$(grep -v '^[[:space:]]*#' lib/common.sh || true)"
if grep -qF -- '--set-rpath' <<< "$non_comment_common"; then
  echo "FAIL: lib/common.sh uses --set-rpath (segfaults Node with --set-interpreter)" >&2
  exit 1
fi
echo "OK: packaging/install.sh delegates to lib/common.sh; --set-rpath trap guarded"

# 4b. Shared CLI UI single-source contract
# The UI core block in lib/common.sh is embedded verbatim in packaging/install.sh
# (which must run standalone before any tarball exists). Fail on any drift.
for f in lib/common.sh packaging/install.sh; do
  n="$(grep -c '^# dsh-ui-embed-begin$' "$f" || true)"
  [ "$n" = 1 ] || { echo "FAIL: expected exactly one dsh-ui-embed-begin marker in $f, found $n" >&2; exit 1; }
  n="$(grep -c '^# dsh-ui-embed-end$' "$f" || true)"
  [ "$n" = 1 ] || { echo "FAIL: expected exactly one dsh-ui-embed-end marker in $f, found $n" >&2; exit 1; }
done
ui_common="$(sed -n '/^# dsh-ui-embed-begin$/,/^# dsh-ui-embed-end$/{//!p;}' lib/common.sh)"
ui_install="$(sed -n '/^# dsh-ui-embed-begin$/,/^# dsh-ui-embed-end$/{//!p;}' packaging/install.sh)"
[ -n "$ui_common" ] || { echo "FAIL: empty dsh-ui-embed block in lib/common.sh" >&2; exit 1; }
if [ "$ui_common" != "$ui_install" ]; then
  echo "FAIL: embedded UI block in packaging/install.sh drifted from lib/common.sh" >&2
  diff <(printf '%s\n' "$ui_common") <(printf '%s\n' "$ui_install") >&2 || true
  exit 1
fi
for fn in ui_rule ui_header ui_step ui_ok ui_info ui_warn ui_err ui_hint ui_rail dsh_display_path dump_log_on_error ui_brand_banner; do
  [ "$(grep -c "^${fn}() {" lib/common.sh)" = 1 ] \
    || { echo "FAIL: $fn must be defined exactly once in lib/common.sh" >&2; exit 1; }
done
# install.sh keeps the synced embed block; anything outside it is a violation.
install_outside_embed="$(sed '/^# dsh-ui-embed-begin$/,/^# dsh-ui-embed-end$/d' packaging/install.sh)"
if grep -q "DS_BLUE_500=\$'" <<< "$install_outside_embed"; then
  echo "FAIL: packaging/install.sh re-declares the shared UI palette outside the synced embed block" >&2
  exit 1
fi
if grep -Eq '^(ui_(rule|header|step|ok|info|warn|err|hint|rail|brand_banner)|dsh_display_path|dump_log_on_error)\(\)' <<< "$install_outside_embed"; then
  echo "FAIL: packaging/install.sh re-defines shared ui_* helpers outside the synced embed block" >&2
  exit 1
fi
for f in scripts/*.sh; do
  if grep -q "DS_BLUE_500=\$'" "$f"; then
    echo "FAIL: $f re-declares the shared UI palette (should live only in lib/common.sh)" >&2
    exit 1
  fi
  if grep -Eq '^(ui_(rule|header|step|ok|info|warn|err|hint|rail|brand_banner)|dsh_display_path|dump_log_on_error)\(\)' "$f"; then
    echo "FAIL: $f re-defines shared ui_* helpers (should live only in lib/common.sh)" >&2
    exit 1
  fi
done
for f in scripts/setup.sh scripts/install-node.sh scripts/install-dsh.sh scripts/apply-patches.sh scripts/wire-launcher.sh scripts/staging.sh; do
  if grep -Eq 'echo[[:space:]]+"(==>|!!)' "$f"; then
    echo "FAIL: $f still emits legacy ==> / !! output (use the shared ui_* helpers)" >&2
    exit 1
  fi
done
echo "OK: shared CLI UI single source (install.sh embed block in sync; dev scripts on ui_*)"

# 5. Updater help-sentinel contract
f="scripts/update.sh"
for marker in '# help-begin' '# help-end'; do
  n="$(grep -c "^${marker}$" "$f" || true)"
  [ "$n" = 1 ] || { echo "FAIL: expected exactly one '${marker}' in $f, found $n" >&2; exit 1; }
done
win="$(sed -n '/^# help-begin/,/^# help-end/{//!p;}' "$f")"
[ -n "$win" ] || { echo "FAIL: empty help-begin/help-end block in $f" >&2; exit 1; }
if grep -qv '^#' <<< "$win"; then
  echo "FAIL: non-comment lines inside help-begin/help-end in $f" >&2
  exit 1
fi
for flag in node patches check -t --tag -v --version -y --yes --from --force -h --help; do
  grep -qF -- "$flag" <<< "$win" \
    || { echo "FAIL: help block in $f does not document $flag" >&2; exit 1; }
done
rc=0; out="$(bash "$f" -h 2>&1)" || rc=$?
[ "$rc" = 0 ] || { echo "FAIL: update.sh -h exited $rc" >&2; exit 1; }
diff <(printf '%s\n' "$out") <(printf '%s\n' "$win") \
  || { echo "FAIL: update.sh -h output drifted from help sentinels" >&2; exit 1; }
echo "OK: updater help sentinels & flags"

# 6. Patch-set packer members (packaging/build-patchset.sh --list)
list_out="$(bash packaging/build-patchset.sh --list)"
for m in lib/common.sh lib/patches.sh scripts/update.sh VERSION NODE_VERSION; do
  grep -qx "$m" <<< "$list_out" || { echo "FAIL: $m missing from build-patchset.sh --list" >&2; exit 1; }
done
grep -q '^patches/.*\.patch$' <<< "$list_out" \
  || { echo "FAIL: build-patchset.sh --list names no patches" >&2; exit 1; }
echo "OK: packaging/build-patchset.sh --list members"
