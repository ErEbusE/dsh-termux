#!/usr/bin/env bash
# tests/run.sh — lightweight, single-entry test runner for dsh-termux.
#
# Usage:
#   bash tests/run.sh [all] [--require-shellcheck]
#   bash tests/run.sh static [--require-shellcheck]
#   bash tests/run.sh unit [module...]
#   bash tests/run.sh matrix
#   bash tests/run.sh docs
#   bash tests/run.sh probe <work_dir> [node_bin]
#
# Environment:
#   PATCH_MATRIX_VERSIONS   space-separated dsh versions for `matrix`
#                           (default: npm latest + next + alpha dist-tags)
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO"

cmd="${1:-all}"
if [ $# -gt 0 ]; then shift; fi

usage() {
  cat >&2 <<'EOF'
Usage: bash tests/run.sh <command> [args...]

Commands:
  all [--require-shellcheck]      Run static + unit + matrix + docs (default)
  static [--require-shellcheck]   Syntax, ShellCheck, patch registry, contracts
  unit [module...]                Unit test modules (default: all in parallel)
  matrix                          Apply/re-apply/reverse patch set against npm tarballs
  docs                            Verify relative markdown links & heading anchors
  probe <work_dir> [node_bin]     Run isolated behavior probes against a patched dsh tree
  help                            Show this message
EOF
}

run_static() {
  echo "=== [tests] static ==="
  bash "$REPO/tests/static.sh" "$@"
}

run_unit() {
  local -a default_mods=(common patches install updater)
  local -a mods=()
  local m
  if [ "$#" -gt 0 ]; then
    mods=("$@")
  else
    mods=("${default_mods[@]}")
  fi
  for m in "${mods[@]}"; do
    if [ ! -f "$REPO/tests/unit/${m}.sh" ]; then
      echo "tests/run.sh: unknown unit module: $m (valid: ${default_mods[*]})" >&2
      exit 2
    fi
  done

  echo "=== [tests] unit (${mods[*]}) ==="
  if [ "${#mods[@]}" -eq 1 ]; then
    bash "$REPO/tests/unit/${mods[0]}.sh"
    return
  fi

  local out_root out_dir max_jobs
  out_root="${TMPDIR:-$REPO}"
  mkdir -p "$out_root"
  out_dir="$(mktemp -d "$out_root/dsh-unit-run.XXXXXX")"
  trap 'rm -rf "$out_dir"' RETURN

  # Cap concurrent modules on Termux to stay well below Android's phantom
  # process killer / LMK thresholds; override via DSH_UNIT_JOBS.
  if [ -n "${DSH_UNIT_JOBS:-}" ]; then
    max_jobs="$DSH_UNIT_JOBS"
  elif [ -n "${TERMUX_VERSION:-}" ]; then
    max_jobs=2
  else
    max_jobs=4
  fi
  if ! [[ "$max_jobs" =~ ^[1-9][0-9]*$ ]]; then
    max_jobs=2
  fi

  local -a pids=()
  local -a names=()
  local pid rc=0 running=0
  for m in "${mods[@]}"; do
    names+=("$m")
    bash "$REPO/tests/unit/${m}.sh" >"$out_dir/${m}.log" 2>&1 &
    pids+=("$!")
    running=$((running + 1))
    if [ "$running" -ge "$max_jobs" ]; then
      for pid in "${pids[@]}"; do
        if ! wait "$pid"; then
          rc=1
        fi
      done
      pids=()
      running=0
    fi
  done
  for pid in "${pids[@]}"; do
    if ! wait "$pid"; then
      rc=1
    fi
  done
  for m in "${names[@]}"; do
    echo "--- [unit/$m] ---"
    cat "$out_dir/${m}.log"
  done
  return "$rc"
}

run_matrix() {
  echo "=== [tests] matrix ==="
  bash "$REPO/tests/patch-matrix.sh" "$@"
}

run_docs() {
  echo "=== [tests] docs ==="
  python3 "$REPO/tests/check-doc-links.py" "$@"
  if [ "$#" -eq 0 ]; then
    node "$REPO/tests/doc-sync.mjs"
  fi
}

run_probe() {
  echo "=== [tests] probe ==="
  bash "$REPO/tests/probes.sh" "$@"
}

case "$cmd" in
  all)
    run_static "$@"
    run_unit
    run_matrix
    run_docs
    echo "=== [tests] ALL PASSED ==="
    ;;
  static) run_static "$@" ;;
  unit)   run_unit "$@" ;;
  matrix) run_matrix "$@" ;;
  docs)   run_docs "$@" ;;
  probe)  run_probe "$@" ;;
  -h|--help|help) usage ;;
  *)
    echo "tests/run.sh: unknown command: $cmd" >&2
    usage
    exit 2
    ;;
esac
