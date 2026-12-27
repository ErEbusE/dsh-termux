#!/usr/bin/env bash
# package-runtime.sh — stage, verify, and smoke-test a built dsh-termux runtime.
#
# Shared by release.yml and pre-release.yml so every
# publishing and pre-publish path runs the exact same packaging checks.
#
# Usage:
#   bash packaging/package-runtime.sh stage [--no-patchset]
#   bash packaging/package-runtime.sh verify
#   bash packaging/package-runtime.sh smoke
#
# Env:
#   DSH_RUNTIME_DIR   built runtime dir (default <repo>/dsh-termux)
#   GITHUB_WORKSPACE  checkout root (default: repo root)
#   GITHUB_ENV        when set, `stage` exports ARCHIVE (and PATCH_ARCHIVE)
set -euo pipefail

self_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="${GITHUB_WORKSPACE:-$(cd "$self_dir/.." && pwd)}"
cd "$REPO" || { echo "!! cannot cd to workspace: $REPO" >&2; exit 1; }
RT="${DSH_RUNTIME_DIR:-$REPO/dsh-termux}"

ARCHIVE="dsh-termux-runtime.tar.gz"
PATCH_ARCHIVE="dsh-termux-patches.tar.gz"

phase="${1:-}"
[ $# -gt 0 ] && shift
NO_PATCHSET=0
while [ $# -gt 0 ]; do
  case "$1" in
    --no-patchset) NO_PATCHSET=1 ;;
    *) echo "package-runtime.sh: unknown option: $1" >&2; exit 2 ;;
  esac
  shift
done

case "$phase" in
  stage|verify|smoke) ;;
  *) echo "usage: $0 <stage|verify|smoke> [--no-patchset]" >&2; exit 2 ;;
esac

if [ "$phase" = stage ]; then
  cp packaging/install.sh "$RT/install.sh"
  mkdir -p "$RT/lib" "$RT/scripts"
  cp lib/common.sh lib/patches.sh lib/update-help.sh lib/changelog.mjs "$RT/lib/"
  cp scripts/update.sh "$RT/scripts/"
  rm -rf "$RT/patches"
  cp -R patches "$RT/patches"
  cp VERSION "$RT/VERSION"
  cp NODE_VERSION "$RT/NODE_VERSION"
  cp CHANGELOG.md "$RT/CHANGELOG.md"
  cp CHANGELOG.en.md "$RT/CHANGELOG.en.md"
  extra_members=()
  for uf in UPSTREAM_CHANGELOG.md UPSTREAM_CHANGELOG.en.md; do
    if [ -f "$uf" ]; then
      cp "$uf" "$RT/$uf"
      extra_members+=("$uf")
    fi
  done

  # Android SELinux denies link(2) at extract time: drop stray native build
  # intermediates, dereference hard links, and refuse to ship any link entry.
  find "$RT/app/node_modules" -type d -path '*/build/*' \
    \( -name obj.target -o -name obj -o -name .deps \) -prune \
    -exec rm -rf {} + 2>/dev/null || true

  tar --hard-dereference -czf "$ARCHIVE" -C "$RT" node app lib scripts patches install.sh VERSION NODE_VERSION CHANGELOG.md CHANGELOG.en.md "${extra_members[@]}"
  LIST="$(tar -tvf "$ARCHIVE")"
  if grep -q ' link to ' <<< "$LIST"; then
    echo "!! runtime tarball contains hard-link entries (Android cannot extract them):" >&2
    grep ' link to ' <<< "$LIST" >&2
    exit 1
  fi

  cp packaging/install.sh ./install.sh
  [ -z "${GITHUB_ENV:-}" ] || echo "ARCHIVE=$ARCHIVE" >> "$GITHUB_ENV"

  sum_files=("$ARCHIVE" "install.sh")
  if [ "$NO_PATCHSET" != 1 ]; then
    bash packaging/build-patchset.sh -r "$RT" -o "$PATCH_ARCHIVE"
    [ -z "${GITHUB_ENV:-}" ] || echo "PATCH_ARCHIVE=$PATCH_ARCHIVE" >> "$GITHUB_ENV"
    sum_files=("$ARCHIVE" "$PATCH_ARCHIVE" "install.sh")
  fi

  CHECKSUM_FILE="SHA256SUMS"
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "${sum_files[@]}" > "$CHECKSUM_FILE"
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "${sum_files[@]}" > "$CHECKSUM_FILE"
  else
    echo "!! neither sha256sum nor shasum found in PATH" >&2
    exit 1
  fi
  [ -z "${GITHUB_ENV:-}" ] || echo "CHECKSUM_FILE=$CHECKSUM_FILE" >> "$GITHUB_ENV"

  if [ "$NO_PATCHSET" != 1 ]; then
    echo "Built: $ARCHIVE + $PATCH_ARCHIVE + $CHECKSUM_FILE"
    ls -lh "$ARCHIVE" "$PATCH_ARCHIVE" "$CHECKSUM_FILE"
  else
    echo "Built: $ARCHIVE + $CHECKSUM_FILE (--no-patchset)"
    ls -lh "$ARCHIVE" "$CHECKSUM_FILE"
  fi
  exit 0
fi

if [ "$phase" = verify ]; then
  want=(
    node/bin/node
    app/node_modules/@deepseek-ai/dsh/lib/bin.js
    app/.dsh-termux-patches/manifest.json
    install.sh
    lib/common.sh
    lib/patches.sh
    lib/update-help.sh
    lib/changelog.mjs
    scripts/update.sh
    patches/apply.mjs
    patches/rules.mjs
    patches/compat-v2.patch
    VERSION
    NODE_VERSION
    CHANGELOG.md
    CHANGELOG.en.md
  )
  # Ensure every file listed in the patch manifest is present in the tarball.
  while IFS= read -r rel; do
    [ -n "$rel" ] || continue
    want+=("app/node_modules/@deepseek-ai/$rel")
  done < <(python3 -c 'import json,sys; print("\n".join(json.load(open(sys.argv[1])).get("files", {}).keys()))' "$RT/app/.dsh-termux-patches/manifest.json")

  LIST="$(tar -tzf "$ARCHIVE")"
  miss=0
  for f in "${want[@]}"; do
    if ! grep -qx "$f" <<< "$LIST"; then
      echo "MISSING from tarball: $f" >&2
      miss=1
    fi
  done
  [ "$miss" = 0 ] || { echo "FAIL: tarball structure" >&2; exit 1; }
  echo "OK: tarball verified ($(grep -c '' <<< "$LIST") entries)"
  exit 0
fi

# phase = smoke
if ! command -v patchelf >/dev/null 2>&1; then
  sudo apt-get update
  sudo apt-get install -y patchelf
fi
if [ ! -e /lib/ld-linux-aarch64.so.1 ]; then
  LOADER="$(ldconfig -p | awk '/ld-linux-aarch64/{print $NF; exit}')"
  test -n "$LOADER"
  sudo ln -sf "$LOADER" /lib/ld-linux-aarch64.so.1
fi

T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin" "$T/home"
printf '#!/bin/sh\nexit 0\n' > "$T/bin/grun"
chmod +x "$T/bin/grun"

PATH="$T/bin:$PATH" HOME="$T/home" GLIBC_PREFIX=/ \
  bash ./install.sh -y -p "$ARCHIVE" \
    --prefix "$T/prefix/dsh-termux" --bin "$T/bin2"

test -x "$T/prefix/dsh-termux/node/bin/node"
test -f "$T/prefix/dsh-termux/app/node_modules/@deepseek-ai/dsh/lib/bin.js"
test -f "$T/prefix/dsh-termux/install.sh"
test -f "$T/prefix/dsh-termux/lib/common.sh"
test -f "$T/prefix/dsh-termux/lib/patches.sh"
test -f "$T/prefix/dsh-termux/lib/update-help.sh"
test -f "$T/prefix/dsh-termux/lib/changelog.mjs"
test -f "$T/prefix/dsh-termux/scripts/update.sh"
test -f "$T/prefix/dsh-termux/NODE_VERSION"
test -f "$T/prefix/dsh-termux/CHANGELOG.md"
test -f "$T/prefix/dsh-termux/CHANGELOG.en.md"
test -x "$T/prefix/dsh-termux/bin/dsh-open"
grep -q '^exec ".*node/bin/node" --expose-internals ".*bin\.js" "\$@"' \
  "$T/prefix/dsh-termux/bin/dsh"
if grep -q 'exec grun' "$T/prefix/dsh-termux/bin/dsh"; then
  echo "FAIL: wrapper routes Node through grun" >&2
  exit 1
fi
test -L "$T/bin2/dsh"
HOME="$T/home" bash "$T/bin2/dsh" --version
grep -q "# dsh-termux" "$T/home/.bashrc"
echo "OK: installer smoke passed"
