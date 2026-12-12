#!/usr/bin/env bash
# tests/run.sh — lightweight, single-entry test runner for dsh-termux.
#
# Usage:
#   bash tests/run.sh [all] [--require-shellcheck]
#   bash tests/run.sh static [--require-shellcheck]
#   bash tests/run.sh unit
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
  unit                            Unit tests (wrapper, opener, semver, floor, patch-lib)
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
  echo "=== [tests] unit ==="
  bash "$REPO/tests/unit.sh" "$@"
}

run_matrix() {
  echo "=== [tests] matrix ==="
  bash "$REPO/tests/patch-matrix.sh" "$@"
}

run_docs() {
  echo "=== [tests] docs ==="
  python3 "$REPO/tests/check-doc-links.py" "$@"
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
