#!/usr/bin/env bash
# Offline unit tests for lib/patches.sh, packaging/build-patchset.sh, and patches/apply.mjs.
set -euo pipefail

# shellcheck disable=SC2034
UNIT_NAME="patches"
# shellcheck source=./helpers.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/helpers.sh"

# --- 5. Patch engine regression guard (unpatchable target must fail) --------
probe="$TMP/patch-probe"
target="$probe/node_modules/@deepseek-ai/dsh-session-persistence-jsonl/lib/index.js"
mkdir -p "$(dirname "$target")"
: > "$target"
if dsh_apply_patch_set "$probe" "$REPO/patches" >/dev/null 2>&1; then
  fail "dsh_apply_patch_set reported success on an empty unpatchable file"
fi
echo "OK: dsh_apply_patch_set fails loudly on unpatchable target"

# --- 11j(g). v2.2.1 -> v3.0.0 single-hop compat bridge contract check -------
PS_TAR="$TMP/v3-patches.tar.gz"
PS_STAGE="$TMP/v3-patches-stage"
mkdir -p "$PS_STAGE"
bash "$REPO/packaging/build-patchset.sh" -r "$REPO" -o "$PS_TAR" >/dev/null
tar -xzf "$PS_TAR" -C "$PS_STAGE" lib scripts patches VERSION NODE_VERSION CHANGELOG.md CHANGELOG.en.md
for req in lib/common.sh lib/patches.sh lib/update-help.sh lib/changelog.mjs scripts/update.sh patches/apply.mjs patches/rules.mjs patches/compat-v2.patch VERSION NODE_VERSION CHANGELOG.md CHANGELOG.en.md; do
  [ -f "$PS_STAGE/$req" ] || fail "patchset tarball missing $req"
done
compgen -G "$PS_STAGE/patches/*.patch" >/dev/null || fail "v2.2.1 compat: patchset has no patches/*.patch"
compat_entries="$(bash -c 'source "$1"; printf "%s\n" "${DSH_PATCH_SET[@]}"' _ "$PS_STAGE/lib/patches.sh")"
[ -n "$compat_entries" ] || fail "v2.2.1 compat: empty DSH_PATCH_SET"
while IFS= read -r e; do
  [ -n "$e" ] || continue
  [ -f "$PS_STAGE/patches/${e%%:*}" ] || fail "v2.2.1 compat: missing ${e%%:*}"
done <<< "$compat_entries"
echo "OK: build-patchset.sh members & v2.2.1 compat bridge contract"

# --- 13. Patch engine rollback (diskBuf) and partial reverse exit code ------
PE_DIR="$TMP/patch-engine-rollback"
PE_A="$PE_DIR/node_modules/@deepseek-ai/pkg-a/lib/index.js"
PE_B="$PE_DIR/node_modules/@deepseek-ai/pkg-b/lib/index.js"
mkdir -p "$(dirname "$PE_A")" "$(dirname "$PE_B")"
printf 'export const a = 1;\n' > "$PE_A"
printf 'export const b = 2;\n' > "$PE_B"

cat > "$TMP/pe-rules-ok.mjs" <<'PEROK'
export const PATCH_RULES = [
  {
    id: "rule-a",
    required: true,
    targets: [{ rel: "pkg-a/lib/index.js", marker: "marker-a" }],
    apply(src) { return src.replace("1;", "10; // marker-a"); },
  },
  {
    id: "rule-b",
    required: true,
    targets: [{ rel: "pkg-b/lib/index.js", marker: "marker-b" }],
    apply(src) { return src.replace("2;", "20; // marker-b"); },
  },
];
export const GLOBAL_INVARIANTS = [];
PEROK

cat > "$TMP/pe-rules-syntax-fail.mjs" <<'PERSYN'
export const PATCH_RULES = [
  {
    id: "rule-a",
    required: true,
    targets: [{ rel: "pkg-a/lib/index.js", marker: "marker-a" }],
    apply(src) { return src.replace("1;", "10; // marker-a"); },
  },
  {
    id: "rule-b",
    required: true,
    targets: [{ rel: "pkg-b/lib/index.js", marker: "marker-b" }],
    apply() { return "export const b = ( ; // marker-b"; },
  },
];
export const GLOBAL_INVARIANTS = [];
PERSYN

cat > "$TMP/pe-rules-inv-fail.mjs" <<'PERINV'
export const PATCH_RULES = [
  {
    id: "rule-a",
    required: true,
    targets: [{ rel: "pkg-a/lib/index.js", marker: "marker-a" }],
    apply(src) { return src.replace("1;", "11; // marker-a"); },
  },
  {
    id: "rule-b",
    required: true,
    targets: [{ rel: "pkg-b/lib/index.js", marker: "marker-b" }],
    apply(src) { return src.replace("2;", "99; // marker-b"); },
  },
];
export const GLOBAL_INVARIANTS = [
  {
    id: "no-99",
    files: ["pkg-b/lib/index.js"],
    check: (src) => !src.includes("99;"),
    message: "must not contain 99",
  },
];
PERINV

DSH_PATCH_RULES="$TMP/pe-rules-ok.mjs" node "$REPO/patches/apply.mjs" apply "$PE_DIR" >/dev/null
pe_a_patched="$(cat "$PE_A")"
pe_b_patched="$(cat "$PE_B")"

pe_test() {
  DSH_PATCH_RULES="$TMP/pe-rules-$1.mjs" node "$REPO/patches/apply.mjs" "$2" "$TMP/pe-copy"
}
cp -R "$PE_DIR" "$TMP/pe-copy"
state="$TMP/pe-copy/.dsh-termux-patches"
for bad in '{' '{"engineVersion":3,"files":[]}' '{"engineVersion":3,"files":{}}' \
           '{"engineVersion":3,"files":{"pkg-a/lib/index.js":{}}}'; do
  printf '%s' "$bad" > "$state/manifest.json"
  for op in verify reverse apply unmanifested; do
    if pe_test ok "$op" >"$TMP/pe-log" 2>&1; then fail "$op accepted corrupt manifest: $bad"; fi
    grep -qi 'restore' "$TMP/pe-log" || fail "no manifest recovery guidance"
    diff -r "$state/pristine" "$PE_DIR/.dsh-termux-patches/pristine" || fail "$op damaged backups"
  done
done

printf '%s\n' 'import { PATCH_RULES as both } from "./pe-rules-ok.mjs";' \
  'export const PATCH_RULES = both.slice(0, 1);' > "$TMP/pe-rules-one.mjs"
printf '%s\n' 'export { PATCH_RULES } from "./pe-rules-ok.mjs";' \
  'import { PATCH_RULES } from "./pe-rules-ok.mjs";' 'PATCH_RULES[1].when = () => false;' > "$TMP/pe-rules-inactive.mjs"
for mode in unchanged inactive replaced removed; do
  rm -rf "$TMP/pe-copy"
  cp -R "$PE_DIR" "$TMP/pe-copy"
  a="$TMP/pe-copy/node_modules/@deepseek-ai/pkg-a/lib/index.js"
  b="$TMP/pe-copy/node_modules/@deepseek-ai/pkg-b/lib/index.js"
  rules=one
  case "$mode" in
    inactive) rules=inactive ;;
    replaced) printf 'new upstream\n' > "$b" ;;
    removed) rm "$b" ;;
  esac
  if pe_test "$rules" verify >/dev/null 2>&1; then fail "verify ignored retired rule"; fi
  pe_test "$rules" apply >/dev/null
  pe_test "$rules" verify >/dev/null
  grep -q 'marker-a' "$a" || fail "lost active patch"
  case "$mode" in
    unchanged|inactive) grep -qxF 'export const b = 2;' "$b" || fail "retired patch still present" ;;
    replaced) grep -qxF 'new upstream' "$b" || fail "overwrote upstream replacement" ;;
    removed) [ ! -e "$b" ] || fail "recreated removed target" ;;
  esac
  pe_test "$rules" reverse >/dev/null
  grep -qxF 'export const a = 1;' "$a" || fail "reverse after retirement failed"
done

rm -rf "$TMP/pe-copy"
cp -R "$PE_DIR" "$TMP/pe-copy"
cat > "$TMP/pe-rules-extra.mjs" <<'PEEXTRA'
import { PATCH_RULES } from "./pe-rules-ok.mjs";
export { PATCH_RULES };
PATCH_RULES.push({
  id: "extra", targets: [{ rel: "pkg-a/lib/index.js", marker: "marker-extra" }],
  apply: (src) => src + "// marker-extra\n",
});
PEEXTRA
pe_test extra apply > "$TMP/pe-log"
grep -q '3 markers verified' <<< "$(dsh_summarize_patch_log "$TMP/pe-log")" || fail "counted files instead of markers"

# Syntax check failure on re-apply must restore prior diskBuf (patched state), keeping verify green
rc=0
DSH_PATCH_RULES="$TMP/pe-rules-syntax-fail.mjs" node "$REPO/patches/apply.mjs" apply "$PE_DIR" >/dev/null 2>&1 || rc=$?
[ "$rc" -ne 0 ] || fail "apply.mjs succeeded despite syntax error in rule-b"
[ "$(cat "$PE_A")" = "$pe_a_patched" ] || fail "syntax failure rollback clobbered pkg-a instead of restoring diskBuf"
[ "$(cat "$PE_B")" = "$pe_b_patched" ] || fail "syntax failure rollback clobbered pkg-b instead of restoring diskBuf"
DSH_PATCH_RULES="$TMP/pe-rules-ok.mjs" node "$REPO/patches/apply.mjs" verify "$PE_DIR" >/dev/null \
  || fail "manifest verify failed after syntax-error rollback"

# Invariant failure on re-apply must restore prior diskBuf (patched state), keeping verify green
rc=0
DSH_PATCH_RULES="$TMP/pe-rules-inv-fail.mjs" node "$REPO/patches/apply.mjs" apply "$PE_DIR" >/dev/null 2>&1 || rc=$?
[ "$rc" -ne 0 ] || fail "apply.mjs succeeded despite global invariant failure"
[ "$(cat "$PE_A")" = "$pe_a_patched" ] || fail "invariant failure rollback clobbered pkg-a instead of restoring diskBuf"
[ "$(cat "$PE_B")" = "$pe_b_patched" ] || fail "invariant failure rollback clobbered pkg-b instead of restoring diskBuf"
DSH_PATCH_RULES="$TMP/pe-rules-ok.mjs" node "$REPO/patches/apply.mjs" verify "$PE_DIR" >/dev/null \
  || fail "manifest verify failed after invariant rollback"

# Partial reverse: tamper pkg-b, reverse must exit 1, restore pkg-a, skip pkg-b, keep state dir
printf 'export const b = 999; // tampered\n' > "$PE_B"
rc=0
DSH_PATCH_RULES="$TMP/pe-rules-ok.mjs" node "$REPO/patches/apply.mjs" reverse "$PE_DIR" >/dev/null 2>&1 || rc=$?
[ "$rc" = "1" ] || fail "partial reverse expected rc=1, got $rc"
[ "$(cat "$PE_A")" = "export const a = 1;" ] || fail "partial reverse did not restore untouched pkg-a"
grep -qF 'tampered' "$PE_B" || fail "partial reverse overwrote tampered pkg-b"
[ -d "$PE_DIR/.dsh-termux-patches" ] || fail "partial reverse deleted .dsh-termux-patches state dir"
echo "OK: patches/apply.mjs rollback restores diskBuf (syntax + invariant) and partial reverse exits 1"

# Cross-file invariant: dsh-host-open-in-app importing __dshTermuxDesktop fails closed when dsh-native-command lacks export
XF_DIR="$TMP/patch-cross-file"
XF_NC="$XF_DIR/node_modules/@deepseek-ai/dsh-native-command/lib/index.js"
XF_OIA="$XF_DIR/node_modules/@deepseek-ai/dsh-host-open-in-app/lib/index.js"
mkdir -p "$(dirname "$XF_NC")" "$(dirname "$XF_OIA")"
printf 'export const ok = 1;\n' > "$XF_NC"
printf 'import { ok, } from "@deepseek-ai/dsh-native-command";\nexport const x = ok;\n' > "$XF_OIA"
xf_oia_orig="$(cat "$XF_OIA")"
cat > "$TMP/pe-rules-crossfile.mjs" <<'PERXF'
import { GLOBAL_INVARIANTS as REAL_INVARIANTS } from "./patches/rules.mjs";
export const PATCH_RULES = [
  {
    id: "inject-orphan-import",
    required: true,
    targets: [{ rel: "dsh-host-open-in-app/lib/index.js", marker: "__dshTermuxDesktop" }],
    apply(src) {
      return src.replace(
        /import \{([^}]+)\} from "@deepseek-ai\/dsh-native-command";/,
        (_, names) => `import {${names.replace(/,\s*$/, "")}, __dshTermuxDesktop } from "@deepseek-ai/dsh-native-command";`,
      );
    },
  },
];
export const GLOBAL_INVARIANTS = REAL_INVARIANTS.filter((i) => i.id === "termux-desktop-shared-export");
PERXF
sed -i "s|./patches/rules.mjs|$REPO/patches/rules.mjs|" "$TMP/pe-rules-crossfile.mjs"
xf_rc=0
xf_err="$(DSH_PATCH_RULES="$TMP/pe-rules-crossfile.mjs" node "$REPO/patches/apply.mjs" apply "$XF_DIR" 2>&1 >/dev/null)" || xf_rc=$?
[ "$xf_rc" -ne 0 ] || fail "cross-file invariant failed to catch missing __dshTermuxDesktop export"
grep -qF 'termux-desktop-shared-export' <<< "$xf_err" \
  || fail "cross-file invariant failure missing id: $xf_err"
[ "$(cat "$XF_OIA")" = "$xf_oia_orig" ] || fail "cross-file invariant failure did not roll back dsh-host-open-in-app"
echo "OK: patches/apply.mjs enforces cross-file termux-desktop-shared-export invariant and rolls back"
