#!/usr/bin/env bash
# patches.sh — thin shell shim invoking the zero-dependency Node.js patch engine
# (patches/apply.mjs + patches/rules.mjs). Sourced by scripts/apply-patches.sh,
# scripts/update.sh, packaging/build-runtime.sh, and tests.
#
# Zero git dependency on Termux, no worktree-prefix bugs, pristine SHA-256
# backup/manifest for deterministic re-apply & reverse, and built-in node --check.

# Compatibility stub required by v2.2.1's validate_patch_set() during single-hop
# self-upgrade (ignored by patches/apply.mjs).
# shellcheck disable=SC2034
DSH_PATCH_SET=(
  "compat-v2.patch:compat:dsh-termux-engine-v3"
)

# Resolve a real Node.js binary for executing patches/apply.mjs.
# Order: DSH_PATCH_NODE -> NODE_BIN (if real Node) -> <work_dir>/../node/bin/node -> PATH node.
_dsh_is_real_node() {
  local cand="$1"
  [ -x "$cand" ] || return 1
  if declare -F run_glibc_node >/dev/null 2>&1; then
    run_glibc_node "$cand" -e 'process.exit(typeof process.versions?.node === "string" ? 0 : 1)' >/dev/null 2>&1
  else
    env -u LD_PRELOAD "$cand" -e 'process.exit(typeof process.versions?.node === "string" ? 0 : 1)' >/dev/null 2>&1
  fi
}

_dsh_patch_node() {
  local work_dir="${1:-}" cand
  if [ -n "${DSH_PATCH_NODE:-}" ] && _dsh_is_real_node "$DSH_PATCH_NODE"; then
    printf '%s' "$DSH_PATCH_NODE"
    return 0
  fi
  if [ -n "${NODE_BIN:-}" ] && _dsh_is_real_node "$NODE_BIN"; then
    printf '%s' "$NODE_BIN"
    return 0
  fi
  if [ -n "$work_dir" ] && [ -x "$work_dir/../node/bin/node" ] && _dsh_is_real_node "$work_dir/../node/bin/node"; then
    printf '%s' "$work_dir/../node/bin/node"
    return 0
  fi
  cand="$(command -v node 2>/dev/null || true)"
  if [ -n "$cand" ] && _dsh_is_real_node "$cand"; then
    printf '%s' "$cand"
    return 0
  fi
  echo "!! no working Node.js binary found to run patches/apply.mjs" >&2
  return 1
}

_dsh_run_patch_engine() {
  local work_dir="$1" patches_dir="$2" cmd="$3" node_exec engine
  engine="$patches_dir/apply.mjs"
  if [ ! -f "$engine" ]; then
    echo "!! patch engine not found: $engine" >&2
    return 1
  fi
  node_exec="$(_dsh_patch_node "$work_dir")" || return 1
  if declare -F run_glibc_node >/dev/null 2>&1; then
    run_glibc_node "$node_exec" "$engine" "$cmd" "$work_dir"
  else
    env -u LD_PRELOAD "$node_exec" "$engine" "$cmd" "$work_dir"
  fi
}

# dsh_apply_patch_set <work_dir> <patches_dir>
dsh_apply_patch_set() {
  _dsh_run_patch_engine "$1" "$2" apply
}

# dsh_reverse_patch_set <work_dir> <patches_dir>
dsh_reverse_patch_set() {
  _dsh_run_patch_engine "$1" "$2" reverse
}

# dsh_verify_patch_set <work_dir> <patches_dir>
dsh_verify_patch_set() {
  _dsh_run_patch_engine "$1" "$2" verify
}

# dsh_list_unmanifested_packages <work_dir> <patches_dir>
dsh_list_unmanifested_packages() {
  _dsh_run_patch_engine "$1" "$2" unmanifested
}

# dsh_summarize_patch_log <logfile>
# Preserves the exact log tokens scanned by v2.2.1's parent shell during upgrade.
dsh_summarize_patch_log() {
  local logfile="$1" applied skipped markers
  applied="$(grep -cF 'OK (patch matches the installed version)' "$logfile" 2>/dev/null || true)"
  skipped="$(grep -cF -- '-- skipped:' "$logfile" 2>/dev/null || true)"
  markers="$(grep -cF 'OK marker present:' "$logfile" 2>/dev/null || true)"
  printf 'applied %d, skipped %d (%d markers verified)' \
    "${applied:-0}" "${skipped:-0}" "${markers:-0}"
}
