#!/usr/bin/env bash
# Shared setup and mock fixtures for tests/unit/*.sh modules.
# Each module runs in its own isolated temp directory under the repo root
# (never /tmp and never the user's live runtime) so modules can run in parallel.

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$REPO" || exit 1

# shellcheck source=../../lib/common.sh
source "$REPO/lib/common.sh"
# shellcheck source=../../lib/patches.sh
source "$REPO/lib/patches.sh"

TMP="$(mktemp -d "$REPO/.test-unit.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT INT TERM

fail() { echo "FAIL [unit/${UNIT_NAME:-test}]: $*" >&2; exit 1; }

# Create an isolated mock glibc loader and tool shims (grun, patchelf, uname).
# Exports M_GLIBC, M_TOOLS, and MOCK_LOADER for the sourcing test module.
unit_make_mock_env() {
  local base="$1"
  # shellcheck disable=SC2034
  M_GLIBC="$base/glibc"
  # shellcheck disable=SC2034
  M_TOOLS="$base/tools"
  # shellcheck disable=SC2034
  MOCK_LOADER="$M_GLIBC/lib/ld-linux-aarch64.so.1"
  mkdir -p "$M_GLIBC/lib" "$M_TOOLS"
  : > "$MOCK_LOADER"
  printf '#!/bin/sh\nexit 0\n' > "$M_TOOLS/grun"
  cat > "$M_TOOLS/patchelf" <<MOCKPE
#!/bin/sh
if [ "\${1:-}" = "--print-interpreter" ]; then
  printf '%s\n' "$MOCK_LOADER"
fi
exit 0
MOCKPE
  cat > "$M_TOOLS/uname" <<'MOCKUNAME'
#!/bin/sh
if [ "${1:-}" = "-m" ]; then
  echo "aarch64"
else
  echo "Linux"
fi
MOCKUNAME
  chmod +x "$M_TOOLS/grun" "$M_TOOLS/patchelf" "$M_TOOLS/uname"
}

# Build a minimal mock runtime staging directory and tarball.
unit_make_mock_runtime_tar() {
  local stage="$1" out_tar="$2"
  mkdir -p \
    "$stage/lib" "$stage/node/bin" "$stage/scripts" \
    "$stage/app/node_modules/@deepseek-ai/dsh/lib"
  cp "$REPO/lib/common.sh" "$stage/lib/common.sh"
  printf '9.9.9-test\n' > "$stage/VERSION"
  printf '#!/bin/sh\nexit 0\n' > "$stage/scripts/update.sh"
  printf '{"version":"0.3.0-test"}\n' > "$stage/app/node_modules/@deepseek-ai/dsh/package.json"
  printf '// mock dsh entry\n' > "$stage/app/node_modules/@deepseek-ai/dsh/lib/bin.js"
  cat > "$stage/node/bin/node" <<'MOCKNODE'
#!/bin/sh
if [ "${1:-}" = "--version" ]; then
  echo "v24.99.0"
else
  echo "0.3.0-test"
fi
MOCKNODE
  chmod +x "$stage/node/bin/node"
  tar -czf "$out_tar" -C "$stage" lib node app scripts VERSION
}
