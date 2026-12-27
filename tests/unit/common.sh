#!/usr/bin/env bash
# Offline unit tests for lib/common.sh (wrapper, opener, Node/SemVer guards,
# UI smoke, migration warnings, RC PATH injection, atomic install, SHA-256).
set -euo pipefail

# shellcheck disable=SC2034
UNIT_NAME="common"
# shellcheck source=./helpers.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/helpers.sh"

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
grep -qF '_wrapper-check' "$WDIR/dsh-up" || fail "four-arg wrapper missing _wrapper-check hook"
grep -qF '[ -t 2 ]' "$WDIR/dsh-up" || fail "wrapper _wrapper-check must be gated on [ -t 2 ]"
grep -qF 'DSH_NO_UPDATE_CHECK' "$WDIR/dsh-up" || fail "wrapper _wrapper-check must honor DSH_NO_UPDATE_CHECK"
if grep -qE '_wrapper-check.*&($|[[:space:]])' "$WDIR/dsh-up"; then
  fail "wrapper _wrapper-check must run synchronously without background &"
fi

printf '%s\n' 'printf "%s" "$DSH_WEB_PORT"' > "$WDIR/show-port.sh"
DSH_WRAPPER_WEB_PORT=3180 write_dsh_wrapper "$WDIR/dsh-staging" /fake/node /fake/bin.js "$WDIR/show-port.sh"
[ "$(DSH_WEB_PORT='' bash "$WDIR/dsh-staging" update)" = 3180 ] || fail "wrong default staging port"
[ "$(DSH_WEB_PORT=4180 bash "$WDIR/dsh-staging" update)" = 4180 ] || fail "ignored staging port override"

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

# --- 11g. Atomic machinery install helpers (new inode, +x preservation, dir swap & rollback)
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
echo "OK: dsh_atomic_install_file & dsh_atomic_install_dir (inode swap, +x preservation, rollback)"

# --- 11j(a). configure_glibc_node must propagate mv failure even under `if ! ...`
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
echo "OK: configure_glibc_node propagates mv failure and cleans staging file"

# --- 12a. Release asset SHA256SUMS verification (dsh_verify_release_sha256) -
S256_DIR="$TMP/sha256sums-test"
S256_BIN="$S256_DIR/bin"
S256_WORK="$S256_DIR/work"
mkdir -p "$S256_BIN" "$S256_WORK"
S256_GOOD_TAR="$S256_DIR/runtime.tar.gz"
printf 'mock-runtime-payload\n' > "$S256_GOOD_TAR"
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
echo "OK: dsh_verify_release_sha256 (valid, mismatch, missing, 404, strict 404, 500)"

# --- 14b. EOF error messages in ask_yes_no and ask_input --------------------
eof_rc=0
eof_err="$(ask_yes_no "Continue?" < /dev/null 2>&1 >/dev/null)" || eof_rc=$?
[ "$eof_rc" -ne 0 ] || fail "ask_yes_no succeeded on EOF"
grep -qF 'EOF' <<< "$eof_err" || fail "ask_yes_no missing EOF message: $eof_err"

eof_rc=0
eof_err="$(ask_input EOF_VAR "Value" "default" "" < /dev/null 2>&1 >/dev/null)" || eof_rc=$?
[ "$eof_rc" -ne 0 ] || fail "ask_input succeeded on EOF"
grep -qF 'EOF' <<< "$eof_err" || fail "ask_input missing EOF message: $eof_err"
echo "OK: ask_yes_no & ask_input fail clearly on EOF"

# --- 15. lib/changelog.mjs (local CHANGELOG.md & upstream bilingual JSON) ---
CL_SCRIPT="$REPO/lib/changelog.mjs"
CL_FILE="$REPO/CHANGELOG.md"
node --check "$CL_SCRIPT" || fail "lib/changelog.mjs syntax error"

rb_313="$(node "$CL_SCRIPT" release-body "$CL_FILE" 3.1.3)"
grep -qF '修复「显示文件位置」' <<< "$rb_313" || fail "release-body 3.1.3 missing expected heading: $rb_313"
if grep -qF 'UTC 时区' <<< "$rb_313"; then
  fail "release-body 3.1.3 leaked v3.1.2 content"
fi
rb_none="$(node "$CL_SCRIPT" release-body "$CL_FILE" 99.99.99)"
[ -z "$rb_none" ] || fail "release-body for nonexistent version should be empty: $rb_none"

loc_sum="$(node "$CL_SCRIPT" local "$CL_FILE" --since 3.1.0 --to 3.1.3 --mode summary)"
grep -qF $'H\tv3.1.3\t2026-12-24' <<< "$loc_sum" || fail "local summary missing v3.1.3: $loc_sum"
grep -qF $'H\tv3.1.2\t2026-12-23' <<< "$loc_sum" || fail "local summary missing v3.1.2: $loc_sum"
grep -qF $'H\tv3.1.1\t2026-12-23' <<< "$loc_sum" || fail "local summary missing v3.1.1: $loc_sum"
if grep -qE $'^H\tv(3\.1\.0|3\.0\.0)\t' <<< "$loc_sum"; then
  fail "local summary included out-of-range version: $loc_sum"
fi
grep -qE $'^N\t' <<< "$loc_sum" || fail "local summary missing upgrade notice (N): $loc_sum"
if grep -qF 'DSH_TERMUX_FILEMANAGER' <<< "$loc_sum"; then
  fail "local summary leaked indented technical detail sub-bullet: $loc_sum"
fi

loc_full="$(node "$CL_SCRIPT" local "$CL_FILE" --since 3.1.2 --to 3.1.3 --mode full)"
grep -qF 'DSH_TERMUX_FILEMANAGER' <<< "$loc_full" || fail "local full missing sub-bullet detail: $loc_full"

# Narrow-screen --render check (44 cols, nested bold+code, stacked footer)
loc_render_44="$(node "$CL_SCRIPT" local "$CL_FILE" --since 3.1.2 --to 3.1.3 --mode full \
  --render --width 44 --color 0 --footer-label "Upstream:" --footer-cmd "dsh update notes" \
  --footer-url "https://github.com/ErEbusE/dsh-termux/releases")"
if grep -qF '按 `q`' <<< "$loc_render_44"; then
  fail "narrow render leaked literal backticks inside bold span: $loc_render_44"
fi
if grep -qF '**' <<< "$loc_render_44"; then
  fail "narrow render leaked raw ** bold markers: $loc_render_44"
fi
if grep -q $'\x1b\[' <<< "$loc_render_44"; then
  fail "narrow render with --color 0 leaked ANSI escapes"
fi
grep -qF '╰ Upstream: dsh update notes' <<< "$loc_render_44" \
  || fail "narrow render did not stack footer command line: $loc_render_44"
grep -qF 'https://github.com/ErEbusE/dsh-termux/releases' <<< "$loc_render_44" \
  || fail "narrow render missing footer URL on second line: $loc_render_44"

sum_render_44="$(node "$CL_SCRIPT" local "$CL_FILE" --since 3.1.0 --to 3.1.3 --mode summary \
  --render --width 44 --color 0 --title "What's New · dsh-termux (v3.1.0 -> v3.1.3)" \
  --footer-label "Full:" --footer-cmd "dsh update notes" \
  --footer-url "https://github.com/ErEbusE/dsh-termux/compare/v3.1.0...v3.1.3")"
grep -qF '╰ Full: dsh update notes' <<< "$sum_render_44" \
  || fail "narrow summary render did not stack footer command line: $sum_render_44"
grep -qF 'compare/v3.1.0...v3.1.3' <<< "$sum_render_44" \
  || fail "narrow summary render missing compare URL: $sum_render_44"

# Dual-language hanging-indent wrap check (44 cols: zh CJK + en word boundaries)
CL_EN_FILE="$REPO/CHANGELOG.en.md"
en_render_44="$(node "$CL_SCRIPT" local "$CL_EN_FILE" --since 3.1.2 --to 3.1.3 --mode full \
  --render --width 44 --color 0)"
grep -qE '^   [A-Za-z]' <<< "$en_render_44" \
  || fail "English narrow render missing hanging-indent continuation lines: $en_render_44"
grep -qE '^   [^ ]' <<< "$loc_render_44" \
  || fail "Chinese narrow render missing hanging-indent continuation lines: $loc_render_44"
if grep -qE ' (Permissio|Directo|Manager)$' <<< "$en_render_44"; then
  fail "English narrow render split a word mid-token: $en_render_44"
fi

# CI upstream changelog compiler (packaging/sync-upstream-changelog.mjs --input)
UP_FIX="$TMP/upstream-releases.json"
UP_OUT="$TMP/upstream-out"
cat > "$UP_FIX" <<'UPJSON'
[
  {
    "tag_name": "dsh-v0.4.0-alpha.1",
    "draft": false,
    "published_at": "2026-12-23T13:50:08Z",
    "body": "[中文](#cn-v0.4.0-alpha.1) | [English](#en-v0.4.0-alpha.1)\n\n<h3 id=\"cn-v0.4.0-alpha.1\">新增功能</h3>\n\n- 新增辅助模型配置。 @alice\n\n<h3 id=\"en-v0.4.0-alpha.1\">New Features</h3>\n\n- Add auxiliary model configuration. by @alice\n\nFull Changelog: https://github.com/deepseek-ai/deepseek-harness/compare/dsh-v0.3.0-rc.5...dsh-v0.4.0-alpha.1\n"
  },
  {
    "tag_name": "dsh-v0.3.0-rc.5",
    "draft": false,
    "published_at": "2026-12-23T08:32:45Z",
    "body": "<h3 id=\"cn-v0.3.0-rc.5\">体验优化</h3>\n\n- 优化参数兼容性。 @bob\n\n<h3 id=\"en-v0.3.0-rc.5\">Improvements</h3>\n\n- Improve flag compatibility. by @bob\n"
  },
  {
    "tag_name": "dsh-v0.1.9",
    "draft": false,
    "published_at": "2026-11-01T00:00:00Z",
    "body": "### Old\n\n- Below support floor.\n"
  }
]
UPJSON
node "$REPO/packaging/sync-upstream-changelog.mjs" --input "$UP_FIX" --out-dir "$UP_OUT" >/dev/null \
  || fail "sync-upstream-changelog.mjs failed on fixture"
grep -qF '## v0.4.0-alpha.1 (2026-12-23)' "$UP_OUT/UPSTREAM_CHANGELOG.md" || fail "missing zh v0.4.0-alpha.1"
grep -qF '新增辅助模型配置。' "$UP_OUT/UPSTREAM_CHANGELOG.md" || fail "missing zh bullet"
if grep -qE '@alice|Full Changelog|v0\.1\.9|Add auxiliary' "$UP_OUT/UPSTREAM_CHANGELOG.md"; then
  fail "zh upstream changelog leaked noise/en/sub-floor: $(cat "$UP_OUT/UPSTREAM_CHANGELOG.md")"
fi
grep -qF 'Add auxiliary model configuration.' "$UP_OUT/UPSTREAM_CHANGELOG.en.md" || fail "missing en bullet"
if grep -qE '@alice|新增辅助模型' "$UP_OUT/UPSTREAM_CHANGELOG.en.md"; then
  fail "en upstream changelog leaked noise/zh: $(cat "$UP_OUT/UPSTREAM_CHANGELOG.en.md")"
fi
echo "OK: lib/changelog.mjs & sync-upstream-changelog.mjs (dual-language wrap, bilingual upstream compiler)"
