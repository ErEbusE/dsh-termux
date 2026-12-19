#!/data/data/com.termux/files/usr/bin/bash
# build-patchset.sh — pack the self-update patch set exactly as the release
# asset dsh-termux-patches.tar.gz is laid out.
#
# The asset is what `dsh update patches` downloads and what `dsh update patches --from`
# consumes: lib/{common,patches}.sh + scripts/update.sh + patches/ + VERSION + NODE_VERSION.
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
#   scripts/update.sh
#   patches/*.patch
#   VERSION
#   NODE_VERSION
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
for f in lib/common.sh lib/patches.sh scripts/update.sh VERSION NODE_VERSION; do
  [ -f "$ROOT/$f" ] || fail "missing $f under $ROOT"
done
compgen -G "$ROOT/patches/*.patch" >/dev/null || fail "no patches/*.patch under $ROOT"

# Registry consistency — the same authority the apply step loads.
entries="$(bash -c 'source "$1"; printf "%s\n" "${DSH_PATCH_SET[@]}"' _ "$ROOT/lib/patches.sh")" \
  || fail "cannot source $ROOT/lib/patches.sh"
[ -n "$entries" ] || fail "lib/patches.sh declares no DSH_PATCH_SET entries"
while IFS= read -r entry; do
  [ -n "$entry" ] || continue
  patch="${entry%%:*}"
  [ -f "$ROOT/patches/$patch" ] || fail "registry names a missing patch file: $patch"
done <<< "$entries"
for p in "$ROOT"/patches/*.patch; do
  base="$(basename "$p")"; hit=0
  while IFS= read -r e; do
    [ "${e%%:*}" = "$base" ] && { hit=1; break; }
  done <<< "$entries"
  [ "$hit" = 1 ] || echo "    note: patch file not in DSH_PATCH_SET (still packed): $base"
done

if [ "$LIST_ONLY" = 1 ]; then
  printf '%s\n' lib/common.sh lib/patches.sh scripts/update.sh
  for p in "$ROOT"/patches/*.patch; do printf 'patches/%s\n' "$(basename "$p")"; done
  printf '%s\n' VERSION NODE_VERSION
  exit 0
fi

# Stage the exact layout, then tar it — a repo checkout's scripts/ holds the
# whole setup pipeline, and only scripts/update.sh + lib/ belong in the asset.
tmp_root="${TMPDIR:-$HOME/.cache}/dsh-termux-patchset"
mkdir -p "$tmp_root"
stage="$(mktemp -d "$tmp_root/XXXXXXXX")" || fail "mktemp failed"
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/lib" "$stage/scripts"
cp "$ROOT/lib/common.sh" "$ROOT/lib/patches.sh" "$stage/lib/"
cp "$ROOT/scripts/update.sh" "$stage/scripts/"
cp -R "$ROOT/patches" "$stage/patches"
cp "$ROOT/VERSION" "$stage/VERSION"
cp "$ROOT/NODE_VERSION" "$stage/NODE_VERSION"
tar -czf "$OUT" -C "$stage" lib scripts patches VERSION NODE_VERSION

echo "==> packed $OUT ($(tar -tzf "$OUT" | grep -c '') members)"
tar -tzf "$OUT" | sed 's/^/    /'
ls -lh "$OUT" | awk '{print "    size: " $5}'
