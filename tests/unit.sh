#!/usr/bin/env bash
# tests/unit.sh — fast offline unit tests for lib/common.sh and lib/patches.sh.
# Always operates inside a temporary directory under the repo root (never /tmp
# and never the user's live runtime).
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO"

# shellcheck source=../lib/common.sh
source "$REPO/lib/common.sh"
# shellcheck source=../lib/patches.sh
source "$REPO/lib/patches.sh"

TMP="$(mktemp -d "$REPO/.test-unit.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT INT TERM

fail() { echo "FAIL [unit]: $*" >&2; exit 1; }

# --- 1. Wrapper generator & direct exec + $BROWSER + update shortcut --------
WDIR="$TMP/wrapper"
mkdir -p "$WDIR"
write_dsh_wrapper "$WDIR/dsh" /fake/node /fake/bin.js
bash -n "$WDIR/dsh"
sh -n "$WDIR/dsh-open"
[ -x "$WDIR/dsh" ] || fail "wrapper not executable"
[ -x "$WDIR/dsh-open" ] || fail "opener not executable"

opener="$WDIR/dsh-open"
grep -qF 'exec "/fake/node" --expose-internals "/fake/bin.js" "$@"' "$WDIR/dsh" \
  || fail "wrapper missing direct exec line"
if grep -q 'exec grun' "$WDIR/dsh"; then
  fail "wrapper still routes Node through grun"
fi
grep -qF 'unset LD_PRELOAD' "$WDIR/dsh" || fail "wrapper missing unset LD_PRELOAD"
grep -qF "export BROWSER=\"$opener\"" "$WDIR/dsh" || fail "wrapper missing BROWSER export"

sed '$d' "$WDIR/dsh" > "$WDIR/head.sh"
probe_browser() { bash -c '. "$1"; printf %s "${BROWSER-}"' _ "$WDIR/head.sh"; }
picked="$(BROWSER='' probe_browser)"
[ "$picked" = "$opener" ] || fail "BROWSER not pointed at opener (got '$picked')"
kept="$(BROWSER=/usr/bin/firefox probe_browser)"
[ "$kept" = "/usr/bin/firefox" ] || fail "inherited BROWSER overridden (got '$kept')"

printf '%s\n' '#!/bin/sh' 'printf "%s\n" "$*"' > "$WDIR/fake-updater.sh"
chmod +x "$WDIR/fake-updater.sh"
write_dsh_wrapper "$WDIR/dsh-up" /fake/node /fake/bin.js "$WDIR/fake-updater.sh"
bash -n "$WDIR/dsh-up"
got="$(bash "$WDIR/dsh-up" update -t next -y)"
[ "$got" = "-t next -y" ] || fail "update shortcut forwarded '$got'"
if grep -q '"update"' "$WDIR/dsh"; then
  fail "three-arg wrapper unexpectedly emitted update hook"
fi
echo "OK: wrapper generator (direct exec + BROWSER + update shortcut)"

# --- 2. $BROWSER opener dispatch (URL vs file path) -------------------------
mkdir -p "$WDIR/stub"
for t in termux-open-url termux-open; do
  printf '#!/bin/sh\necho "%s"\n' "$t" > "$WDIR/stub/$t"
  chmod +x "$WDIR/stub/$t"
done
expect_opener() {
  local want="$1" arg="$2" actual
  actual="$(PATH="$WDIR/stub:$PATH" sh "$opener" "$arg")"
  [ "$actual" = "$want" ] || fail "opener('$arg') -> '$actual', expected '$want'"
}
expect_opener termux-open-url "http://127.0.0.1:3080"
expect_opener termux-open-url "https://example.com/a?b=c"
expect_opener termux-open "/home/u/report.html"
expect_opener termux-open "/home/u/chart.svg"
expect_opener termux-open "/home/u/notes.md"
if PATH="$WDIR/stub:$PATH" sh "$opener" >/dev/null 2>&1; then
  fail "opener with no args should fail"
fi
echo "OK: opener dispatches URLs to termux-open-url and paths to termux-open"

# --- 3. Node version validator (^24.22.3 || >=26.13.1) ----------------------
NODE_PIN="$(tr -d '[:space:]' < "$REPO/NODE_VERSION")"
validate_node_version "$NODE_PIN" >/dev/null || fail "NODE_VERSION '$NODE_PIN' failed validate_node_version"
validate_node_version "24.22.3" >/dev/null || fail "24.22.3 should pass"
validate_node_version "24.23.0" >/dev/null || fail "24.23.0 should pass"
validate_node_version "26.13.1" >/dev/null || fail "26.13.1 should pass"
validate_node_version "26.14.0" >/dev/null || fail "26.14.0 should pass"
validate_node_version "27.0.0"  >/dev/null || fail "27.0.0 should pass"
for bad in "22.20.0" "24.9.0" "24.22.2" "25.0.0" "26.13.0" "20.19.0" "abc" "24.23"; do
  if validate_node_version "$bad" >/dev/null 2>&1; then
    fail "validate_node_version unexpectedly accepted '$bad'"
  fi
done
echo "OK: validate_node_version (^24.22.3 || >=26.13.1, NODE_VERSION=$NODE_PIN)"

# --- 4. SemVer comparator, support floor, spec & dist-tag helpers -----------
assert_cmp() {
  local a="$1" b="$2" want="$3" rc=0
  dsh_version_cmp "$a" "$b" || rc=$?
  [ "$rc" = "$want" ] || fail "dsh_version_cmp '$a' '$b' -> $rc, expected $want"
}
assert_cmp "0.2.2-rc.5" "0.2.2-rc.5" 0
assert_cmp "0.2.2-rc.6" "0.2.2-rc.5" 1
assert_cmp "0.2.2"      "0.2.2-rc.5" 1
assert_cmp "0.2.3-alpha.1" "0.2.2-rc.5" 1
assert_cmp "0.2.2-rc.4" "0.2.2-rc.5" 2
assert_cmp "0.1.5-alpha.1" "0.2.2-rc.5" 2
assert_cmp "not-a-ver"  "0.2.2-rc.5" 3

# Support floor guard
rc=0; dsh_version_below_floor "0.2.2-rc.4" || rc=$?
[ "$rc" = 0 ] || fail "0.2.2-rc.4 should be below floor ($DSH_NPM_SUPPORT_FLOOR)"
rc=0; dsh_version_below_floor "$DSH_NPM_SUPPORT_FLOOR" || rc=$?
[ "$rc" = 1 ] || fail "floor itself ($DSH_NPM_SUPPORT_FLOOR) should be allowed"
rc=0; dsh_version_below_floor "0.2.3-alpha.3" || rc=$?
[ "$rc" = 1 ] || fail "0.2.3-alpha.3 should be above floor"

# Spec & dist-tag parsing
[ "$(dsh_spec_version "@deepseek-ai/dsh@0.2.2-rc.5")" = "0.2.2-rc.5" ] || fail "dsh_spec_version exact"
[ "$(dsh_spec_version "@deepseek-ai/dsh@alpha")" = "alpha" ] || fail "dsh_spec_version tag"
[ "$(dsh_spec_version "@deepseek-ai/dsh")" = "" ] || fail "dsh_spec_version bare"
blob="{ next: '0.2.2-rc.5', latest: '0.2.2-rc.5', alpha: '0.2.3-alpha.3' }"
[ "$(dsh_dist_tag_version latest "$blob")" = "0.2.2-rc.5" ] || fail "dist-tag latest"
[ "$(dsh_dist_tag_version alpha "$blob")" = "0.2.3-alpha.3" ] || fail "dist-tag alpha"
if dsh_dist_tag_version nonexistent "$blob" >/dev/null 2>&1; then
  fail "dist-tag nonexistent should fail"
fi
DSH_PIN="$(tr -d '[:space:]' < "$REPO/DSH_VERSION")"
dsh_pin_ver="$(dsh_spec_version "$DSH_PIN")" || fail "DSH_VERSION '$DSH_PIN' is not a valid scoped spec"
[ -n "$dsh_pin_ver" ] || fail "DSH_VERSION '$DSH_PIN' lacks a version or dist-tag"
if _dsh_semver_parts "$dsh_pin_ver" >/dev/null 2>&1; then
  rc=0; dsh_version_below_floor "$dsh_pin_ver" || rc=$?
  [ "$rc" = 1 ] || fail "DSH_VERSION '$DSH_PIN' is below support floor ($DSH_NPM_SUPPORT_FLOOR)"
fi
echo "OK: semver, support floor ($DSH_NPM_SUPPORT_FLOOR), spec & dist-tag helpers (DSH_VERSION=$DSH_PIN)"

# --- 5. Patch helper regression guard (silent git-apply skip must fail) -----
entry="${DSH_PATCH_SET[0]}"
patch="${entry%%:*}"; rest="${entry#*:}"; rel="${rest%%:*}"
probe="$TMP/patch-probe"
target="$probe/node_modules/@deepseek-ai/$rel"
mkdir -p "$(dirname "$target")"
: > "$target"
if dsh_apply_patch "$probe" "$REPO/patches/$patch" "$rel" >/dev/null 2>&1; then
  fail "dsh_apply_patch reported success on an empty unpatchable file ($patch)"
fi
echo "OK: dsh_apply_patch fails loudly on unpatchable target ($patch)"

# --- 6. scripts/staging.sh credential sync & clean isolation ----------------
ST_PROD="$TMP/st-prod-dsh"
ST_HOME="$TMP/st-staging-dsh"
ST_RT="$TMP/st-runtime"
ST_BIN="$TMP/st-bin"
mkdir -p "$ST_PROD/sessions" "$ST_RT" "$ST_BIN"
printf 'secret-key: demo\n' > "$ST_PROD/.credentials.yaml"
printf 'FOO=bar\n' > "$ST_PROD/.env"
printf 'prod-only: true\n' > "$ST_PROD/settings.yaml"
printf 'session-data\n' > "$ST_PROD/sessions/s1.jsonl"
ln -sf /nonexistent "$ST_BIN/dsh-staging"
printf 'keep-prod-dsh\n' > "$ST_BIN/dsh"

DSH_PROD_HOME="$ST_PROD" DSH_STAGING_HOME="$ST_HOME" DSH_STAGING_DIR="$ST_RT" DSH_BIN_DIR="$ST_BIN" \
  bash "$REPO/scripts/staging.sh" sync-creds >/dev/null
[ -f "$ST_HOME/.credentials.yaml" ] && [ ! -L "$ST_HOME/.credentials.yaml" ] || fail "sync-creds must copy (not symlink) .credentials.yaml"
[ -f "$ST_HOME/.env" ] && [ ! -L "$ST_HOME/.env" ] || fail "sync-creds must copy (not symlink) .env"
[ ! -e "$ST_HOME/settings.yaml" ] || fail "sync-creds must NOT copy settings.yaml"
[ ! -e "$ST_HOME/sessions" ] || fail "sync-creds must NOT copy sessions/"
mode="$(stat -c '%a' "$ST_HOME/.credentials.yaml" 2>/dev/null || stat -f '%Lp' "$ST_HOME/.credentials.yaml")"
[ "$mode" = "600" ] || fail ".credentials.yaml mode should be 600, got $mode"

# Second sync-creds without --force must preserve edits in staging
printf 'staging-override: 1\n' > "$ST_HOME/.credentials.yaml"
DSH_PROD_HOME="$ST_PROD" DSH_STAGING_HOME="$ST_HOME" DSH_STAGING_DIR="$ST_RT" DSH_BIN_DIR="$ST_BIN" \
  bash "$REPO/scripts/staging.sh" sync-creds >/dev/null
grep -qF 'staging-override: 1' "$ST_HOME/.credentials.yaml" || fail "sync-creds overwrote existing creds without --force"

# clean removes staging runtime + dsh-staging symlink, keeps ST_HOME and prod bin/dsh
DSH_PROD_HOME="$ST_PROD" DSH_STAGING_HOME="$ST_HOME" DSH_STAGING_DIR="$ST_RT" DSH_BIN_DIR="$ST_BIN" \
  bash "$REPO/scripts/staging.sh" clean >/dev/null
[ ! -d "$ST_RT" ] || fail "staging clean did not remove runtime dir"
[ ! -e "$ST_BIN/dsh-staging" ] && [ ! -L "$ST_BIN/dsh-staging" ] || fail "staging clean did not remove dsh-staging symlink"
[ -f "$ST_BIN/dsh" ] || fail "staging clean touched production bin/dsh!"
[ -d "$ST_HOME" ] || fail "staging clean without --all deleted STAGING_HOME!"
DSH_PROD_HOME="$ST_PROD" DSH_STAGING_HOME="$ST_HOME" DSH_STAGING_DIR="$ST_RT" DSH_BIN_DIR="$ST_BIN" \
  bash "$REPO/scripts/staging.sh" clean --all >/dev/null
[ ! -d "$ST_HOME" ] || fail "staging clean --all did not remove STAGING_HOME"
echo "OK: scripts/staging.sh (sync-creds 0600 one-way isolation + clean)"

# --- 7. packaging/install.sh & scripts/update.sh CLI contracts --------------
inst_help="$(bash "$REPO/packaging/install.sh" -h)"
for opt in -y --yes -r --release -p --package --prefix --bin -h --help; do
  grep -qF -- "$opt" <<< "$inst_help" || fail "install.sh -h missing $opt"
done
# install.sh must never auto-hijack a leftover *-runtime.tar.gz in $PWD
if grep -q '\*-runtime\.tar\.gz' "$REPO/packaging/install.sh"; then
  fail "install.sh still auto-scans for *-runtime.tar.gz in PWD"
fi
echo "OK: packaging/install.sh CLI contract (no silent PWD tarball hijack)"

# --- 8. Read-only [0.3.0-alpha.1, 0.3.0-rc.2) agent-loop agents warning ------
MIG_HOME="$TMP/mig-dsh-home"
mkdir -p "$MIG_HOME/profiles/web"
MIG_FILE="$MIG_HOME/profiles/web/cordis.patch.yml"
cat > "$MIG_FILE" <<'YAML'
- id: other-plugin
  name: "@deepseek-ai/dsh-other"
  config:
    agents: []
- id: agent-loop
  name: "@deepseek-ai/dsh-agent-loop"
  config:
    agents: []
    maxParallelToolCalls: 50
YAML
before_cksum="$(cksum < "$MIG_FILE")"
out_old="$(dsh_warn_removed_agent_loop_agents "0.2.3-alpha.4" "$MIG_HOME")"
[ -z "$out_old" ] || fail "unexpected migration warning for 0.2.3-alpha.4: $out_old"
out_alpha="$(dsh_warn_removed_agent_loop_agents "0.3.0-alpha.1" "$MIG_HOME")"
grep -qF "$MIG_FILE" <<< "$out_alpha" || fail "expected migration warning for 0.3.0-alpha.1 naming $MIG_FILE, got: $out_alpha"
out_rc1="$(dsh_warn_removed_agent_loop_agents "0.3.0-rc.1" "$MIG_HOME")"
grep -qF "$MIG_FILE" <<< "$out_rc1" || fail "expected migration warning for 0.3.0-rc.1 naming $MIG_FILE, got: $out_rc1"
out_rc2="$(dsh_warn_removed_agent_loop_agents "0.3.0-rc.2" "$MIG_HOME")"
[ -z "$out_rc2" ] || fail "unexpected migration warning for 0.3.0-rc.2 (upstream #10488 accepts legacy agents): $out_rc2"
out_rel="$(dsh_warn_removed_agent_loop_agents "0.3.0" "$MIG_HOME")"
[ -z "$out_rel" ] || fail "unexpected migration warning for 0.3.0: $out_rel"
after_cksum="$(cksum < "$MIG_FILE")"
[ "$before_cksum" = "$after_cksum" ] || fail "dsh_warn_removed_agent_loop_agents modified $MIG_FILE!"

cat > "$MIG_FILE" <<'YAML'
- id: other-plugin
  name: "@deepseek-ai/dsh-other"
  config:
    agents: []
- id: agent-loop
  name: "@deepseek-ai/dsh-agent-loop"
  config:
    maxParallelToolCalls: 50
YAML
out_clean="$(dsh_warn_removed_agent_loop_agents "0.3.0-alpha.1" "$MIG_HOME")"
[ -z "$out_clean" ] || fail "false-positive migration warning after removing agent-loop agents: $out_clean"
echo "OK: dsh_warn_removed_agent_loop_agents ([0.3.0-alpha.1, 0.3.0-rc.2) read-only detector, zero false positives)"
