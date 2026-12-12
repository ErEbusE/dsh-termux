#!/usr/bin/env bash
# patch-matrix.sh — verify that DSH_PATCH_SET applies, re-applies idempotently,
# and reverses cleanly against published npm sub-package tarballs (seconds, no
# full npm install, no touching any live runtime).
#
# Usage:
#   bash tests/patch-matrix.sh                        # npm latest + next + alpha dist-tags
#   PATCH_MATRIX_VERSIONS="0.2.2-rc.5" bash ...       # explicit space-separated versions
#   PATCH_MATRIX_PATCHES=<dir> bash ...               # alternate patches/ directory
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO"

fail() { echo "FAIL [patch-matrix]: $*" >&2; exit 1; }
ok()   { echo "OK [patch-matrix]: $*"; }
note() { echo "note [patch-matrix]: $*"; }

# shellcheck source=../lib/patches.sh
source "$REPO/lib/patches.sh"

PATCHES_DIR="${PATCH_MATRIX_PATCHES:-$REPO/patches}"
case "$PATCHES_DIR" in /*) ;; *) PATCHES_DIR="$REPO/${PATCHES_DIR#./}" ;; esac
[ -d "$PATCHES_DIR" ] || fail "patches dir not found: $PATCHES_DIR"

DL_TIMEOUT=40

# Keep temp trees inside the repo (Termux forbids system /tmp).
WORK="$(mktemp -d "$REPO/.patch-matrix.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT INT TERM

curl_registry() {
  local url="$1" http tmp
  tmp="$WORK/.resp.$BASHPID.json"
  http="$(curl -s --retry 3 --retry-all-errors --max-time "$DL_TIMEOUT" -o "$tmp" -w '%{http_code}' "$url" || echo 000)"
  case "$http" in
    200) cat "$tmp"; rm -f "$tmp"; return 0 ;;
    404) rm -f "$tmp"; return 22 ;;
    *)   rm -f "$tmp"; return 1 ;;
  esac
}

# unpack_target <version> <pkg> <inner> <pkgdir>
#   0  extracted
#   22 package/version absent from registry
#   23 file absent inside tarball (conditional entries skip; mandatory entries fail)
unpack_target() {
  local v="$1" pkg="$2" inner="$3" pkgdir="$4" esc url tgz
  esc="$(printf '%s' "@deepseek-ai/$pkg" | sed 's#/#%2F#')"
  url="$(curl_registry "https://registry.npmjs.org/$esc/$v" \
    | python3 -c 'import json,sys
try: print(json.load(sys.stdin)["dist"]["tarball"])
except Exception: pass' 2>/dev/null)"
  [ -n "$url" ] || return 22
  mkdir -p "$pkgdir" || fail "cannot create $pkgdir"
  tgz="$WORK/pkg.$BASHPID.tgz"
  curl -sL --retry 3 --retry-all-errors --retry-delay 2 --max-time 180 "$url" -o "$tgz" \
    || { rm -f "$tgz"; fail "failed downloading $pkg@$v"; }
  gzip -t "$tgz" 2>/dev/null \
    || { rm -f "$tgz"; fail "$pkg@$v: corrupt tarball (gzip check failed)"; }
  tar tzf "$tgz" "package/$inner" >/dev/null 2>&1 \
    || { rm -f "$tgz"; return 23; }
  tar xzf "$tgz" -C "$pkgdir" --strip-components=1 "package/$inner" \
    || { rm -f "$tgz"; fail "failed extracting $inner from $pkg@$v"; }
  rm -f "$tgz"
  [ -s "$pkgdir/$inner" ] || fail "$pkg@$v: extracted $inner is missing or empty"
}

declare -a WANT=()
if [ -n "${PATCH_MATRIX_VERSIONS:-}" ]; then
  for v in $PATCH_MATRIX_VERSIONS; do WANT+=("explicit:$v"); done
else
  DIST_TAGS="$(curl_registry 'https://registry.npmjs.org/@deepseek-ai%2Fdsh' \
    | python3 -c 'import json,sys
try: print(" ".join(f"{k}={v}" for k,v in json.load(sys.stdin).get("dist-tags",{}).items()))
except Exception: pass' 2>/dev/null)"
  [ -n "$DIST_TAGS" ] || fail "cannot query @deepseek-ai/dsh dist-tags from npm registry"
  for t in latest next alpha; do
    v="$(sed -n "s/.*$t=\([^ ]*\).*/\1/p" <<< "$DIST_TAGS")"
    [ -n "$v" ] && WANT+=("npm-$t:$v")
  done
fi
[ "${#WANT[@]}" -gt 0 ] || fail "no target versions resolved"

declare -a VERSIONS=()
: > "$WORK/origins"
for entry in "${WANT[@]}"; do
  v="${entry#*:}"; seen=0
  for x in "${VERSIONS[@]:-}"; do [ "$x" = "$v" ] && seen=1 && break; done
  [ "$seen" = 1 ] || VERSIONS+=("$v")
  printf '%s\n' "$entry" >> "$WORK/origins"
done

echo "=== patch-matrix (patches: ${PATCHES_DIR#"$REPO"/}) · builds: ${VERSIONS[*]} · entries: ${#DSH_PATCH_SET[@]} ==="

rc=0
for v in "${VERSIONS[@]}"; do
  line="$(grep -m1 -F ":$v" "$WORK/origins" 2>/dev/null || true)"
  src="${line%:*}"; [ -n "$line" ] || src="unknown"
  w="$WORK/$v/work"
  mkdir -p "$w/node_modules/@deepseek-ai"
  echo "--- $v (source: $src)"

  # Deduplicate (pkg, inner) downloads per version
  declare -A fetched=()
  for entry in "${DSH_PATCH_SET[@]}"; do
    IFS=: read -r _ rel _ _ <<<"$entry"
    [ -z "${fetched[$rel]:-}" ] || continue
    fetched["$rel"]=1
    pkg="${rel%%/*}"; inner="${rel#*/}"
    urc=0; unpack_target "$v" "$pkg" "$inner" "$w/node_modules/@deepseek-ai/$pkg" || urc=$?
    case "$urc" in
      0) ;;
      22) note "$pkg@$v absent from registry" ;;
      23) note "$pkg@$v lacks $inner" ;;
      *)  fail "unexpected error fetching $pkg@$v (rc=$urc)" ;;
    esac
  done
  unset fetched

  if ! out="$(dsh_apply_patch_set "$w" "$PATCHES_DIR" 2>&1)"; then
    printf '%s\n' "$out"
    echo "FAIL [patch-matrix]: $v ($src): apply failed" >&2
    rc=1; continue
  fi
  if strict_hits="$(grep -rnF 'HttpOnly; SameSite=Strict' "$w/node_modules/@deepseek-ai" 2>/dev/null)"; then
    printf '%s\n' "$strict_hits" >&2
    echo "FAIL [patch-matrix]: $v ($src): unpatched 'HttpOnly; SameSite=Strict' remains (silent conditional skip?)" >&2
    rc=1; continue
  fi
  remote_lib="$w/node_modules/@deepseek-ai/dsh-client-remote-connection/lib/index.js"
  if [ -f "$remote_lib" ] \
    && ! grep -qF 'dsh-termux-remote-samesite-lax' "$remote_lib" \
    && ! grep -qF 'dsh-termux-remote-sign-cookie-samesite-lax' "$remote_lib"; then
    echo "FAIL [patch-matrix]: $v ($src): dsh-client-remote-connection present but no SameSite=Lax patch applied" >&2
    rc=1; continue
  fi
  if ! out="$(dsh_apply_patch_set "$w" "$PATCHES_DIR" 2>&1)"; then
    printf '%s\n' "$out"
    echo "FAIL [patch-matrix]: $v ($src): idempotent re-apply failed" >&2
    rc=1; continue
  fi
  if ! out="$(dsh_reverse_patch_set "$w" "$PATCHES_DIR" 2>&1)"; then
    printf '%s\n' "$out"
    echo "FAIL [patch-matrix]: $v ($src): reverse failed" >&2
    rc=1; continue
  fi
  ok "$v ($src): apply + markers + idempotent re-apply + reverse clean"
done

[ "$rc" = 0 ] || fail "one or more builds failed patch-matrix"
ok "all ${#VERSIONS[@]} build(s) x ${#DSH_PATCH_SET[@]} patch(es) passed"
