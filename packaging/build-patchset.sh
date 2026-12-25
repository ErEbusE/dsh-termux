#!/data/data/com.termux/files/usr/bin/bash
# build-patchset.sh — pack the self-update patch set exactly as the release
# asset dsh-termux-patches.tar.gz is laid out.
#
# The asset is what `dsh update patches` downloads and what `dsh update patches --from`
# consumes: lib/{common,patches}.sh + lib/changelog.mjs + scripts/update.sh + patches/
# + VERSION + NODE_VERSION + CHANGELOG.md + CHANGELOG.en.md.
# Keeping the member list in ONE place means the release and a locally built
# test package can never drift apart.
#
# help-begin
#
# Usage:
#   bash packaging/build-patchset.sh                       # repo root -> ./dsh-termux-patches.tar.gz
#   bash packaging/build-patchset.sh -r <dir> -o <out>     # explicit source / output
#   bash packaging/build-patchset.sh --list                # print members, write nothing
#
# Flags:
#   -r, --root DIR   source root (default: the repo root; a runtime dir works too)
#   -o, --out FILE   output tarball (default: ./dsh-termux-patches.tar.gz)
#   --list           print the members that would be packed, write nothing
#   -h, --help       show this help
#
# Members (fixed — the updater, release.yml and tests all depend on them):
#   lib/common.sh
#   lib/patches.sh
#   lib/changelog.mjs
#   scripts/update.sh
#   patches/apply.mjs
#   patches/rules.mjs
#   patches/compat-v2.patch
#   VERSION
#   NODE_VERSION
#   CHANGELOG.md
#   CHANGELOG.en.md
# help-end
set -euo pipefail

# Resolve this script's real location so symlinked invocations default to the
# same repo root as a direct invocation.
self_path="${BASH_SOURCE[0]}"
while [ -L "$self_path" ]; do
  link="$(readlink "$self_path")"
  case "$link" in
    /*) self_path="$link" ;;
    *) self_path="$(dirname "$self_path")/$link" ;;
  esac
done
BASE_DIR="$(cd "$(dirname "$self_path")/.." && pwd)"
ROOT="$BASE_DIR"
OUT="dsh-termux-patches.tar.gz"
LIST_ONLY=0

usage() { sed -n '/^# help-begin/,/^# help-end/{//!p;}' "$0" >&2; exit 0; }
fail() { echo "!! build-patchset: $*" >&2; exit 1; }

while [ $# -gt 0 ]; do
  case "$1" in
    -r|--root) [ $# -ge 2 ] || fail "--root needs a directory"; ROOT="$2"; shift ;;
    -o|--out)  [ $# -ge 2 ] || fail "--out needs a path";      OUT="$2";  shift ;;
    --list)    LIST_ONLY=1 ;;
    -h|--help) usage ;;
    *) fail "unknown option: $1 (try --help)" ;;
  esac
  shift
done

ROOT="$(cd "$ROOT" && pwd)" || fail "source root not found"
for f in lib/common.sh lib/patches.sh lib/changelog.mjs scripts/update.sh patches/apply.mjs patches/rules.mjs patches/compat-v2.patch VERSION NODE_VERSION CHANGELOG.md CHANGELOG.en.md; do
  [ -f "$ROOT/$f" ] || fail "missing $f under $ROOT"
done

# Registry consistency — validate v2.2.1 compat stub AND Node.js patch rules.
entries="$(bash -c 'source "$1"; printf "%s\n" "${DSH_PATCH_SET[@]}"' _ "$ROOT/lib/patches.sh")" \
  || fail "cannot source $ROOT/lib/patches.sh"
[ -n "$entries" ] || fail "lib/patches.sh declares no DSH_PATCH_SET compat entry"
while IFS= read -r entry; do
  [ -n "$entry" ] || continue
  patch="${entry%%:*}"
  [ -f "$ROOT/patches/$patch" ] || fail "compat registry names a missing patch file: $patch"
done <<< "$entries"
if command -v node >/dev/null 2>&1; then
  node --check "$ROOT/lib/changelog.mjs" || fail "syntax error in lib/changelog.mjs"
  node --check "$ROOT/patches/apply.mjs" || fail "syntax error in patches/apply.mjs"
  node --check "$ROOT/patches/rules.mjs" || fail "syntax error in patches/rules.mjs"
  node "$ROOT/patches/apply.mjs" check-rules >/dev/null || fail "patches/rules.mjs failed check-rules"
fi

if [ "$LIST_ONLY" = 1 ]; then
  printf '%s\n' lib/common.sh lib/patches.sh lib/changelog.mjs scripts/update.sh \
    patches/apply.mjs patches/rules.mjs patches/compat-v2.patch \
    VERSION NODE_VERSION CHANGELOG.md CHANGELOG.en.md
  exit 0
fi

# Stage the exact layout, then tar it — a repo checkout's scripts/ holds the
# whole setup pipeline, and only scripts/update.sh + lib/ belong in the asset.
tmp_root="${TMPDIR:-$HOME/.cache}/dsh-termux-patchset"
mkdir -p "$tmp_root"
stage="$(mktemp -d "$tmp_root/XXXXXXXX")" || fail "mktemp failed"
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/lib" "$stage/scripts" "$stage/patches"
cp "$ROOT/lib/common.sh" "$ROOT/lib/patches.sh" "$ROOT/lib/changelog.mjs" "$stage/lib/"
cp "$ROOT/scripts/update.sh" "$stage/scripts/"
cp "$ROOT/patches/apply.mjs" "$ROOT/patches/rules.mjs" "$ROOT/patches/compat-v2.patch" "$stage/patches/"
cp "$ROOT/VERSION" "$ROOT/NODE_VERSION" "$ROOT/CHANGELOG.md" "$ROOT/CHANGELOG.en.md" "$stage/"
tar -czf "$OUT" -C "$stage" lib scripts patches VERSION NODE_VERSION CHANGELOG.md CHANGELOG.en.md

echo "==> packed $OUT ($(tar -tzf "$OUT" | grep -c '') members)"
tar -tzf "$OUT" | sed 's/^/    /'
ls -lh "$OUT" | awk '{print "    size: " $5}'
