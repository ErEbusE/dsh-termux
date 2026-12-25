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
grep -qF 'export PATH="$PATH:/data/data/com.termux/files/usr/glibc/bin"' "$WDIR/dsh" \
  || fail "wrapper should append glibc/bin to PATH"
if grep -qF 'export PATH="/data/data/com.termux/files/usr/glibc/bin:$PATH"' "$WDIR/dsh"; then
  fail "wrapper still prepends glibc/bin ahead of Termux bionic tools"
fi
grep -qF "export BROWSER=\"$opener\"" "$WDIR/dsh" || fail "wrapper missing BROWSER export"

sed '$d' "$WDIR/dsh" > "$WDIR/head.sh"
probe_browser() { bash -c '. "$1"; printf %s "${BROWSER-}"' _ "$WDIR/head.sh"; }
picked="$(BROWSER='' probe_browser)"
[ "$picked" = "$opener" ] || fail "BROWSER not pointed at opener (got '$picked')"
kept="$(BROWSER=/usr/bin/firefox probe_browser)"
[ "$kept" = "/usr/bin/firefox" ] || fail "inherited BROWSER overridden (got '$kept')"

mkdir -p "$WDIR/tz-stub"
printf '#!/bin/sh\necho "Asia/Shanghai"\n' > "$WDIR/tz-stub/getprop"
chmod +x "$WDIR/tz-stub/getprop"
probe_tz() { bash -c '. "$1"; printf %s "${TZ-}"' _ "$WDIR/head.sh"; }
got_tz="$(TZ='' PATH="$WDIR/tz-stub:$PATH" probe_tz)"
[ "$got_tz" = "Asia/Shanghai" ] || fail "TZ not propagated from getprop (got '$got_tz')"
kept_tz="$(TZ='America/New_York' PATH="$WDIR/tz-stub:$PATH" probe_tz)"
[ "$kept_tz" = "America/New_York" ] || fail "inherited TZ overridden (got '$kept_tz')"

printf '%s\n' '#!/bin/sh' 'printf "%s\n" "$*"' > "$WDIR/fake-updater.sh"
chmod +x "$WDIR/fake-updater.sh"
write_dsh_wrapper "$WDIR/dsh-up" /fake/node /fake/bin.js "$WDIR/fake-updater.sh"
bash -n "$WDIR/dsh-up"
got="$(bash "$WDIR/dsh-up" update -t next -y)"
[ "$got" = "-t next -y" ] || fail "update shortcut forwarded '$got'"
if grep -q '"update"' "$WDIR/dsh"; then
  fail "three-arg wrapper unexpectedly emitted update hook"
fi

# Custom install paths must be forwarded to the updater (ignoring conflicting env).
mkdir -p "$WDIR/custom-rt/bin" "$WDIR/custom-bin"
printf '%s\n' '#!/bin/sh' 'printf "RT=%s APP=%s BIN=%s ARGS=%s\n" "${DSH_RUNTIME_DIR:-}" "${DSH_APP_DIR:-}" "${DSH_BIN_DIR:-}" "$*"' > "$WDIR/fake-env-updater.sh"
chmod +x "$WDIR/fake-env-updater.sh"
write_dsh_wrapper "$WDIR/custom-rt/bin/dsh" /fake/node \
  "$WDIR/custom-rt/app/node_modules/@deepseek-ai/dsh/lib/bin.js" \
  "$WDIR/fake-env-updater.sh" "$WDIR/custom-bin"
env_got="$(DSH_RUNTIME_DIR=/wrong/rt DSH_APP_DIR=/wrong/app DSH_BIN_DIR=/wrong/bin \
  bash "$WDIR/custom-rt/bin/dsh" update check)"
[ "$env_got" = "RT=$WDIR/custom-rt APP=$WDIR/custom-rt/app BIN=$WDIR/custom-bin ARGS=check" ] \
  || fail "wrapper did not forward custom paths to updater: '$env_got'"
echo "OK: wrapper generator (direct exec + BROWSER + update shortcut + custom path binding)"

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

# --- 3. Node version validator (^24.22.3 || >=26.15.1) ----------------------
[ "$DSH_NODE_VERSION_REQ" = "^24.22.3 || >=26.15.1" ] \
  || fail "unexpected DSH_NODE_VERSION_REQ: '$DSH_NODE_VERSION_REQ'"
NODE_PIN="$(tr -d '[:space:]' < "$REPO/NODE_VERSION")"
validate_node_version "$NODE_PIN" >/dev/null || fail "NODE_VERSION '$NODE_PIN' failed validate_node_version"
for good in "24.22.3" "24.23.0" "24.24.0" "26.15.1" "v26.15.1" "26.16.0" "27.0.0"; do
  validate_node_version "$good" >/dev/null || fail "'$good' should pass validate_node_version"
done
for bad in "22.20.0" "24.9.0" "24.22.2" "25.0.0" "26.13.0" "26.13.1" "26.14.0" "26.15.0" "v26.15.0" "27.0.0-alpha.0.3.0" "20.19.0" "abc" "24.23"; do
  if validate_node_version "$bad" >/dev/null 2>&1; then
    fail "validate_node_version unexpectedly accepted '$bad'"
  fi
done
echo "OK: validate_node_version ($DSH_NODE_VERSION_REQ, NODE_VERSION=$NODE_PIN)"

# --- 3b. Entrypoint guards reject vulnerable DSH_NODE_VERSION=26.15.0 -------
assert_node_guard_rejects() {
  local label="$1"; shift
  local rc=0 err=""
  err="$(DSH_NODE_VERSION="26.15.0" "$@" 2>&1 >/dev/null)" || rc=$?
  [ "$rc" -ne 0 ] || fail "$label unexpectedly accepted DSH_NODE_VERSION=26.15.0"
  grep -qF "$DSH_NODE_VERSION_REQ" <<< "$err" \
    || fail "$label refusal missing requirement ($DSH_NODE_VERSION_REQ): $err"
}
assert_node_guard_rejects "install-node.sh" bash "$REPO/scripts/install-node.sh"
assert_node_guard_rejects "setup.sh -y" bash "$REPO/scripts/setup.sh" -y
assert_node_guard_rejects "setup.sh --interaction -y" bash "$REPO/scripts/setup.sh" --interaction -y
assert_node_guard_rejects "build-runtime.sh" bash "$REPO/packaging/build-runtime.sh"
echo "OK: install/setup/build entrypoints reject vulnerable DSH_NODE_VERSION=26.15.0"

# --- 3c. Unified dev-script CLI look (non-TTY smoke) -------------------------
ui_rc=0
ui_script_out="$(DSH_NODE_VERSION=26.15.0 bash "$REPO/scripts/setup.sh" -y 2>&1)" || ui_rc=$?
[ "$ui_rc" -ne 0 ] || fail "setup.sh -y unexpectedly accepted vulnerable Node"
grep -qF 'DeepSeek Harness' <<< "$ui_script_out" || fail "setup.sh missing shared UI header: $ui_script_out"
grep -qF '✕' <<< "$ui_script_out" || fail "setup.sh missing shared ✕ error marker: $ui_script_out"
ui_rc=0
ui_script_out="$(bash "$REPO/scripts/setup.sh" --unknown-option 2>&1)" || ui_rc=$?
[ "$ui_rc" = "2" ] || fail "setup.sh --unknown-option expected rc=2, got $ui_rc"
grep -qF '✕' <<< "$ui_script_out" || fail "setup.sh unknown-option missing shared ✕ error marker: $ui_script_out"

# ui_rail must preserve a final line lacking a trailing newline.
rail_out="$(printf 'first\nlast_no_nl' | ui_rail)"
grep -qF 'first' <<< "$rail_out" || fail "ui_rail dropped first line: $rail_out"
grep -qF 'last_no_nl' <<< "$rail_out" || fail "ui_rail dropped final line without newline: $rail_out"

# dsh_summarize_patch_log counts applied / skipped / markers from patch output.
sum_log="$TMP/patch-summary.log"
cat > "$sum_log" <<'SUMLOG'
==> a.patch -> a/lib/index.js
    OK (patch matches the installed version)
==> b.patch -> b/lib/index.js
    -- skipped: no 'foo' in this dsh version (not applicable)
==> c.patch -> c/lib/index.js
    OK (patch matches the installed version)
==> Verifying patch markers
    OK marker present: a/lib/index.js
    OK marker present: c/lib/index.js
SUMLOG
sum_out="$(dsh_summarize_patch_log "$sum_log")"
[ "$sum_out" = "applied 2, skipped 1 (2 markers verified)" ] \
  || fail "unexpected dsh_summarize_patch_log output: '$sum_out'"

# staging.sh <subcmd> -h must not leak ui_header to stdout.
for sc in install clean sync-creds; do
  sc_stdout="$TMP/st-${sc}.out"
  sc_stderr="$TMP/st-${sc}.err"
  bash "$REPO/scripts/staging.sh" "$sc" -h >"$sc_stdout" 2>"$sc_stderr" \
    || fail "staging.sh $sc -h failed"
  [ ! -s "$sc_stdout" ] || fail "staging.sh $sc -h leaked stdout: $(cat "$sc_stdout")"
  grep -qF 'Usage:' "$sc_stderr" || fail "staging.sh $sc -h missing Usage on stderr"
done

# DSH_SUBSTAGE=1 switches child scripts from full ui_header to compact ▸ header.
for scr in install-dsh.sh apply-patches.sh; do
  empty_rt="$TMP/empty-rt-${scr%.sh}"
  mkdir -p "$empty_rt"
  ui_rc=0
  ui_script_out="$(DSH_RUNTIME_DIR="$empty_rt" bash "$REPO/scripts/$scr" 2>&1)" || ui_rc=$?
  [ "$ui_rc" -ne 0 ] || fail "$scr unexpectedly succeeded with empty runtime"
  grep -qF 'DeepSeek Harness' <<< "$ui_script_out" || fail "$scr standalone missing ui_header: $ui_script_out"
  grep -qF '✕' <<< "$ui_script_out" || fail "$scr standalone missing ✕ marker: $ui_script_out"

  ui_rc=0
  ui_script_out="$(DSH_SUBSTAGE=1 DSH_RUNTIME_DIR="$empty_rt" bash "$REPO/scripts/$scr" 2>&1)" || ui_rc=$?
  [ "$ui_rc" -ne 0 ] || fail "$scr (substage) unexpectedly succeeded with empty runtime"
  grep -qF '▸' <<< "$ui_script_out" || fail "$scr (substage) missing compact ▸ header: $ui_script_out"
  if grep -qF 'DeepSeek Harness' <<< "$ui_script_out"; then
    fail "$scr (substage) leaked full ui_header: $ui_script_out"
  fi
done

# Pipe safety: stdout redirected to a pipe while stderr is a TrueColor PTY must
# NOT receive ANSI escape sequences.
python3 - "$REPO/scripts/staging.sh" "$TMP" <<'PY' || fail "stdout pipe ANSI leak check failed"
import os, pty, subprocess, sys

staging, tmpdir = sys.argv[1:]
m, s = pty.openpty()
env = os.environ.copy()
env.update({
    "TERM": "xterm-256color", "COLORTERM": "truecolor", "COLUMNS": "80",
    "DSH_STAGING_DIR": os.path.join(tmpdir, "no-such-st-rt"),
    "DSH_STAGING_HOME": os.path.join(tmpdir, "no-such-st-home"),
    "DSH_BIN_DIR": os.path.join(tmpdir, "no-such-st-bin"),
})
env.pop("NO_COLOR", None)
p = subprocess.Popen(
    ["bash", staging, "status"],
    stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=s, env=env,
)
os.close(s)
out, _ = p.communicate()
os.close(m)
assert p.returncode == 0, f"staging.sh status rc={p.returncode}"
text = out.decode("utf-8", errors="replace")
assert "\x1b[" not in text, f"ANSI escape leaked to piped stdout: {text!r}"
assert "Staging · Status" in text, f"missing status header: {text!r}"
PY
echo "OK: dev scripts render the shared DeepSeek Harness UI (pipe-safe, substage-aware)"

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

# --- 5. Patch engine regression guard (unpatchable target must fail) --------
probe="$TMP/patch-probe"
target="$probe/node_modules/@deepseek-ai/dsh-session-persistence-jsonl/lib/index.js"
mkdir -p "$(dirname "$target")"
: > "$target"
if dsh_apply_patch_set "$probe" "$REPO/patches" >/dev/null 2>&1; then
  fail "dsh_apply_patch_set reported success on an empty unpatchable file"
fi
echo "OK: dsh_apply_patch_set fails loudly on unpatchable target"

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
# staging wrapper must hard-pin DSH_HOME (never inherit a live prod DSH_HOME).
ST_WRAP_DIR="$TMP/st-wrap-check"
mkdir -p "$ST_WRAP_DIR/bin"
# shellcheck disable=SC2016
(
  ST_FN="$(sed -n '/^write_staging_wrapper() {/,/^}/p' "$REPO/scripts/staging.sh")"
  # shellcheck disable=SC2034  # consumed inside eval'd write_staging_wrapper
  CMD_NAME="dsh-staging"
  eval "$ST_FN"
  write_staging_wrapper "$ST_WRAP_DIR/bin/dsh-staging" /fake/node /fake/bin.js "$TMP/pinned-st-home" "$ST_WRAP_DIR/scripts/update.sh"
)
grep -qF "export DSH_HOME=\"$TMP/pinned-st-home\"" "$ST_WRAP_DIR/bin/dsh-staging" \
  || fail "staging wrapper does not hard-pin DSH_HOME"
if grep -qF '${DSH_HOME:-' "$ST_WRAP_DIR/bin/dsh-staging"; then
  fail "staging wrapper still inherits external DSH_HOME"
fi
echo "OK: scripts/staging.sh (sync-creds 0600 one-way isolation + clean + pinned DSH_HOME)"

# --- 7. packaging/install.sh & scripts/update.sh CLI contracts --------------
inst_help="$(bash "$REPO/packaging/install.sh" -h)"
for opt in -y --yes -r --release -p --package --prefix --bin --no-modify-path -h --help; do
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

# --- 8b. Read-only >= 0.4.0-alpha.1 migration warnings -----------------------
V04_HOME="$TMP/v04-dsh-home"
mkdir -p "$V04_HOME/storages" "$V04_HOME/profiles/web"
V04_WS="$V04_HOME/storages/workspace.json"
V04_SCH="$V04_HOME/storages/schedule.json"
V04_CFG="$V04_HOME/profiles/web/cordis.patch.yml"
V04_CLEAN="$V04_HOME/profiles/clean/cordis.patch.yml"
mkdir -p "$(dirname "$V04_CLEAN")"

printf '{"version":2,"workspaces":[]}\n' > "$V04_WS"
printf '{\n  "version": 2,\n  "tasks": []\n}\n' > "$V04_SCH"
cat > "$V04_CFG" <<'YAML'
- id: other-plugin
  name: "@deepseek-ai/dsh-other"
  config:
    provider: deepseek-official
    model: foo
    reportReasoningEffort: low
    deepseekTimeoutMs: 1000
YAML

# Version boundary: 0.3.x must stay silent
[ -z "$(dsh_warn_v04_migrations "0.3.0-rc.4" "$V04_HOME")" ] || fail "unexpected v0.4 warning for 0.3.0-rc.4"
[ -z "$(dsh_warn_v04_migrations "0.3.0-rc.5" "$V04_HOME")" ] || fail "unexpected v0.4 warning for 0.3.0-rc.5"

# Storage v2 warns for both workspace.json and schedule.json on 0.4.0-alpha.1 and 0.4.0
ws_ck_before="$(cksum < "$V04_WS")"
sch_ck_before="$(cksum < "$V04_SCH")"
cfg_ck_before="$(cksum < "$V04_CFG")"
for v04_ver in "0.4.0-alpha.1" "0.4.0"; do
  v04_out="$(dsh_warn_v04_migrations "$v04_ver" "$V04_HOME")"
  grep -qF "$V04_WS" <<< "$v04_out" || fail "missing workspace.json v3 warning for $v04_ver: $v04_out"
  grep -qF "$V04_SCH" <<< "$v04_out" || fail "missing schedule.json v3 warning for $v04_ver: $v04_out"
  if grep -qF "$V04_CFG" <<< "$v04_out"; then
    fail "false-positive auxiliary-model warning on unrelated plugin for $v04_ver: $v04_out"
  fi
done
[ "$ws_ck_before" = "$(cksum < "$V04_WS")" ] || fail "dsh_warn_v04_migrations modified $V04_WS!"
[ "$sch_ck_before" = "$(cksum < "$V04_SCH")" ] || fail "dsh_warn_v04_migrations modified $V04_SCH!"
[ "$cfg_ck_before" = "$(cksum < "$V04_CFG")" ] || fail "dsh_warn_v04_migrations modified $V04_CFG!"

# Cross-boundary gating: upgrades already on >= 0.4.0-alpha.1 stay silent;
# upgrades from < 0.4.0-alpha.1 or unknown prev_ver still warn.
[ -z "$(dsh_warn_v04_migrations "0.4.0-alpha.2" "$V04_HOME" "0.4.0-alpha.1")" ] \
  || fail "unexpected v0.4 warning for 0.4.0-alpha.1 -> 0.4.0-alpha.2"
[ -z "$(dsh_warn_v04_migrations "0.4.0" "$V04_HOME" "0.4.0-alpha.1")" ] \
  || fail "unexpected v0.4 warning for 0.4.0-alpha.1 -> 0.4.0"
[ -z "$(dsh_warn_v04_migrations "0.4.1" "$V04_HOME" "0.4.0")" ] \
  || fail "unexpected v0.4 warning for 0.4.0 -> 0.4.1"
v04_from_03="$(dsh_warn_v04_migrations "0.4.0-alpha.1" "$V04_HOME" "0.3.0-rc.4")"
grep -qF "$V04_WS" <<< "$v04_from_03" || fail "missing v0.4 warning for 0.3.0-rc.4 -> 0.4.0-alpha.1"
v04_from_unk="$(dsh_warn_v04_migrations "0.4.0-alpha.1" "$V04_HOME" "unknown")"
grep -qF "$V04_WS" <<< "$v04_from_unk" || fail "missing v0.4 warning for unknown -> 0.4.0-alpha.1"

# Migrated v3 stores + migrated auxiliary-model configs stay completely silent
printf '{"version": 3,"workspaces":[],"environments":[]}\n' > "$V04_WS"
printf '{"version": 3,"tasks":[]}\n' > "$V04_SCH"
cat > "$V04_CLEAN" <<'YAML'
- id: auxiliary-model-session-title
  config:
    model: primary
- id: translator
  config:
    provider: llm
    llmTimeoutMs: 5000
YAML
v04_silent="$(dsh_warn_v04_migrations "0.4.0-alpha.1" "$V04_HOME")"
[ -z "$v04_silent" ] || fail "unexpected v0.4 warning on migrated v3 stores/configs: $v04_silent"

# Every legacy auxiliary-model shape triggers a warning while staying read-only
for case_name in timeline_effort translator_account cot_official translator_timeout title_model timeline_indented; do
  case "$case_name" in
    timeline_effort)
      cat > "$V04_CFG" <<'YAML'
- id: timeline-experimental
  config:
    reportReasoningEffort: low
YAML
      ;;
    translator_account)
      cat > "$V04_CFG" <<'YAML'
- id: translator
  config:
    provider: deepseek-account
YAML
      ;;
    cot_official)
      cat > "$V04_CFG" <<'YAML'
- id: cot-translation
  config:
    provider: "deepseek-official"
YAML
      ;;
    translator_timeout)
      cat > "$V04_CFG" <<'YAML'
- id: translator
  config:
    deepseekTimeoutMs: 5000
YAML
      ;;
    title_model)
      cat > "$V04_CFG" <<'YAML'
- id: session-title-llm
  config:
    model: deepseek-flash
YAML
      ;;
    timeline_indented)
      cat > "$V04_CFG" <<'YAML'
plugins:
  - id: timeline-experimental
    config:
      reportReasoningEffort: medium
  - id: other-plugin
    config:
      provider: deepseek-official
YAML
      ;;
  esac
  before_case_ck="$(cksum < "$V04_CFG")"
  case_out="$(dsh_warn_v04_migrations "0.4.0-alpha.1" "$V04_HOME")"
  grep -qF "$V04_CFG" <<< "$case_out" || fail "v0.4 aux warning missed case '$case_name': $case_out"
  [ "$before_case_ck" = "$(cksum < "$V04_CFG")" ] || fail "dsh_warn_v04_migrations modified $V04_CFG on case '$case_name'!"
done

# Non-target plugin after indented timeline item must not false-positive
cat > "$V04_CFG" <<'YAML'
plugins:
  - id: timeline-experimental
    config: {}
  - id: other-plugin
    config:
      reportReasoningEffort: low
      provider: deepseek-official
      model: foo
      deepseekTimeoutMs: 1000
YAML
[ -z "$(dsh_warn_v04_migrations "0.4.0-alpha.1" "$V04_HOME")" ] \
  || fail "false-positive v0.4 warning on plugin following timeline-experimental"
echo "OK: dsh_warn_v04_migrations (>= 0.4.0-alpha.1 read-only detector, zero false positives)"

# --- 9. Conditional shell PATH injection (dsh_ensure_path_in_rc) -------------
P_HOME="$TMP/path-home"
P_BIN="$P_HOME/.local/bin"
mkdir -p "$P_BIN"

# Even when BIN_DIR is already on PATH at install time, write the runtime guard
(
  export HOME="$P_HOME"
  export DSH_SHELL="/usr/bin/bash"
  export PATH="$P_BIN:/usr/bin:/bin"
  dsh_ensure_path_in_rc "$P_BIN"
  [ "${DSH_PATH_STATUS:-}" = "added" ] || fail "expected added status, got '${DSH_PATH_STATUS:-}'"
  [ "${DSH_PATH_RC_FILE:-}" = "$P_HOME/.bashrc" ] || fail "expected $P_HOME/.bashrc, got '${DSH_PATH_RC_FILE:-}'"
)
grep -qF '# dsh-termux' "$P_HOME/.bashrc" || fail ".bashrc missing # dsh-termux tag"
# shellcheck disable=SC2016
grep -qF 'case ":$PATH:" in' "$P_HOME/.bashrc" || fail ".bashrc missing POSIX case guard"
# shellcheck disable=SC2016
grep -qF '*":$HOME/.local/bin:"*)' "$P_HOME/.bashrc" || fail ".bashrc missing \$HOME/.local/bin pattern"

# Runtime evaluation in both bash and sh (absent, re-source, middle, prefix collision)
for sh_bin in bash sh; do
  sh_path="$(command -v "$sh_bin")"
  got_add="$(HOME="$P_HOME" PATH="/usr/bin:/bin" "$sh_path" -c '. "$HOME/.bashrc"; printf %s "$PATH"')"
  [ "$got_add" = "$P_BIN:/usr/bin:/bin" ] || fail "$sh_bin absent PATH -> '$got_add'"

  got_twice="$(HOME="$P_HOME" PATH="/usr/bin:/bin" "$sh_path" -c '. "$HOME/.bashrc"; . "$HOME/.bashrc"; printf %s "$PATH"')"
  [ "$got_twice" = "$P_BIN:/usr/bin:/bin" ] || fail "$sh_bin re-source duplicated PATH -> '$got_twice'"

  got_mid="$(HOME="$P_HOME" PATH="/usr/bin:$P_BIN:/bin" "$sh_path" -c '. "$HOME/.bashrc"; printf %s "$PATH"')"
  [ "$got_mid" = "/usr/bin:$P_BIN:/bin" ] || fail "$sh_bin middle PATH modified -> '$got_mid'"

  got_prefix="$(HOME="$P_HOME" PATH="/usr/bin:${P_BIN}2:/bin" "$sh_path" -c '. "$HOME/.bashrc"; printf %s "$PATH"')"
  [ "$got_prefix" = "$P_BIN:/usr/bin:${P_BIN}2:/bin" ] || fail "$sh_bin prefix collision -> '$got_prefix'"
done

# Idempotency on second call
before_rc_cksum="$(cksum < "$P_HOME/.bashrc")"
(
  export HOME="$P_HOME"
  export DSH_SHELL="/usr/bin/bash"
  dsh_ensure_path_in_rc "$P_BIN"
  [ "${DSH_PATH_STATUS:-}" = "exists" ] || fail "expected exists on second call, got '${DSH_PATH_STATUS:-}'"
)
after_rc_cksum="$(cksum < "$P_HOME/.bashrc")"
[ "$before_rc_cksum" = "$after_rc_cksum" ] || fail "second dsh_ensure_path_in_rc modified .bashrc"

# Changing bin_dir leaves existing # dsh-termux block untouched and reports mismatch
P_BIN_NEW="$P_HOME/.local/custom-bin"
mkdir -p "$P_BIN_NEW"
printf '# before-sentinel\n' > "$P_HOME/.bashrc.tmp"
cat "$P_HOME/.bashrc" >> "$P_HOME/.bashrc.tmp"
printf '# after-sentinel\n' >> "$P_HOME/.bashrc.tmp"
mv "$P_HOME/.bashrc.tmp" "$P_HOME/.bashrc"
mismatch_cksum="$(cksum < "$P_HOME/.bashrc")"
(
  export HOME="$P_HOME"
  export DSH_SHELL="/usr/bin/bash"
  mm_rc=0
  dsh_ensure_path_in_rc "$P_BIN_NEW" || mm_rc=$?
  [ "$mm_rc" = "1" ] || fail "expected rc=1 on bin_dir mismatch, got '$mm_rc'"
  [ "${DSH_PATH_STATUS:-}" = "mismatch" ] || fail "expected mismatch on bin_dir change, got '${DSH_PATH_STATUS:-}'"
)
[ "$mismatch_cksum" = "$(cksum < "$P_HOME/.bashrc")" ] || fail "mismatch unexpectedly modified .bashrc"

# Symlinked dotfiles RC: first append follows symlink; mismatch keeps symlink & target intact
P_SYM_HOME="$TMP/path-symlink-home"
P_DOTFILES="$TMP/path-dotfiles"
mkdir -p "$P_SYM_HOME" "$P_DOTFILES"
printf '# dotfiles-base\n' > "$P_DOTFILES/bashrc"
ln -s "$P_DOTFILES/bashrc" "$P_SYM_HOME/.bashrc"
(
  export HOME="$P_SYM_HOME"
  export DSH_SHELL="/usr/bin/bash"
  dsh_ensure_path_in_rc "$P_BIN"
  [ "${DSH_PATH_STATUS:-}" = "added" ] || fail "symlink RC expected added, got '${DSH_PATH_STATUS:-}'"
)
[ -L "$P_SYM_HOME/.bashrc" ] || fail "first dsh_ensure_path_in_rc broke RC symlink"
grep -qF '# dsh-termux' "$P_DOTFILES/bashrc" || fail "first dsh_ensure_path_in_rc did not write into symlink target"
sym_cksum="$(cksum < "$P_DOTFILES/bashrc")"
(
  export HOME="$P_SYM_HOME"
  export DSH_SHELL="/usr/bin/bash"
  mm_rc=0
  dsh_ensure_path_in_rc "$P_BIN_NEW" || mm_rc=$?
  [ "$mm_rc" = "1" ] || fail "symlink RC mismatch expected rc=1, got '$mm_rc'"
  [ "${DSH_PATH_STATUS:-}" = "mismatch" ] || fail "symlink RC expected mismatch, got '${DSH_PATH_STATUS:-}'"
)
[ -L "$P_SYM_HOME/.bashrc" ] || fail "mismatch dsh_ensure_path_in_rc broke RC symlink"
[ "$sym_cksum" = "$(cksum < "$P_DOTFILES/bashrc")" ] || fail "mismatch unexpectedly modified symlink target"

# validate_abs_path rejects whitespace and shell metacharacters
for bad_p in "rel/path" "/has space" '/has$var' '/has`cmd`' '/has"quote' '/has\slash'; do
  if validate_abs_path "$bad_p" >/dev/null 2>&1; then
    fail "validate_abs_path unexpectedly accepted '$bad_p'"
  fi
done

# Multi-shell detection: zsh (with ZDOTDIR), fish (with XDG_CONFIG_HOME), sh
P_ZDOT="$TMP/path-zdot"
P_XDG="$TMP/path-xdg"
mkdir -p "$P_ZDOT"
(
  export HOME="$P_HOME"
  export ZDOTDIR="$P_ZDOT"
  export DSH_SHELL="/usr/bin/zsh"
  dsh_ensure_path_in_rc "$P_BIN"
  [ "${DSH_PATH_STATUS:-}" = "added" ] || fail "zsh expected added"
  [ "${DSH_PATH_RC_FILE:-}" = "$P_ZDOT/.zshrc" ] || fail "zsh rc mismatch: ${DSH_PATH_RC_FILE:-}"
)
# shellcheck disable=SC2016
grep -qF 'case ":$PATH:" in' "$P_ZDOT/.zshrc" || fail ".zshrc missing POSIX case guard"

(
  export HOME="$P_HOME"
  export XDG_CONFIG_HOME="$P_XDG"
  export DSH_SHELL="/usr/bin/fish"
  dsh_ensure_path_in_rc "$P_BIN"
  [ "${DSH_PATH_STATUS:-}" = "added" ] || fail "fish expected added"
  [ "${DSH_PATH_RC_FILE:-}" = "$P_XDG/fish/config.fish" ] || fail "fish rc mismatch: ${DSH_PATH_RC_FILE:-}"
)
# shellcheck disable=SC2016
grep -qF 'if not contains -- "$HOME/.local/bin" $PATH' "$P_XDG/fish/config.fish" \
  || fail "config.fish missing contains guard"
fish_cksum="$(cksum < "$P_XDG/fish/config.fish")"
(
  export HOME="$P_HOME"
  export XDG_CONFIG_HOME="$P_XDG"
  export DSH_SHELL="/usr/bin/fish"
  mm_rc=0
  dsh_ensure_path_in_rc "$P_BIN_NEW" || mm_rc=$?
  [ "$mm_rc" = "1" ] || fail "fish expected rc=1 on bin_dir mismatch, got '$mm_rc'"
  [ "${DSH_PATH_STATUS:-}" = "mismatch" ] || fail "fish expected mismatch on bin_dir change, got '${DSH_PATH_STATUS:-}'"
)
[ "$fish_cksum" = "$(cksum < "$P_XDG/fish/config.fish")" ] || fail "fish mismatch unexpectedly modified config.fish"

(
  export HOME="$P_HOME"
  export DSH_SHELL="/bin/sh"
  dsh_ensure_path_in_rc "/opt/custom/bin"
  [ "${DSH_PATH_STATUS:-}" = "added" ] || fail "sh expected added"
  [ "${DSH_PATH_RC_FILE:-}" = "$P_HOME/.profile" ] || fail "sh rc mismatch: ${DSH_PATH_RC_FILE:-}"
)
grep -qF '*":/opt/custom/bin:"*)' "$P_HOME/.profile" || fail ".profile missing literal external bin path"
echo "OK: dsh_ensure_path_in_rc (runtime guard in bash/sh/zsh/fish, prefix-safe, idempotent)"

# --- 10. Isolated offline mock end-to-end test of packaging/install.sh -------
M_STAGE="$TMP/mock-stage"
M_TOOLS="$TMP/mock-tools"
M_GLIBC="$TMP/mock-glibc"
M_HOME="$TMP/mock-home"
M_HOME2="$TMP/mock-home-nomod"
M_PREFIX="$TMP/mock-prefix"
M_BIN="$M_HOME/.local/bin"
mkdir -p \
  "$M_STAGE/lib" "$M_STAGE/node/bin" "$M_STAGE/scripts" \
  "$M_STAGE/app/node_modules/@deepseek-ai/dsh/lib" \
  "$M_TOOLS" "$M_GLIBC/lib" "$M_HOME" "$M_HOME2"

cp "$REPO/lib/common.sh" "$M_STAGE/lib/common.sh"
printf '9.9.9-test\n' > "$M_STAGE/VERSION"
printf '#!/bin/sh\nexit 0\n' > "$M_STAGE/scripts/update.sh"
printf '{"version":"0.3.0-test"}\n' > "$M_STAGE/app/node_modules/@deepseek-ai/dsh/package.json"
printf '// mock dsh entry\n' > "$M_STAGE/app/node_modules/@deepseek-ai/dsh/lib/bin.js"
cat > "$M_STAGE/node/bin/node" <<'MOCKNODE'
#!/bin/sh
if [ "${1:-}" = "--version" ]; then
  echo "v24.99.0"
else
  echo "0.3.0-test"
fi
MOCKNODE
chmod +x "$M_STAGE/node/bin/node"

MOCK_LOADER="$M_GLIBC/lib/ld-linux-aarch64.so.1"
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

M_TAR="$TMP/mock-runtime.tar.gz"
tar -czf "$M_TAR" -C "$M_STAGE" lib node app scripts VERSION

# Pipe mode (< /dev/null, WITHOUT -y) + BIN_DIR already on PATH
PATH="$M_TOOLS:$M_BIN:$PATH" HOME="$M_HOME" TMPDIR="$TMP" DSH_SHELL="/usr/bin/bash" GLIBC_PREFIX="$M_GLIBC" \
  bash "$REPO/packaging/install.sh" -p "$M_TAR" --prefix "$M_PREFIX" --bin "$M_BIN" < /dev/null >/dev/null
[ -x "$M_PREFIX/bin/dsh" ] || fail "mock install did not create wrapper"
[ -L "$M_BIN/dsh" ] || fail "mock install did not create symlink"
[ -f "$M_HOME/.bashrc" ] || fail "mock install did not create .bashrc"
grep -qF '# dsh-termux' "$M_HOME/.bashrc" || fail "mock install .bashrc missing # dsh-termux"
# shellcheck disable=SC2016
grep -qF 'case ":$PATH:" in' "$M_HOME/.bashrc" || fail "mock install .bashrc missing conditional PATH guard"

# Re-run over existing install is idempotent (exactly one # dsh-termux block)
PATH="$M_TOOLS:$M_BIN:$PATH" HOME="$M_HOME" TMPDIR="$TMP" DSH_SHELL="/usr/bin/bash" GLIBC_PREFIX="$M_GLIBC" \
  bash "$REPO/packaging/install.sh" -p "$M_TAR" --prefix "$M_PREFIX" --bin "$M_BIN" < /dev/null >/dev/null
tag_count="$(grep -cF '# dsh-termux' "$M_HOME/.bashrc")"
[ "$tag_count" = "1" ] || fail "re-running install.sh duplicated # dsh-termux (count=$tag_count)"

# --no-modify-path skips RC modification completely
PATH="$M_TOOLS:$PATH" HOME="$M_HOME2" TMPDIR="$TMP" DSH_SHELL="/usr/bin/bash" GLIBC_PREFIX="$M_GLIBC" \
  bash "$REPO/packaging/install.sh" -p "$M_TAR" --prefix "$TMP/mock-prefix2" --bin "$M_HOME2/.local/bin" --no-modify-path < /dev/null >/dev/null
[ ! -e "$M_HOME2/.bashrc" ] || fail "--no-modify-path unexpectedly created .bashrc"

# Exported Termux $PREFIX must NOT be clobbered, and trailing slash on --prefix works
M_PREFIX_CANARY="$TMP/prefix-canary.txt"
M_STAGE_PFX="$TMP/mock-stage-pfx"
cp -R "$M_STAGE" "$M_STAGE_PFX"
cat > "$M_STAGE_PFX/node/bin/node" <<MOCKNODEPFX
#!/bin/sh
if [ "\${1:-}" = "--version" ]; then
  echo "v24.99.0"
else
  printf '%s' "\${PREFIX:-}" > "$M_PREFIX_CANARY"
  echo "0.3.0-test"
fi
MOCKNODEPFX
chmod +x "$M_STAGE_PFX/node/bin/node"
M_TAR_PFX="$TMP/mock-runtime-pfx.tar.gz"
tar -czf "$M_TAR_PFX" -C "$M_STAGE_PFX" lib node app scripts VERSION
PATH="$M_TOOLS:$PATH" PREFIX="/fake/termux/usr" HOME="$M_HOME2" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  bash "$REPO/packaging/install.sh" -y -p "$M_TAR_PFX" --prefix "$TMP/mock-prefix-slash/" --bin "$M_HOME2/.local/bin/" --no-modify-path < /dev/null >/dev/null
[ "$(cat "$M_PREFIX_CANARY")" = "/fake/termux/usr" ] \
  || fail "install.sh clobbered exported PREFIX (got '$(cat "$M_PREFIX_CANARY")')"

# Reject invalid --prefix and --bin paths
bad_path_cases=(
  "--prefix" "rel/dir"
  "--bin" "rel/bin"
  "--prefix" "/"
  "--prefix" "/bad space"
  "--prefix" '/bad$var'
  "--bin" '/bad"quote'
)
for (( i = 0; i < ${#bad_path_cases[@]}; i += 2 )); do
  opt_flag="${bad_path_cases[i]}"
  opt_val="${bad_path_cases[i + 1]}"
  bad_rc=0
  PATH="$M_TOOLS:$PATH" HOME="$M_HOME2" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
    bash "$REPO/packaging/install.sh" -y -p "$M_TAR" "$opt_flag" "$opt_val" --no-modify-path < /dev/null >/dev/null 2>&1 || bad_rc=$?
  [ "$bad_rc" = "2" ] || fail "install.sh $opt_flag $opt_val expected rc=2, got $bad_rc"
done

# Interactive decline MUST NOT source/execute lib/common.sh from tarball
M_SRC_CANARY="$TMP/tarball-sourced-canary"
M_STAGE_EVIL="$TMP/mock-stage-evil"
cp -R "$M_STAGE" "$M_STAGE_EVIL"
printf '\n: > "%s"\n' "$M_SRC_CANARY" >> "$M_STAGE_EVIL/lib/common.sh"
M_TAR_EVIL="$TMP/mock-runtime-evil.tar.gz"
tar -czf "$M_TAR_EVIL" -C "$M_STAGE_EVIL" lib node app scripts VERSION
python3 - "$REPO/packaging/install.sh" "$M_TAR_EVIL" "$TMP/mock-evil-dst" "$M_HOME2/.local/bin" "$M_TOOLS:$PATH" "$M_GLIBC" "$TMP" <<'PY' || fail "install.sh decline-before-source check failed"
import os, pty, select, subprocess, sys, time

inst, tar, dst, bdir, path_env, glibc, tmpdir = sys.argv[1:]
m, s = pty.openpty()
env = os.environ.copy()
env.update({"PATH": path_env, "GLIBC_PREFIX": glibc, "TMPDIR": tmpdir, "HOME": os.path.dirname(bdir)})
p = subprocess.Popen(["bash", inst, "-p", tar, "--prefix", dst, "--bin", bdir, "--no-modify-path"],
                     stdin=s, stdout=s, stderr=s, env=env)
os.close(s)
sent = False
buf = b""
deadline = time.time() + 15
while time.time() < deadline:
    r, _, _ = select.select([m], [], [], 0.2)
    if r:
        try:
            chunk = os.read(m, 4096)
        except OSError:
            break
        if not chunk:
            break
        buf += chunk
        if not sent and b"[Y/n]" in buf:
            os.write(m, b"n\n")
            sent = True
    if p.poll() is not None:
        break
os.close(m)
rc = p.wait(timeout=5)
assert sent, f"never saw confirmation prompt: {buf.decode('utf-8', 'replace')}"
assert rc != 0, f"expected non-zero exit on decline, got {rc}"
PY
[ ! -e "$M_SRC_CANARY" ] || fail "install.sh executed tarball lib/common.sh BEFORE user confirmed!"

# Pre-refactor backward compatibility: legacy tarball without ui_* / dsh_display_path / dsh_ensure_path_in_rc
M_STAGE_LEGACY="$TMP/mock-stage-legacy"
M_HOME_LEGACY="$TMP/mock-home-legacy"
M_PREFIX_LEGACY="$TMP/mock-prefix-legacy"
mkdir -p "$M_HOME_LEGACY"
cp -R "$M_STAGE" "$M_STAGE_LEGACY"
cat > "$M_STAGE_LEGACY/lib/common.sh" <<'LEGACYCOMMON'
# Minimal pre-refactor common.sh (no ui_*, no dsh_display_path, no dsh_ensure_path_in_rc)
ask_yes_no() { return 0; }
run_glibc_node() { local nb="$1"; shift; "$nb" "$@"; }
configure_glibc_node() { return 0; }
configure_glibc_app_binaries() { return 0; }
write_dsh_wrapper() {
  local wrapper="$1" node_bin="$2" dsh_bin="$3"
  mkdir -p "$(dirname "$wrapper")"
  cat > "$wrapper" <<EOF
#!/bin/sh
exec "$node_bin" --expose-internals "$dsh_bin" "\$@"
EOF
  chmod +x "$wrapper"
}
LEGACYCOMMON
M_TAR_LEGACY="$TMP/mock-runtime-legacy.tar.gz"
tar -czf "$M_TAR_LEGACY" -C "$M_STAGE_LEGACY" lib node app scripts VERSION
legacy_out="$(PATH="$M_TOOLS:$PATH" HOME="$M_HOME_LEGACY" TMPDIR="$TMP" DSH_SHELL="/usr/bin/bash" GLIBC_PREFIX="$M_GLIBC" \
  bash "$REPO/packaging/install.sh" -p "$M_TAR_LEGACY" --prefix "$M_PREFIX_LEGACY" --bin "$M_HOME_LEGACY/.local/bin" < /dev/null 2>&1)" \
  || fail "legacy tarball install failed: $legacy_out"
[ -x "$M_PREFIX_LEGACY/bin/dsh" ] || fail "legacy tarball install did not create wrapper"
[ -L "$M_HOME_LEGACY/.local/bin/dsh" ] || fail "legacy tarball install did not create symlink"
grep -qF '# dsh-termux' "$M_HOME_LEGACY/.bashrc" || fail "legacy tarball install missing # dsh-termux fallback"
grep -qF 'DeepSeek Harness' <<< "$legacy_out" || fail "legacy tarball install missing completion banner: $legacy_out"
echo "OK: packaging/install.sh offline mock E2E (pipe mode, conditional PATH, idempotent, --no-modify-path, legacy common.sh fallback)"

# --- 10b. scripts/wire-launcher.sh exits 0 under DSH_ASSUME_YES=1 -----------
WL_RT="$TMP/wl-rt"
WL_HOME="$TMP/wl-home"
WL_BIN="$WL_HOME/.local/bin"
mkdir -p \
  "$WL_RT/node/bin" "$WL_RT/scripts" \
  "$WL_RT/app/node_modules/@deepseek-ai/dsh/lib" \
  "$WL_HOME"
cat > "$WL_RT/node/bin/node" <<'WLNODE'
#!/bin/sh
echo "wire-launcher.sh unexpectedly invoked node: $*" >&2
exit 99
WLNODE
chmod +x "$WL_RT/node/bin/node"
printf '// mock dsh\n' > "$WL_RT/app/node_modules/@deepseek-ai/dsh/lib/bin.js"
printf '#!/bin/sh\nexit 0\n' > "$WL_RT/scripts/update.sh"

PATH="$M_TOOLS:$PATH" HOME="$WL_HOME" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_SHELL="/usr/bin/bash" DSH_RUNTIME_DIR="$WL_RT" DSH_BIN_DIR="$WL_BIN" \
  DSH_ASSUME_YES=1 bash "$REPO/scripts/wire-launcher.sh" < /dev/null >/dev/null
[ -x "$WL_RT/bin/dsh" ] || fail "wire-launcher.sh did not create wrapper"
[ -x "$WL_RT/bin/dsh-open" ] || fail "wire-launcher.sh did not create dsh-open"
[ -L "$WL_BIN/dsh" ] && [ "$(readlink "$WL_BIN/dsh")" = "$WL_RT/bin/dsh" ] \
  || fail "wire-launcher.sh symlink mismatch"
grep -qF '# dsh-termux' "$WL_HOME/.bashrc" || fail "wire-launcher.sh .bashrc missing # dsh-termux"
# shellcheck disable=SC2016
grep -qF 'case ":$PATH:" in' "$WL_HOME/.bashrc" || fail "wire-launcher.sh .bashrc missing conditional PATH guard"
echo "OK: scripts/wire-launcher.sh exits 0 under DSH_ASSUME_YES=1 without launching dsh web"

# --- 10c. scripts/staging.sh install -p / -r (tarball & mutual exclusion) ---
SP_PROD="$TMP/sp-prod-dsh"
SP_HOME="$TMP/sp-staging-dsh"
SP_RT="$TMP/sp-runtime"
SP_BIN="$TMP/sp-bin"
mkdir -p "$SP_PROD" "$SP_BIN"
printf 'secret: ok\n' > "$SP_PROD/.credentials.yaml"
printf 'prod-only: true\n' > "$SP_PROD/settings.yaml"
printf 'keep-prod-dsh-sentinel\n' > "$SP_BIN/dsh"

PATH="$M_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_PROD_HOME="$SP_PROD" DSH_STAGING_HOME="$SP_HOME" \
  DSH_STAGING_DIR="$SP_RT" DSH_BIN_DIR="$SP_BIN" \
  bash "$REPO/scripts/staging.sh" install -p "$M_TAR" -y >/dev/null
[ -x "$SP_RT/bin/dsh-staging" ] || fail "staging.sh install -p did not create wrapper"
grep -qF "export DSH_HOME=\"$SP_HOME\"" "$SP_RT/bin/dsh-staging" \
  || fail "staging.sh install -p wrapper does not hard-pin DSH_HOME"
[ -L "$SP_BIN/dsh-staging" ] && [ "$(readlink "$SP_BIN/dsh-staging")" = "$SP_RT/bin/dsh-staging" ] \
  || fail "staging.sh install -p symlink mismatch"
[ "$(cat "$SP_BIN/dsh")" = "keep-prod-dsh-sentinel" ] \
  || fail "staging.sh install -p touched production bin/dsh!"
[ -f "$SP_HOME/.credentials.yaml" ] && [ ! -L "$SP_HOME/.credentials.yaml" ] \
  || fail "staging.sh install -p must copy (not symlink) .credentials.yaml"
sp_mode="$(stat -c '%a' "$SP_HOME/.credentials.yaml" 2>/dev/null || stat -f '%Lp' "$SP_HOME/.credentials.yaml")"
[ "$sp_mode" = "600" ] || fail "staging.sh install -p .credentials.yaml mode should be 600, got $sp_mode"
[ ! -e "$SP_HOME/settings.yaml" ] || fail "staging.sh install -p must NOT copy settings.yaml"

for bad_args in "-p $M_TAR -t alpha" "-p $M_TAR -r v1" "-r v1 -v 0.3.0"; do
  sp_rc=0
  # shellcheck disable=SC2086
  bash "$REPO/scripts/staging.sh" install $bad_args >/dev/null 2>&1 || sp_rc=$?
  [ "$sp_rc" = "2" ] || fail "staging.sh install $bad_args expected rc=2, got $sp_rc"
done
echo "OK: scripts/staging.sh install -p / -r (isolated tarball install + mutual exclusion)"

# --- 10d. stage_from_source() filters foreign-platform tarballs -------------
SFS_TREE="$TMP/sfs-tree"
SFS_APP="$TMP/sfs-app"
mkdir -p "$SFS_TREE/dist/npm" "$SFS_TREE/dist/npm-vendor" "$SFS_APP" \
  "$SFS_TREE/pkg-univ/package" "$SFS_TREE/pkg-foreign/package"
printf '{"name":"@deepseek-ai/dsh-univ","version":"0.0.1"}\n' > "$SFS_TREE/pkg-univ/package/package.json"
printf '{"name":"@deepseek-ai/dsh-foreign","version":"0.0.1","os":["plan9"]}\n' > "$SFS_TREE/pkg-foreign/package/package.json"
tar -czf "$SFS_TREE/dist/npm/dsh-univ-0.0.1.tgz" -C "$SFS_TREE/pkg-univ" package
tar -czf "$SFS_TREE/dist/npm-vendor/dsh-foreign-0.0.1.tgz" -C "$SFS_TREE/pkg-foreign" package
printf '{"name":"consumer","version":"0.0.0"}\n' > "$SFS_APP/package.json"

(
  cd "$SFS_APP"
  # shellcheck disable=SC2034  # consumed inside eval'd stage_from_source
  NODE_BIN="$(command -v node)"
  SFS_FN="$(sed -n '/^stage_from_source() {/,/^}/p' "$REPO/packaging/build-runtime.sh")"
  eval "$SFS_FN"
  stage_from_source "$SFS_TREE" >/dev/null
)
python3 - "$SFS_APP/package.json" <<'PY' || fail "stage_from_source platform filter check failed"
import json, sys
pkg = json.load(open(sys.argv[1]))
deps = pkg.get("dependencies", {})
opt = pkg.get("optionalDependencies", {})
assert "@deepseek-ai/dsh-univ" in deps, f"universal pkg missing from dependencies: {pkg}"
assert "@deepseek-ai/dsh-univ" not in opt, f"universal pkg leaked into optionalDependencies: {pkg}"
assert "@deepseek-ai/dsh-foreign" in opt, f"foreign pkg missing from optionalDependencies: {pkg}"
assert "@deepseek-ai/dsh-foreign" not in deps, f"foreign pkg leaked into dependencies: {pkg}"
PY
echo "OK: stage_from_source() routes foreign-platform tarballs to optionalDependencies"

# --- 11. scripts/update.sh offline mock E2E (check, patches, floor guard) ----
U_RT="$TMP/upd-rt"
U_FROM="$TMP/upd-from"
U_TOOLS="$TMP/upd-tools"
U_BIN="$TMP/upd-bin"
mkdir -p \
  "$U_RT/lib" "$U_RT/scripts" "$U_RT/patches" "$U_RT/node/bin" \
  "$U_RT/node/lib/node_modules/npm/bin" \
  "$U_RT/app/node_modules/@deepseek-ai/dsh/lib" \
  "$U_RT/app/node_modules/@deepseek-ai/dsh-mock/lib" \
  "$U_FROM/lib" "$U_FROM/scripts" "$U_FROM/patches" "$U_TOOLS" "$U_BIN"

printf 'const x = 1;\n' > "$U_RT/app/node_modules/@deepseek-ai/dsh-mock/lib/index.js"
printf '// mock dsh\n' > "$U_RT/app/node_modules/@deepseek-ai/dsh/lib/bin.js"
: > "$U_RT/node/lib/node_modules/npm/bin/npm-cli.js"

cp "$REPO/patches/apply.mjs" "$U_FROM/patches/apply.mjs"
cp "$REPO/patches/compat-v2.patch" "$U_FROM/patches/compat-v2.patch"
cat > "$U_FROM/patches/rules.mjs" <<'MRULES'
export const PATCH_RULES = [
  {
    id: "mock-fix",
    required: true,
    targets: [{ rel: "dsh-mock/lib/index.js", marker: "dsh-mock-marker" }],
    apply(src) {
      if (!src.includes("const x = 1;")) throw new Error("mock anchor missing");
      return src.replace("const x = 1;", "const x = 1; // dsh-mock-marker");
    },
  },
];
export const GLOBAL_INVARIANTS = [];
MRULES

cp "$REPO/lib/common.sh" "$U_FROM/lib/common.sh"
cp "$REPO/lib/patches.sh" "$U_FROM/lib/patches.sh"
cp "$REPO/scripts/update.sh" "$U_FROM/scripts/update.sh"
printf '9.9.9-test\n' > "$U_FROM/VERSION"
cp "$REPO/NODE_VERSION" "$U_FROM/NODE_VERSION"

cp "$U_FROM/lib/common.sh" "$U_FROM/lib/patches.sh" "$U_RT/lib/"
cp "$U_FROM/scripts/update.sh" "$U_RT/scripts/"
cp "$U_FROM/patches/apply.mjs" "$U_FROM/patches/rules.mjs" "$U_FROM/patches/compat-v2.patch" "$U_RT/patches/"
cp "$U_FROM/VERSION" "$U_RT/VERSION"
cp "$U_FROM/NODE_VERSION" "$U_RT/NODE_VERSION"
export DSH_PATCH_NODE
DSH_PATCH_NODE="$(command -v node)"

cat > "$U_RT/node/bin/node" <<'UNODE'
#!/bin/sh
if [ "${1:-}" = "--version" ]; then
  echo "v24.23.0"
elif [ "${1:-}" = "--expose-internals" ]; then
  echo "0.3.0-test"
elif [ "${1:-}" = "-e" ]; then
  if [ "$#" -ge 4 ]; then
    python3 -c 'import json,sys; d=json.loads(sys.argv[1]); v=d.get(sys.argv[2]); print(v) if isinstance(v,str) else None' "$3" "$4"
  else
    python3 -c 'import json,sys; d=json.loads(sys.argv[1]); [print(f"{k}\t{v}") for k,v in d.items()]' "$3"
  fi
elif [ "${2:-}" = "view" ]; then
  printf '{"latest":"0.3.0-test","next":"0.3.0-rc.3"}\n'
fi
UNODE
chmod +x "$U_RT/node/bin/node"

cat > "$U_TOOLS/curl" <<'UCURL'
#!/bin/sh
printf 'https://github.com/ErEbusE/dsh-termux/releases/tag/v9.9.9-test'
UCURL
chmod +x "$U_TOOLS/curl"
cp "$M_TOOLS/patchelf" "$U_TOOLS/patchelf"
cp "$M_TOOLS/uname" "$U_TOOLS/uname"

# 11a. update.sh check (read-only status panel)
u_check_out="$(PATH="$U_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$U_RT" DSH_BIN_DIR="$U_BIN" \
  bash "$U_RT/scripts/update.sh" check)"
grep -qF 'v9.9.9-test' <<< "$u_check_out" || fail "update.sh check missing v9.9.9-test: $u_check_out"
grep -qF 'up to date' <<< "$u_check_out" || fail "update.sh check missing up to date: $u_check_out"
grep -qF "$DSH_NODE_VERSION_REQ" <<< "$u_check_out" || fail "update.sh check missing Node requirement ($DSH_NODE_VERSION_REQ): $u_check_out"
grep -qF '0.3.0-test' <<< "$u_check_out" || fail "update.sh check missing 0.3.0-test: $u_check_out"
grep -qF '(installed)' <<< "$u_check_out" || fail "update.sh check missing (installed) badge: $u_check_out"

# 11b. update.sh patches --from (unchanged -> already current)
u_same_out="$(PATH="$U_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$U_RT" DSH_BIN_DIR="$U_BIN" \
  bash "$U_RT/scripts/update.sh" patches --from "$U_FROM")"
grep -qF 'already current' <<< "$u_same_out" || fail "update.sh patches should report already current: $u_same_out"

# 11c. update.sh patches --from (bumped VERSION -> applies patch & verifies marker)
printf '9.9.10-test\n' > "$U_FROM/VERSION"
u_bump_out="$(PATH="$U_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$U_RT" DSH_BIN_DIR="$U_BIN" \
  bash "$U_RT/scripts/update.sh" patches --from "$U_FROM")"
grep -qF 'applied 1, skipped 0 (1 markers verified)' <<< "$u_bump_out" \
  || fail "update.sh patches missing compact summary: $u_bump_out"
grep -qF 'dsh-mock-marker' "$U_RT/app/node_modules/@deepseek-ai/dsh-mock/lib/index.js" \
  || fail "update.sh patches did not apply mock-fix.patch"
[ "$(tr -d '[:space:]' < "$U_RT/VERSION")" = "9.9.10-test" ] || fail "update.sh patches did not update VERSION"

# 11d. update.sh -v 0.1.0 -y (refused by support floor guard)
u_floor_rc=0
u_floor_err="$(PATH="$U_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$U_RT" DSH_BIN_DIR="$U_BIN" DSH_UPDATER_REFRESHED=1 \
  bash "$U_RT/scripts/update.sh" -v 0.1.0 -y 2>&1 >/dev/null)" || u_floor_rc=$?
[ "$u_floor_rc" -ne 0 ] || fail "update.sh -v 0.1.0 -y unexpectedly succeeded"
grep -qF "$DSH_NPM_SUPPORT_FLOOR" <<< "$u_floor_err" \
  || fail "update.sh floor refusal did not name floor ($DSH_NPM_SUPPORT_FLOOR): $u_floor_err"

# 11e. DSH_SKIP_LAUNCHER_REWRITE=1 preserves production bin/dsh untouched
rm -f "$U_BIN/dsh"
printf 'keep-prod-dsh-sentinel\n' > "$U_BIN/dsh"
u_keep_out="$(PATH="$U_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$U_RT" DSH_BIN_DIR="$U_BIN" \
  DSH_SKIP_LAUNCHER_REWRITE=1 DSH_CMD_NAME="dsh-staging" \
  bash "$U_RT/scripts/update.sh" patches --from "$U_FROM" --force)"
grep -qF 'preserved (dsh-staging)' <<< "$u_keep_out" \
  || fail "DSH_SKIP_LAUNCHER_REWRITE=1 missing preserved notice: $u_keep_out"
grep -qF 'keep-prod-dsh-sentinel' "$U_BIN/dsh" \
  || fail "DSH_SKIP_LAUNCHER_REWRITE=1 overwrote $U_BIN/dsh!"

# 11f. TTY styled help output for update.sh (-h / help) and install.sh (-h)
python3 - "$REPO/scripts/update.sh" "$REPO/packaging/install.sh" <<'PY' || fail "TTY styled help check failed"
import fcntl, os, pty, re, struct, subprocess, sys, termios

upd, inst = sys.argv[1], sys.argv[2]
ansi_re = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]")

def run_tty(cmd, cols=80):
    m, s = pty.openpty()
    fcntl.ioctl(m, termios.TIOCSWINSZ, struct.pack("HHHH", 40, cols, 0, 0))
    env = os.environ.copy()
    env.update({"TERM": "xterm-256color", "COLORTERM": "truecolor", "COLUMNS": str(cols)})
    env.pop("NO_COLOR", None)
    p = subprocess.Popen(cmd, stdin=s, stdout=s, stderr=s, env=env)
    os.close(s)
    buf = []
    while True:
        try:
            d = os.read(m, 4096)
            if not d:
                break
            buf.append(d)
        except OSError:
            break
    os.close(m)
    rc = p.wait()
    raw = b"".join(buf).decode("utf-8", errors="replace")
    return rc, raw, ansi_re.sub("", raw)

for cols in (40, 52, 80, 100):
    rc, raw, plain = run_tty(["bash", upd, "-h"], cols=cols)
    assert rc == 0, f"update.sh -h cols={cols} rc={rc}"
    assert "\x1b[38;2;" in raw, f"update.sh -h cols={cols} missing TrueColor ANSI"
    assert "Updater Help" in plain, f"update.sh -h cols={cols} missing Updater Help header"
    assert "\n# " not in plain, f"update.sh -h cols={cols} leaked raw comment prefix"
    for tok in ("node", "patches", "check", "--tag", "--version", "--from", "--force"):
        assert tok in plain, f"update.sh -h cols={cols} missing {tok}"
    for line in plain.splitlines():
        if "https://" in line:
            continue
        assert len(line) <= cols, f"update.sh -h cols={cols} overflow ({len(line)} > {cols}): {line!r}"

rc, raw, plain = run_tty(["bash", upd, "help"], cols=48)
assert rc == 0, f"update.sh help rc={rc}"
assert "\x1b[38;2;" in raw, "update.sh help missing TrueColor ANSI"
assert "Updater Help" in plain, "update.sh help missing Updater Help header"
assert "\n# " not in plain, "update.sh help leaked raw comment prefix"
for tok in ("node", "patches", "check", "--tag", "--version", "--from", "--force"):
    assert tok in plain, f"update.sh help missing {tok}"
for line in plain.splitlines():
    if "https://" in line:
        continue
    assert len(line) <= 48, f"update.sh help cols=48 overflow ({len(line)} > 48): {line!r}"

for cols in (42, 80):
    rc, raw, plain = run_tty(["bash", inst, "-h"], cols=cols)
    assert rc == 0, f"install.sh -h cols={cols} rc={rc}"
    assert "\x1b[38;2;" in raw, f"install.sh -h cols={cols} missing TrueColor ANSI"
    assert "Installer Help" in plain, f"install.sh -h cols={cols} missing Installer Help header"
    assert "--no-modify-path" in plain, f"install.sh -h cols={cols} missing --no-modify-path"
    for line in plain.splitlines():
        if "https://" in line or "curl -fsSL" in line or "bash install.sh -p " in line:
            continue
        assert len(line) <= cols, f"install.sh -h cols={cols} overflow ({len(line)} > {cols}): {line!r}"

# Styled CLI errors: unknown flags exit 1 with aligned ✕ + ╰ hint
rc, raw, plain = run_tty(["bash", upd, "--unknown-flag"])
assert rc == 1, f"update.sh --unknown-flag expected rc=1, got {rc}"
assert "\x1b[38;2;250;66;62m" in raw, "update.sh error missing TrueColor red"
assert "unknown option" in plain and "update -h" in plain, f"update.sh error text: {plain}"

rc, raw, plain = run_tty(["bash", inst, "--unknown-flag"])
assert rc == 1, f"install.sh --unknown-flag expected rc=1, got {rc}"
assert "\x1b[38;2;250;66;62m" in raw, "install.sh error missing TrueColor red"
assert "unknown option" in plain and "install.sh -h" in plain, f"install.sh error text: {plain}"
PY

# Styled floor refusal in PTY renders TrueColor red ✕ + │ rail
python3 - "$U_RT/scripts/update.sh" "$U_RT" "$U_BIN" "$U_TOOLS:$PATH" "$M_GLIBC" "$TMP" "$DSH_NPM_SUPPORT_FLOOR" <<'PY' || fail "PTY floor refusal check failed"
import os, pty, re, subprocess, sys

upd, rt, bdir, path_env, glibc, tmpdir, floor = sys.argv[1:]
ansi_re = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]")
m, s = pty.openpty()
env = os.environ.copy()
env.update({
    "PATH": path_env, "GLIBC_PREFIX": glibc, "TMPDIR": tmpdir,
    "DSH_RUNTIME_DIR": rt, "DSH_BIN_DIR": bdir, "DSH_UPDATER_REFRESHED": "1",
    "TERM": "xterm-256color", "COLORTERM": "truecolor", "COLUMNS": "80",
})
env.pop("NO_COLOR", None)
p = subprocess.Popen(["bash", upd, "-v", "0.1.0", "-y"], stdin=s, stdout=s, stderr=s, env=env)
os.close(s)
buf = []
while True:
    try:
        d = os.read(m, 4096)
        if not d: break
        buf.append(d)
    except OSError:
        break
os.close(m)
rc = p.wait()
raw = b"".join(buf).decode("utf-8", errors="replace")
plain = ansi_re.sub("", raw)
assert rc != 0, "expected floor refusal non-zero exit"
assert "\x1b[38;2;250;66;62m" in raw, "floor refusal missing TrueColor red"
assert "✕" in plain and "│" in plain and floor in plain, f"unexpected floor refusal output: {plain}"
PY

# 11g. Vulnerable Node.js v26.15.0 + `update node` (offline --from, SHA-256, auto-upgrade)
U_RT_VULN="$TMP/upd-rt-vuln"
cp -R "$U_RT" "$U_RT_VULN"
sed -i 's/echo "v24.23.0"/echo "v26.15.0"/' "$U_RT_VULN/node/bin/node"
chmod +x "$U_RT_VULN/node/bin/node"

u_vuln_check="$(PATH="$U_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$U_RT_VULN" DSH_BIN_DIR="$U_BIN" \
  bash "$U_RT_VULN/scripts/update.sh" check)"
grep -qF 'v26.15.0' <<< "$u_vuln_check" || fail "update.sh check missing v26.15.0: $u_vuln_check"
grep -qF 'unsupported' <<< "$u_vuln_check" || fail "update.sh check missing unsupported badge: $u_vuln_check"
grep -qF "$DSH_NODE_VERSION_REQ" <<< "$u_vuln_check" || fail "update.sh check missing Node requirement: $u_vuln_check"

python3 - "$U_RT_VULN/scripts/update.sh" "$U_RT_VULN" "$U_BIN" "$U_TOOLS:$PATH" "$M_GLIBC" "$TMP" "$DSH_NODE_VERSION_REQ" <<'PY' || fail "PTY vulnerable Node check failed"
import os, pty, re, subprocess, sys

upd, rt, bdir, path_env, glibc, tmpdir, req = sys.argv[1:]
ansi_re = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]")
m, s = pty.openpty()
env = os.environ.copy()
env.update({
    "PATH": path_env, "GLIBC_PREFIX": glibc, "TMPDIR": tmpdir,
    "DSH_RUNTIME_DIR": rt, "DSH_BIN_DIR": bdir,
    "TERM": "xterm-256color", "COLORTERM": "truecolor", "COLUMNS": "80",
})
env.pop("NO_COLOR", None)
p = subprocess.Popen(["bash", upd, "check"], stdin=s, stdout=s, stderr=s, env=env)
os.close(s)
buf = []
while True:
    try:
        d = os.read(m, 4096)
        if not d: break
        buf.append(d)
    except OSError:
        break
os.close(m)
rc = p.wait()
raw = b"".join(buf).decode("utf-8", errors="replace")
plain = ansi_re.sub("", raw)
assert rc == 0, f"update.sh check rc={rc}"
assert "\x1b[38;2;250;66;62m" in raw, "update.sh check missing TrueColor red for vulnerable Node"
assert "✕" in plain and "v26.15.0" in plain and "unsupported" in plain and req in plain, f"unexpected output: {plain}"
PY

# Interactive decline on vulnerable Node exits non-zero and leaves Node untouched
u_decl_rc=0
u_decl_err="$(printf 'n\n' | PATH="$U_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$U_RT_VULN" DSH_BIN_DIR="$U_BIN" DSH_UPDATER_REFRESHED=1 \
  bash "$U_RT_VULN/scripts/update.sh" 2>&1 >/dev/null)" || u_decl_rc=$?
[ "$u_decl_rc" -ne 0 ] || fail "update.sh unexpectedly proceeded after declining Node upgrade"
grep -qF "$DSH_NODE_VERSION_REQ" <<< "$u_decl_err" || fail "update.sh decline missing requirement: $u_decl_err"

# `update node -v 26.15.0 -y` refused upfront before download
u_node_bad_rc=0
u_node_bad_err="$(PATH="$U_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$U_RT_VULN" DSH_BIN_DIR="$U_BIN" DSH_UPDATER_REFRESHED=1 \
  bash "$U_RT_VULN/scripts/update.sh" node -v 26.15.0 -y 2>&1 >/dev/null)" || u_node_bad_rc=$?
[ "$u_node_bad_rc" -ne 0 ] || fail "update.sh node -v 26.15.0 unexpectedly succeeded"
grep -qF "$DSH_NODE_VERSION_REQ" <<< "$u_node_bad_err" || fail "update.sh node refusal missing requirement: $u_node_bad_err"

# Build mock Node .tar.xz archives (vulnerable 26.15.0, valid 26.15.1, valid 24.23.0)
make_mock_node_tarball() {
  local ver="$1" out="$2"
  local stage="$TMP/mock-node-stage-$ver"
  rm -rf "$stage"
  mkdir -p "$stage/node-v${ver}-linux-arm64/bin" "$stage/node-v${ver}-linux-arm64/lib/node_modules/npm/bin"
  : > "$stage/node-v${ver}-linux-arm64/lib/node_modules/npm/bin/npm-cli.js"
  cat > "$stage/node-v${ver}-linux-arm64/bin/node" <<MNODE
#!/bin/sh
if [ "\${1:-}" = "--version" ]; then
  echo "v${ver}"
elif [ "\${1:-}" = "--expose-internals" ]; then
  echo "0.3.0-test"
elif [ "\${1:-}" = "-e" ]; then
  if [ "\${2:-}" = "process.exit(0)" ]; then
    exit 0
  elif [ "\$#" -ge 4 ]; then
    python3 -c 'import json,sys; d=json.loads(sys.argv[1]); v=d.get(sys.argv[2]); print(v) if isinstance(v,str) else None' "\$3" "\$4"
  else
    python3 -c 'import json,sys; d=json.loads(sys.argv[1]); [print(f"{k}\t{v}") for k,v in d.items()]' "\$3"
  fi
elif [ "\${2:-}" = "view" ]; then
  printf '{"latest":"0.3.0-test","next":"0.3.0-rc.3"}\n'
fi
MNODE
  chmod +x "$stage/node-v${ver}-linux-arm64/bin/node"
  tar -cJf "$out" -C "$stage" "node-v${ver}-linux-arm64"
}

MOCK_NODE_VULN_TAR="$TMP/node-v26.15.0-linux-arm64.tar.xz"
MOCK_NODE_26_TAR="$TMP/node-v26.15.1-linux-arm64.tar.xz"
MOCK_NODE_24_TAR="$TMP/node-v${NODE_PIN}-linux-arm64.tar.xz"
make_mock_node_tarball "26.15.0" "$MOCK_NODE_VULN_TAR"
make_mock_node_tarball "26.15.1" "$MOCK_NODE_26_TAR"
make_mock_node_tarball "$NODE_PIN" "$MOCK_NODE_24_TAR"

# Offline `--from` with vulnerable 26.15.0 tarball must fail and preserve existing v24.23.0
u_from_bad_rc=0
PATH="$U_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$U_RT" DSH_BIN_DIR="$U_BIN" \
  bash "$U_RT/scripts/update.sh" node --from "$MOCK_NODE_VULN_TAR" -y >/dev/null 2>&1 || u_from_bad_rc=$?
[ "$u_from_bad_rc" -ne 0 ] || fail "update.sh node --from vulnerable tarball unexpectedly succeeded"
[ "$("$U_RT/node/bin/node" --version)" = "v24.23.0" ] || fail "failed --from modified existing Node binary"

# Offline `--from` with valid 26.15.1 tarball succeeds and replaces Node
PATH="$U_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$U_RT_VULN" DSH_BIN_DIR="$U_BIN" \
  bash "$U_RT_VULN/scripts/update.sh" node --from "$MOCK_NODE_26_TAR" -y >/dev/null
[ "$("$U_RT_VULN/node/bin/node" --version)" = "v26.15.1" ] || fail "update.sh node --from did not install v26.15.1"

# Online mirror + SHA-256 verification (mismatch preserves existing; valid auto-upgrades in `update -y`)
MOCK_MIRROR="$TMP/mock-node-mirror"
mkdir -p "$MOCK_MIRROR/v${NODE_PIN}"
cp "$MOCK_NODE_24_TAR" "$MOCK_MIRROR/v${NODE_PIN}/node-v${NODE_PIN}-linux-arm64.tar.xz"
printf '%064d  node-v%s-linux-arm64.tar.xz\n' 0 "$NODE_PIN" > "$MOCK_MIRROR/v${NODE_PIN}/SHASUMS256.txt"

cat > "$U_TOOLS/curl" <<MCURL
#!/bin/sh
out=""
url=""
while [ \$# -gt 0 ]; do
  case "\$1" in
    -o) out="\$2"; shift ;;
    http://*|https://*) url="\$1" ;;
  esac
  shift
done
case "\$url" in
  https://mock-mirror.test/*)
    rel="\${url#https://mock-mirror.test/}"
    if [ -n "\$out" ]; then
      cp "$MOCK_MIRROR/\$rel" "\$out"
    else
      cat "$MOCK_MIRROR/\$rel"
    fi
    ;;
  *)
    printf 'https://github.com/ErEbusE/dsh-termux/releases/tag/v9.9.9-test'
    ;;
esac
MCURL
chmod +x "$U_TOOLS/curl"

u_sha_rc=0
PATH="$U_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$U_RT_VULN" DSH_BIN_DIR="$U_BIN" DSH_UPDATER_REFRESHED=1 \
  DSH_NODE_MIRROR="https://mock-mirror.test" \
  bash "$U_RT_VULN/scripts/update.sh" node -v "$NODE_PIN" -y >/dev/null 2>&1 || u_sha_rc=$?
[ "$u_sha_rc" -ne 0 ] || fail "update.sh node accepted bad SHA-256 checksum"
[ "$("$U_RT_VULN/node/bin/node" --version)" = "v26.15.1" ] || fail "bad SHA-256 modified existing Node binary"

# Write valid SHA-256, reset U_RT_VULN back to vulnerable v26.15.0, and verify `update -v 0.1.0 -y` auto-upgrades Node first
good_sha="$(sha256sum "$MOCK_MIRROR/v${NODE_PIN}/node-v${NODE_PIN}-linux-arm64.tar.xz" | awk '{print $1}')"
printf '%s  node-v%s-linux-arm64.tar.xz\n' "$good_sha" "$NODE_PIN" > "$MOCK_MIRROR/v${NODE_PIN}/SHASUMS256.txt"
sed -i 's/echo "v26.15.1"/echo "v26.15.0"/' "$U_RT_VULN/node/bin/node"
chmod +x "$U_RT_VULN/node/bin/node"

u_auto_rc=0
u_auto_err="$(PATH="$U_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$U_RT_VULN" DSH_BIN_DIR="$U_BIN" DSH_UPDATER_REFRESHED=1 \
  DSH_NODE_MIRROR="https://mock-mirror.test" \
  bash "$U_RT_VULN/scripts/update.sh" -v 0.1.0 -y 2>&1 >/dev/null)" || u_auto_rc=$?
[ "$u_auto_rc" -ne 0 ] || fail "update.sh -v 0.1.0 -y should stop at dsh floor after upgrading Node"
[ "$("$U_RT_VULN/node/bin/node" --version)" = "v${NODE_PIN}" ] || fail "update.sh -y did not auto-upgrade vulnerable Node to v${NODE_PIN}"
grep -qF "$DSH_NPM_SUPPORT_FLOOR" <<< "$u_auto_err" || fail "update.sh did not proceed to dsh floor check after Node upgrade: $u_auto_err"

# Already-current `update node -v $NODE_PIN -y` skips cleanly
u_node_same="$(PATH="$U_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$U_RT_VULN" DSH_BIN_DIR="$U_BIN" DSH_UPDATER_REFRESHED=1 \
  bash "$U_RT_VULN/scripts/update.sh" node -v "$NODE_PIN" -y)"
grep -qF "already v${NODE_PIN}" <<< "$u_node_same" || fail "update.sh node should report already v${NODE_PIN}: $u_node_same"

# 11g. Atomic machinery install helpers (new inode, +x preservation, dir swap & rollback)
AT_DIR="$TMP/atomic-test"
mkdir -p "$AT_DIR/src" "$AT_DIR/dst" "$AT_DIR/src-dir" "$AT_DIR/dst-dir"
printf '#!/bin/sh\necho old\n' > "$AT_DIR/dst/tool.sh"
chmod +x "$AT_DIR/dst/tool.sh"
printf '#!/bin/sh\necho new\n' > "$AT_DIR/src/tool.sh"
chmod +x "$AT_DIR/src/tool.sh"
printf 'plain-new\n' > "$AT_DIR/src/plain.txt"
chmod -x "$AT_DIR/src/plain.txt"

at_old_ino="$(python3 -c 'import os,sys; print(os.stat(sys.argv[1]).st_ino)' "$AT_DIR/dst/tool.sh")"
exec 7< "$AT_DIR/dst/tool.sh"
dsh_atomic_install_file "$AT_DIR/src/tool.sh" "$AT_DIR/dst/tool.sh"
at_new_ino="$(python3 -c 'import os,sys; print(os.stat(sys.argv[1]).st_ino)' "$AT_DIR/dst/tool.sh")"
at_fd_content="$(cat <&7)"
exec 7<&-
[ "$at_old_ino" != "$at_new_ino" ] || fail "dsh_atomic_install_file reused the same inode ($at_old_ino)"
[ -x "$AT_DIR/dst/tool.sh" ] || fail "dsh_atomic_install_file stripped +x from executable file"
grep -qF 'echo old' <<< "$at_fd_content" || fail "open FD did not read old unlinked inode cleanly: $at_fd_content"
grep -qF 'echo new' "$AT_DIR/dst/tool.sh" || fail "dsh_atomic_install_file did not write new content"

dsh_atomic_install_file "$AT_DIR/src/plain.txt" "$AT_DIR/dst/plain.txt"
[ ! -x "$AT_DIR/dst/plain.txt" ] || fail "dsh_atomic_install_file made plain file executable"
[ -z "$(find "$AT_DIR/dst" -maxdepth 1 -name '.dsh-install.*')" ] \
  || fail "dsh_atomic_install_file left temp staging artifacts behind"

printf 'old-only\n' > "$AT_DIR/dst-dir/old.txt"
printf 'new-only\n' > "$AT_DIR/src-dir/new.txt"
dsh_atomic_install_dir "$AT_DIR/src-dir" "$AT_DIR/dst-dir"
[ ! -e "$AT_DIR/dst-dir/old.txt" ] || fail "dsh_atomic_install_dir kept stale file from old dir"
[ -f "$AT_DIR/dst-dir/new.txt" ] || fail "dsh_atomic_install_dir missing new file"
[ -z "$(find "$AT_DIR" -maxdepth 1 -name '.dst-dir.stage.*')" ] \
  || fail "dsh_atomic_install_dir left temp staging dir behind"

at_bad_rc=0
dsh_atomic_install_dir "$AT_DIR/does-not-exist" "$AT_DIR/dst-dir" 2>/dev/null || at_bad_rc=$?
[ "$at_bad_rc" -ne 0 ] || fail "dsh_atomic_install_dir succeeded on nonexistent source"
[ -f "$AT_DIR/dst-dir/new.txt" ] || fail "dsh_atomic_install_dir damaged existing dir on failed swap"

# 11h. Self-overwrite growth regression test (update.sh patches --from with larger update.sh)
U_GROW_RT="$TMP/u-grow-rt"
U_GROW_FROM="$TMP/u-grow-from"
cp -R "$U_RT" "$U_GROW_RT"
cp -R "$U_FROM" "$U_GROW_FROM"
cat >> "$U_GROW_FROM/scripts/update.sh" <<'GROWPAD'

# Trailing helper that grows update.sh well past the previous EOF offset and
# places an unbalanced-if-sliced `)"` token right after the old EOF boundary.
_dsh_growth_regression_dummy() {
  local s=""
  s="$(printf '%s\n' \
    "https://example.invalid/pad" 2>/dev/null \
      | tr -d '[:space:]' || true)"
  printf '%s' "$s"
}
GROWPAD
python3 - "$U_GROW_FROM/scripts/update.sh" <<'PY'
import sys
with open(sys.argv[1], "a", encoding="utf-8") as f:
    for i in range(120):
        f.write(f"# growth-regression-padding-line-{i:03d} " + ("x" * 60) + "\n")
PY
bash -n "$U_GROW_FROM/scripts/update.sh" || fail "generated larger update.sh is not valid bash"
printf '9.9.11-test\n' > "$U_GROW_FROM/VERSION"

grow_old_ino="$(python3 -c 'import os,sys; print(os.stat(sys.argv[1]).st_ino)' "$U_GROW_RT/scripts/update.sh")"
grow_rc=0
PATH="$U_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$U_GROW_RT" DSH_BIN_DIR="$U_BIN" \
  bash "$U_GROW_RT/scripts/update.sh" patches --from "$U_GROW_FROM" \
  >"$TMP/grow.out" 2>"$TMP/grow.err" || grow_rc=$?
[ "$grow_rc" = "0" ] || fail "self-growing update.sh patches exited $grow_rc: $(cat "$TMP/grow.err")"
[ ! -s "$TMP/grow.err" ] || fail "self-growing update.sh patches emitted stderr: $(cat "$TMP/grow.err")"
grow_new_ino="$(python3 -c 'import os,sys; print(os.stat(sys.argv[1]).st_ino)' "$U_GROW_RT/scripts/update.sh")"
[ "$grow_old_ino" != "$grow_new_ino" ] || fail "update.sh patches did not replace scripts/update.sh with a new inode"
cmp -s "$U_GROW_FROM/scripts/update.sh" "$U_GROW_RT/scripts/update.sh" \
  || fail "installed update.sh does not match staged larger update.sh"
[ -x "$U_GROW_RT/scripts/update.sh" ] || fail "installed update.sh lost +x permission"
[ -z "$(find "$U_GROW_RT" -maxdepth 2 \( -name '.dsh-install.*' -o -name '.patches.stage.*' \))" ] \
  || fail "update.sh patches left atomic staging artifacts under $U_GROW_RT"

# 11i. TTY common.sh reload regression test (rewrite_launcher picks up refreshed wrapper template)
python3 - "$U_GROW_FROM/lib/common.sh" <<'PY'
import sys
p = sys.argv[1]
txt = open(p, "r", encoding="utf-8").read()
needle = "# Accepts the same arguments as the original dsh CLI.\n"
assert needle in txt, "write_dsh_wrapper sentinel missing from lib/common.sh"
txt = txt.replace(needle, needle + "# dsh-refreshed-common-wrapper-test\n", 1)
open(p, "w", encoding="utf-8").write(txt)
PY
printf '9.9.12-test\n' > "$U_GROW_FROM/VERSION"

python3 - "$U_GROW_RT/scripts/update.sh" "$U_GROW_RT" "$U_GROW_FROM" "$U_BIN" "$U_TOOLS:$PATH" "$M_GLIBC" "$TMP" <<'PY' || fail "TTY common.sh reload check failed"
import os, pty, re, subprocess, sys

upd, rt, src, bdir, path_env, glibc, tmpdir = sys.argv[1:]
ansi_re = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]")
m, s = pty.openpty()
env = os.environ.copy()
env.update({
    "PATH": path_env, "GLIBC_PREFIX": glibc, "TMPDIR": tmpdir,
    "DSH_RUNTIME_DIR": rt, "DSH_BIN_DIR": bdir,
    "TERM": "xterm-256color", "COLORTERM": "truecolor", "COLUMNS": "80",
})
env.pop("NO_COLOR", None)
p = subprocess.Popen(["bash", upd, "patches", "--from", src], stdin=s, stdout=s, stderr=s, env=env)
os.close(s)
buf = []
while True:
    try:
        d = os.read(m, 4096)
        if not d:
            break
        buf.append(d)
    except OSError:
        break
os.close(m)
rc = p.wait()
plain = ansi_re.sub("", b"".join(buf).decode("utf-8", errors="replace"))
assert rc == 0, f"TTY update.sh patches rc={rc}: {plain}"
assert "syntax error" not in plain.lower(), f"TTY update.sh patches hit syntax error: {plain}"
wrapper = open(os.path.join(rt, "bin", "dsh"), "r", encoding="utf-8").read()
assert "# dsh-refreshed-common-wrapper-test" in wrapper, f"rewrite_launcher did not pick up refreshed common.sh in TTY mode:\n{wrapper}"
PY

# 11j. Reliability regressions: mv failure, _apply_refreshed_patch_set failure,
# read-only `check`, `node --from` missing npm, `update node` not refreshing patches.
# (a) configure_glibc_node must propagate mv failure even when called in `if ! ...`
MV_DIR="$TMP/mv-fail-test"
mkdir -p "$MV_DIR/bin" "$MV_DIR/glibc/lib"
: > "$MV_DIR/glibc/lib/ld-linux-aarch64.so.1"
cat > "$MV_DIR/node" <<'MVNODE'
#!/bin/sh
echo "v24.23.0"
MVNODE
chmod +x "$MV_DIR/node"
cat > "$MV_DIR/bin/patchelf" <<'MVPE'
#!/bin/sh
if [ "${1:-}" = "--print-interpreter" ]; then echo "/lib/ld-linux-aarch64.so.1"; fi
exit 0
MVPE
cat > "$MV_DIR/bin/mv" <<'MVMV'
#!/bin/sh
exit 1
MVMV
chmod +x "$MV_DIR/bin/patchelf" "$MV_DIR/bin/mv"
mv_rc=0
if ! PATH="$MV_DIR/bin:$PATH" GLIBC_PREFIX="$MV_DIR/glibc" configure_glibc_node "$MV_DIR/node" >/dev/null 2>&1; then
  mv_rc=1
fi
[ "$mv_rc" = "1" ] || fail "configure_glibc_node masked mv failure under if !"
[ -z "$(find "$MV_DIR" -maxdepth 1 -name 'node.dsh-configure.*')" ] \
  || fail "configure_glibc_node left staged file behind after mv failure"

# (b) update.sh patches must fail loudly when dsh_apply_patch_set fails (no false success)
FAIL_PATCH_SRC="$TMP/upd-bad-patch"
FAIL_PATCH_RT="$TMP/upd-bad-patch-rt"
rm -rf "$FAIL_PATCH_SRC" "$FAIL_PATCH_RT"
cp -R "$U_FROM" "$FAIL_PATCH_SRC"
cp -R "$U_RT" "$FAIL_PATCH_RT"
printf '9.9.99-badpatch\n' > "$FAIL_PATCH_SRC/VERSION"
cat > "$FAIL_PATCH_SRC/patches/rules.mjs" <<'BADRULES'
export const PATCH_RULES = [
  {
    id: "mock-fix",
    required: true,
    targets: [{ rel: "dsh-mock/lib/index.js", marker: "dsh-mock-marker" }],
    apply() { throw new Error("this anchor definitely does not match target"); },
  },
];
export const GLOBAL_INVARIANTS = [];
BADRULES
bad_patch_rc=0
bad_patch_out="$(PATH="$U_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$FAIL_PATCH_RT" DSH_BIN_DIR="$U_BIN" \
  bash "$FAIL_PATCH_RT/scripts/update.sh" patches --from "$FAIL_PATCH_SRC" 2>&1)" || bad_patch_rc=$?
[ "$bad_patch_rc" -ne 0 ] || fail "update.sh patches falsely succeeded on unapplicable patch: $bad_patch_out"
if grep -qF 'Patch set refreshed' <<< "$bad_patch_out"; then
  fail "update.sh patches printed 'Patch set refreshed' on failure: $bad_patch_out"
fi

# (c) update.sh check must be strictly read-only (never rewrite Node binary inode)
RO_TOOLS="$TMP/ro-tools"
mkdir -p "$RO_TOOLS"
cp -R "$U_TOOLS/"* "$RO_TOOLS/"
cat > "$RO_TOOLS/patchelf" <<'ROPE'
#!/bin/sh
if [ "${1:-}" = "--print-interpreter" ]; then echo "/lib/ld-linux-aarch64.so.1"; fi
exit 0
ROPE
chmod +x "$RO_TOOLS/patchelf"
ro_ino_before="$(python3 -c 'import os,sys; print(os.stat(sys.argv[1]).st_ino)' "$U_RT/node/bin/node")"
PATH="$RO_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$U_RT" DSH_BIN_DIR="$U_BIN" \
  bash "$U_RT/scripts/update.sh" check >/dev/null
ro_ino_after="$(python3 -c 'import os,sys; print(os.stat(sys.argv[1]).st_ino)' "$U_RT/node/bin/node")"
[ "$ro_ino_before" = "$ro_ino_after" ] || fail "update.sh check mutated Node inode ($ro_ino_before -> $ro_ino_after)"

# (d) update.sh node --from must reject a Node directory missing bundled npm-cli.js
NO_NPM_NODE="$TMP/node-no-npm"
mkdir -p "$NO_NPM_NODE/bin"
cat > "$NO_NPM_NODE/bin/node" <<'NONPM'
#!/bin/sh
echo "v24.23.0"
NONPM
chmod +x "$NO_NPM_NODE/bin/node"
no_npm_rc=0
PATH="$U_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$U_RT" DSH_BIN_DIR="$U_BIN" \
  bash "$U_RT/scripts/update.sh" node --from "$NO_NPM_NODE" -y >/dev/null 2>&1 || no_npm_rc=$?
[ "$no_npm_rc" -ne 0 ] || fail "update.sh node --from accepted Node dir without npm-cli.js"

# (e) update.sh node must NOT auto-refresh machinery/VERSION without re-applying patches
NO_AUTO_RT="$TMP/upd-node-no-auto"
rm -rf "$NO_AUTO_RT"
cp -R "$U_RT" "$NO_AUTO_RT"
printf '1.0.0-old\n' > "$NO_AUTO_RT/VERSION"
PATH="$U_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$NO_AUTO_RT" DSH_BIN_DIR="$U_BIN" \
  bash "$NO_AUTO_RT/scripts/update.sh" node -v 24.23.0 -y >/dev/null
[ "$(tr -d '[:space:]' < "$NO_AUTO_RT/VERSION")" = "1.0.0-old" ] \
  || fail "update.sh node unexpectedly modified VERSION without re-applying patches"

# (f) Downgrade guard: refuse silent 0.4.0-alpha.1 -> 0.3.0-rc.4 under -y (warn v3 storage), allow with --force
U_DOWN_RT="$TMP/upd-downgrade"
rm -rf "$U_DOWN_RT"
cp -R "$U_RT" "$U_DOWN_RT"
sed -i 's/echo "0.3.0-test"/echo "0.4.0-alpha.1"/' "$U_DOWN_RT/node/bin/node"
chmod +x "$U_DOWN_RT/node/bin/node"
down_rc=0
down_err="$(PATH="$U_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$U_DOWN_RT" DSH_BIN_DIR="$U_BIN" DSH_UPDATER_REFRESHED=1 \
  bash "$U_DOWN_RT/scripts/update.sh" -v 0.3.0-rc.4 -y 2>&1 >/dev/null)" || down_rc=$?
[ "$down_rc" -ne 0 ] || fail "update.sh -y silently downgraded 0.4.0-alpha.1 -> 0.3.0-rc.4"
grep -qF 'Refusing silent downgrade' <<< "$down_err" || fail "downgrade guard missing refusal message: $down_err"
grep -qF 'version-mismatch' <<< "$down_err" || fail "downgrade guard missing v3 storage warning: $down_err"

force_down_out="$(PATH="$U_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$U_DOWN_RT" DSH_BIN_DIR="$U_BIN" DSH_UPDATER_REFRESHED=1 \
  bash "$U_DOWN_RT/scripts/update.sh" -v 0.3.0-rc.4 -y --force 2>&1)"
grep -qF 'applied 1, skipped 0 (1 markers verified)' <<< "$force_down_out" \
  || fail "update.sh --force downgrade did not proceed past guard: $force_down_out"

# (g) v2.2.1 -> v3.0.0 single-hop compat bridge contract check
PS_TAR="$TMP/v3-patches.tar.gz"
PS_STAGE="$TMP/v3-patches-stage"
mkdir -p "$PS_STAGE"
bash "$REPO/packaging/build-patchset.sh" -r "$REPO" -o "$PS_TAR" >/dev/null
tar -xzf "$PS_TAR" -C "$PS_STAGE" lib scripts patches VERSION NODE_VERSION
for req in lib/common.sh lib/patches.sh scripts/update.sh patches/apply.mjs patches/rules.mjs patches/compat-v2.patch VERSION NODE_VERSION; do
  [ -f "$PS_STAGE/$req" ] || fail "patchset tarball missing $req"
done
compgen -G "$PS_STAGE/patches/*.patch" >/dev/null || fail "v2.2.1 compat: patchset has no patches/*.patch"
compat_entries="$(bash -c 'source "$1"; printf "%s\n" "${DSH_PATCH_SET[@]}"' _ "$PS_STAGE/lib/patches.sh")"
[ -n "$compat_entries" ] || fail "v2.2.1 compat: empty DSH_PATCH_SET"
while IFS= read -r e; do
  [ -n "$e" ] || continue
  [ -f "$PS_STAGE/patches/${e%%:*}" ] || fail "v2.2.1 compat: missing ${e%%:*}"
done <<< "$compat_entries"

# (h) Legacy v2 unmanifested-package self-healing in update.sh (success + rollback on npm failure)
U_LEG_RT="$TMP/upd-legacy-ok"
rm -rf "$U_LEG_RT"
cp -R "$U_RT" "$U_LEG_RT"
rm -rf "$U_LEG_RT/app/.dsh-termux-patches"
printf 'const x = 1; // dsh-termux-legacy-marker\n' > "$U_LEG_RT/app/node_modules/@deepseek-ai/dsh-mock/lib/index.js"
leg_list="$(node "$U_LEG_RT/patches/apply.mjs" unmanifested "$U_LEG_RT/app")"
[ "$leg_list" = "dsh-mock" ] || fail "unmanifested detector returned '$leg_list', expected 'dsh-mock'"
cat > "$U_LEG_RT/node/bin/node" <<'LEGNODE'
#!/bin/sh
if [ "${1:-}" = "--version" ]; then
  echo "v24.23.0"
elif [ "${1:-}" = "--expose-internals" ]; then
  echo "0.3.0-rc.4"
elif [ "${1:-}" = "-e" ]; then
  if [ "$#" -ge 4 ]; then
    python3 -c 'import json,sys; d=json.loads(sys.argv[1]); v=d.get(sys.argv[2]); print(v) if isinstance(v,str) else None' "$3" "$4"
  else
    python3 -c 'import json,sys; d=json.loads(sys.argv[1]); [print(f"{k}\t{v}") for k,v in d.items()]' "$3"
  fi
elif [ "${2:-}" = "view" ]; then
  printf '{"latest":"0.3.0-rc.4"}\n'
elif [ "${2:-}" = "install" ]; then
  if [ -e "node_modules/@deepseek-ai/dsh-mock" ]; then
    echo "FAIL: legacy dsh-mock was not moved aside before npm install" >&2
    exit 1
  fi
  mkdir -p "node_modules/@deepseek-ai/dsh-mock/lib"
  printf 'const x = 1;\n' > "node_modules/@deepseek-ai/dsh-mock/lib/index.js"
fi
LEGNODE
chmod +x "$U_LEG_RT/node/bin/node"
PATH="$U_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$U_LEG_RT" DSH_BIN_DIR="$U_BIN" DSH_UPDATER_REFRESHED=1 \
  bash "$U_LEG_RT/scripts/update.sh" -v 0.3.0-rc.4 -y >/dev/null
[ -f "$U_LEG_RT/app/.dsh-termux-patches/manifest.json" ] \
  || fail "legacy upgrade did not write v3 manifest.json"
[ -z "$(node "$U_LEG_RT/patches/apply.mjs" unmanifested "$U_LEG_RT/app")" ] \
  || fail "unmanifested packages remain after legacy upgrade"

U_LEG_RT_FAIL="$TMP/upd-legacy-fail"
rm -rf "$U_LEG_RT_FAIL"
cp -R "$U_RT" "$U_LEG_RT_FAIL"
rm -rf "$U_LEG_RT_FAIL/app/.dsh-termux-patches"
printf 'const x = 1; // dsh-termux-legacy-rollback\n' > "$U_LEG_RT_FAIL/app/node_modules/@deepseek-ai/dsh-mock/lib/index.js"
cat > "$U_LEG_RT_FAIL/node/bin/node" <<'LEGFAIL'
#!/bin/sh
if [ "${1:-}" = "--version" ]; then
  echo "v24.23.0"
elif [ "${1:-}" = "--expose-internals" ]; then
  echo "0.3.0-rc.4"
elif [ "${1:-}" = "-e" ]; then
  if [ "$#" -ge 4 ]; then
    python3 -c 'import json,sys; d=json.loads(sys.argv[1]); v=d.get(sys.argv[2]); print(v) if isinstance(v,str) else None' "$3" "$4"
  else
    python3 -c 'import json,sys; d=json.loads(sys.argv[1]); [print(f"{k}\t{v}") for k,v in d.items()]' "$3"
  fi
elif [ "${2:-}" = "view" ]; then
  printf '{"latest":"0.3.0-rc.4"}\n'
elif [ "${2:-}" = "install" ]; then
  echo "mock npm failure" >&2
  exit 1
fi
LEGFAIL
chmod +x "$U_LEG_RT_FAIL/node/bin/node"
leg_fail_rc=0
PATH="$U_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$U_LEG_RT_FAIL" DSH_BIN_DIR="$U_BIN" DSH_UPDATER_REFRESHED=1 \
  bash "$U_LEG_RT_FAIL/scripts/update.sh" -v 0.3.0-rc.4 -y >/dev/null 2>&1 || leg_fail_rc=$?
[ "$leg_fail_rc" -ne 0 ] || fail "legacy upgrade should fail when npm install fails"
grep -qF 'dsh-termux-legacy-rollback' "$U_LEG_RT_FAIL/app/node_modules/@deepseek-ai/dsh-mock/lib/index.js" \
  || fail "failed npm install did not restore backed-up legacy package"

unset DSH_PATCH_NODE
echo "OK: scripts/update.sh offline mock E2E (check read-only, Node patch engine, atomic self-update, TTY reload, downgrade guard, v2.2.1 bridge, node SHA-256/auto-upgrade, floor guard, staging isolation, TTY help & errors)"

# --- 12. Release asset SHA256SUMS verification (common.sh & install.sh) -----
S256_DIR="$TMP/sha256sums-test"
S256_BIN="$S256_DIR/bin"
S256_WORK="$S256_DIR/work"
mkdir -p "$S256_BIN" "$S256_WORK"
S256_GOOD_TAR="$M_TAR"
S256_GOOD_HASH="$(dsh_sha256_file "$S256_GOOD_TAR")"
S256_BAD_HASH="$(printf '%064d' 0)"

cat > "$S256_BIN/curl" <<'S256CURL'
#!/bin/sh
out=""
write_fmt=""
url=""
while [ $# -gt 0 ]; do
  case "$1" in
    -o) out="$2"; shift ;;
    -w) write_fmt="$2"; shift ;;
    http://*|https://*) url="$1" ;;
  esac
  shift
done
code="${MOCK_SUMS_CODE:-200}"
case "$url" in
  *dsh-termux-runtime.tar.gz)
    if [ -n "$out" ]; then cp "$MOCK_RUNTIME_TAR" "$out"; else cat "$MOCK_RUNTIME_TAR"; fi
    code="200"
    ;;
  *SHA256SUMS)
    if [ "$code" = "200" ] && [ -n "${MOCK_SUMS_FILE:-}" ] && [ -f "$MOCK_SUMS_FILE" ]; then
      if [ -n "$out" ]; then cp "$MOCK_SUMS_FILE" "$out"; else cat "$MOCK_SUMS_FILE"; fi
    fi
    ;;
esac
if [ "$write_fmt" = "%{http_code}" ]; then
  printf '%s' "$code"
fi
[ "${MOCK_CURL_RC:-0}" -eq 0 ] || exit "$MOCK_CURL_RC"
S256CURL
chmod +x "$S256_BIN/curl"

printf '%s  dsh-termux-runtime.tar.gz\n' "$S256_GOOD_HASH" > "$S256_DIR/sums-valid"
printf '%s  dsh-termux-runtime.tar.gz\n' "$S256_BAD_HASH" > "$S256_DIR/sums-bad"
printf '%s  other-file.tar.gz\n' "$S256_GOOD_HASH" > "$S256_DIR/sums-missing"

# Direct helper tests
rc=0
PATH="$S256_BIN:$PATH" MOCK_SUMS_CODE=200 MOCK_SUMS_FILE="$S256_DIR/sums-valid" \
  dsh_verify_release_sha256 "$S256_GOOD_TAR" "dsh-termux-runtime.tar.gz" "https://mock.test/SHA256SUMS" "$S256_WORK" >/dev/null || rc=$?
[ "$rc" = "0" ] || fail "dsh_verify_release_sha256 valid expected rc=0, got $rc"

rc=0
PATH="$S256_BIN:$PATH" MOCK_SUMS_CODE=200 MOCK_SUMS_FILE="$S256_DIR/sums-bad" \
  dsh_verify_release_sha256 "$S256_GOOD_TAR" "dsh-termux-runtime.tar.gz" "https://mock.test/SHA256SUMS" "$S256_WORK" >/dev/null 2>&1 || rc=$?
[ "$rc" = "1" ] || fail "dsh_verify_release_sha256 mismatch expected rc=1, got $rc"

rc=0
PATH="$S256_BIN:$PATH" MOCK_SUMS_CODE=200 MOCK_SUMS_FILE="$S256_DIR/sums-missing" \
  dsh_verify_release_sha256 "$S256_GOOD_TAR" "dsh-termux-runtime.tar.gz" "https://mock.test/SHA256SUMS" "$S256_WORK" >/dev/null 2>&1 || rc=$?
[ "$rc" = "1" ] || fail "dsh_verify_release_sha256 missing entry expected rc=1, got $rc"

rc=0
PATH="$S256_BIN:$PATH" MOCK_SUMS_CODE=404 \
  dsh_verify_release_sha256 "$S256_GOOD_TAR" "dsh-termux-runtime.tar.gz" "https://mock.test/SHA256SUMS" "$S256_WORK" >/dev/null 2>&1 || rc=$?
[ "$rc" = "2" ] || fail "dsh_verify_release_sha256 404 default expected rc=2, got $rc"

rc=0
PATH="$S256_BIN:$PATH" MOCK_SUMS_CODE=404 DSH_REQUIRE_CHECKSUM=1 \
  dsh_verify_release_sha256 "$S256_GOOD_TAR" "dsh-termux-runtime.tar.gz" "https://mock.test/SHA256SUMS" "$S256_WORK" >/dev/null 2>&1 || rc=$?
[ "$rc" = "1" ] || fail "dsh_verify_release_sha256 404 with DSH_REQUIRE_CHECKSUM=1 expected rc=1, got $rc"

rc=0
PATH="$S256_BIN:$PATH" MOCK_SUMS_CODE=500 \
  dsh_verify_release_sha256 "$S256_GOOD_TAR" "dsh-termux-runtime.tar.gz" "https://mock.test/SHA256SUMS" "$S256_WORK" >/dev/null 2>&1 || rc=$?
[ "$rc" = "1" ] || fail "dsh_verify_release_sha256 HTTP 500 expected rc=1, got $rc"

# packaging/install.sh offline mock download tests
inst_dl_run() {
  local sums_code="$1" sums_file="$2" req_ck="$3" dst="$4"
  PATH="$S256_BIN:$M_TOOLS:$PATH" HOME="$M_HOME2" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
    MOCK_RUNTIME_TAR="$S256_GOOD_TAR" MOCK_SUMS_CODE="$sums_code" MOCK_SUMS_FILE="$sums_file" \
    DSH_REQUIRE_CHECKSUM="$req_ck" \
    bash "$REPO/packaging/install.sh" -y --prefix "$dst" --bin "$TMP/s256-bin-out" --no-modify-path < /dev/null 2>&1
}
inst_out="$(inst_dl_run 200 "$S256_DIR/sums-valid" 0 "$TMP/s256-ok")" || fail "install.sh valid SHA256SUMS failed: $inst_out"
grep -qF 'SHA-256 OK' <<< "$inst_out" || fail "install.sh valid SHA256SUMS missing OK line: $inst_out"

rc=0
inst_out="$(inst_dl_run 200 "$S256_DIR/sums-bad" 0 "$TMP/s256-bad")" || rc=$?
[ "$rc" -ne 0 ] || fail "install.sh accepted mismatched SHA256SUMS: $inst_out"

inst_out="$(inst_dl_run 404 "" 0 "$TMP/s256-404")" || fail "install.sh failed on 404 SHA256SUMS without strict mode: $inst_out"
grep -qF 'skipping checksum check' <<< "$inst_out" || fail "install.sh 404 missing warning: $inst_out"

rc=0
inst_out="$(inst_dl_run 404 "" 1 "$TMP/s256-404-strict")" || rc=$?
[ "$rc" -ne 0 ] || fail "install.sh accepted 404 SHA256SUMS with DSH_REQUIRE_CHECKSUM=1: $inst_out"
echo "OK: release asset SHA256SUMS verification (common.sh + install.sh: valid, mismatch, missing, 404, strict 404, 500)"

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

# --- 14. Updater SemVer auto-refresh, EOF prompts, patch validation, build floor
# 14a. auto_refresh_machinery must NOT downgrade a newer local VERSION (9.9.9 > v3.1.3)
U_AHEAD_RT="$TMP/upd-ahead-rt"
cp -R "$U_RT" "$U_AHEAD_RT"
printf '9.9.9\n' > "$U_AHEAD_RT/VERSION"
cat > "$U_TOOLS/curl-ahead" <<'ACURL'
#!/bin/sh
printf 'https://github.com/ErEbusE/dsh-termux/releases/tag/v3.1.3'
ACURL
chmod +x "$U_TOOLS/curl-ahead"
U_AHEAD_TOOLS="$TMP/upd-ahead-tools"
mkdir -p "$U_AHEAD_TOOLS"
cp "$U_TOOLS/patchelf" "$U_TOOLS/uname" "$U_AHEAD_TOOLS/"
cp "$U_TOOLS/curl-ahead" "$U_AHEAD_TOOLS/curl"
u_ahead_out="$(PATH="$U_AHEAD_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$U_AHEAD_RT" DSH_BIN_DIR="$U_BIN" \
  bash "$U_AHEAD_RT/scripts/update.sh" -v 0.3.0-test -y 2>&1)"
grep -qF 'ahead of latest (v9.9.9 > v3.1.3)' <<< "$u_ahead_out" \
  || fail "auto_refresh_machinery did not skip older remote release: $u_ahead_out"
[ "$(tr -d '[:space:]' < "$U_AHEAD_RT/VERSION")" = "9.9.9" ] \
  || fail "auto_refresh_machinery downgraded local VERSION from 9.9.9!"

# 14b. EOF error messages in ask_yes_no, ask_input, and update.sh interactive menu
eof_rc=0
eof_err="$(ask_yes_no "Continue?" < /dev/null 2>&1 >/dev/null)" || eof_rc=$?
[ "$eof_rc" -ne 0 ] || fail "ask_yes_no succeeded on EOF"
grep -qF 'EOF' <<< "$eof_err" || fail "ask_yes_no missing EOF message: $eof_err"

eof_rc=0
eof_err="$(ask_input EOF_VAR "Value" "default" "" < /dev/null 2>&1 >/dev/null)" || eof_rc=$?
[ "$eof_rc" -ne 0 ] || fail "ask_input succeeded on EOF"
grep -qF 'EOF' <<< "$eof_err" || fail "ask_input missing EOF message: $eof_err"

eof_rc=0
eof_err="$(PATH="$U_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$U_RT" DSH_BIN_DIR="$U_BIN" DSH_UPDATER_REFRESHED=1 \
  bash "$U_RT/scripts/update.sh" < /dev/null 2>&1 >/dev/null)" || eof_rc=$?
[ "$eof_rc" -ne 0 ] || fail "update.sh interactive menu succeeded on EOF"
grep -qF 'EOF' <<< "$eof_err" || fail "update.sh interactive menu missing EOF message: $eof_err"

# 14c. validate_patch_set rejects staged patch set with syntax error in rules.mjs
U_BADRULES="$TMP/upd-badrules"
cp -R "$U_FROM" "$U_BADRULES"
printf 'export const PATCH_RULES = [ ( ;\n' > "$U_BADRULES/patches/rules.mjs"
printf '9.9.20-bad\n' > "$U_BADRULES/VERSION"
bad_rules_rc=0
PATH="$U_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$U_RT" DSH_BIN_DIR="$U_BIN" \
  bash "$U_RT/scripts/update.sh" patches --from "$U_BADRULES" >/dev/null 2>&1 || bad_rules_rc=$?
[ "$bad_rules_rc" -ne 0 ] || fail "validate_patch_set accepted staged rules.mjs with syntax error"

# 14c2. validate_patch_set fails closed when no executable Node is available
NO_NODE_BIN="$TMP/no-node-bin"
mkdir -p "$NO_NODE_BIN"
for tool in bash cat awk grep sed tr head mkdir rm; do
  tpath="$(command -v "$tool" || true)"
  [ -n "$tpath" ] && ln -sf "$tpath" "$NO_NODE_BIN/$tool"
done
no_node_rc=0
(
  # shellcheck source=../lib/common.sh
  source "$REPO/lib/common.sh"
  # shellcheck disable=SC2034
  APP_DIR="$TMP/empty-app-no-node"
  # shellcheck disable=SC2034
  NODE_BIN="/nonexistent/node"
  unset DSH_PATCH_NODE
  VFN="$(sed -n '/^validate_patch_set() {/,/^}/p' "$REPO/scripts/update.sh")"
  eval "$VFN"
  PATH="$NO_NODE_BIN" validate_patch_set "$U_FROM" >/dev/null 2>&1
) || no_node_rc=$?
[ "$no_node_rc" -ne 0 ] || fail "validate_patch_set unexpectedly succeeded without Node.js"

# 14d. build-runtime.sh rejects below-floor exact npm version before fetching Node
br_rc=0
br_err="$(DSH_DSH_VERSION="@deepseek-ai/dsh@0.1.0" DSH_RUNTIME_DIR="$TMP/br-rt" \
  bash "$REPO/packaging/build-runtime.sh" 2>&1 >/dev/null)" || br_rc=$?
[ "$br_rc" -ne 0 ] || fail "build-runtime.sh accepted below-floor DSH_DSH_VERSION=0.1.0"
grep -qF "$DSH_NPM_SUPPORT_FLOOR" <<< "$br_err" \
  || fail "build-runtime.sh floor refusal missing floor ($DSH_NPM_SUPPORT_FLOOR): $br_err"
echo "OK: updater SemVer auto-refresh, EOF errors, staged rules validation, and build-runtime floor guard"
