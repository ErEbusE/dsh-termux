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
echo "OK: packaging/install.sh offline mock E2E (pipe mode, conditional PATH, idempotent, --no-modify-path)"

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

cat > "$U_FROM/patches/mock-fix.patch" <<'MPATCH'
diff --git a/dsh-mock/lib/index.js b/dsh-mock/lib/index.js
--- a/dsh-mock/lib/index.js
+++ b/dsh-mock/lib/index.js
@@ -1 +1 @@
-const x = 1;
+const x = 1; // dsh-mock-marker
MPATCH

cp "$REPO/lib/common.sh" "$U_FROM/lib/common.sh"
cp "$REPO/scripts/update.sh" "$U_FROM/scripts/update.sh"
awk '
  /^DSH_PATCH_SET=\(/ { in_set=1; print "DSH_PATCH_SET=("; print "  \"mock-fix.patch:dsh-mock/lib/index.js:dsh-mock-marker\""; print ")"; next }
  in_set && /^\)/ { in_set=0; next }
  !in_set { print }
' "$REPO/lib/patches.sh" > "$U_FROM/lib/patches.sh"
printf '9.9.9-test\n' > "$U_FROM/VERSION"

cp "$U_FROM/lib/common.sh" "$U_FROM/lib/patches.sh" "$U_RT/lib/"
cp "$U_FROM/scripts/update.sh" "$U_RT/scripts/"
cp "$U_FROM/patches/mock-fix.patch" "$U_RT/patches/"
cp "$U_FROM/VERSION" "$U_RT/VERSION"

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

# 11a. update.sh check (read-only status panel)
u_check_out="$(PATH="$U_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$U_RT" DSH_BIN_DIR="$U_BIN" \
  bash "$U_RT/scripts/update.sh" check)"
grep -qF 'v9.9.9-test' <<< "$u_check_out" || fail "update.sh check missing v9.9.9-test: $u_check_out"
grep -qF 'up to date' <<< "$u_check_out" || fail "update.sh check missing up to date: $u_check_out"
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
import os, pty, re, subprocess, sys

upd, inst = sys.argv[1], sys.argv[2]
ansi_re = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]")

def run_tty(cmd):
    m, s = pty.openpty()
    env = os.environ.copy()
    env.update({"TERM": "xterm-256color", "COLORTERM": "truecolor", "COLUMNS": "80"})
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

for arg in ("-h", "help"):
    rc, raw, plain = run_tty(["bash", upd, arg])
    assert rc == 0, f"update.sh {arg} rc={rc}"
    assert "\x1b[38;2;" in raw, f"update.sh {arg} missing TrueColor ANSI"
    assert "Updater Help" in plain, f"update.sh {arg} missing Updater Help header"
    assert "\n# " not in plain, f"update.sh {arg} leaked raw comment prefix"
    for tok in ("patches", "check", "--tag", "--version", "--from", "--force"):
        assert tok in plain, f"update.sh {arg} missing {tok}"

rc, raw, plain = run_tty(["bash", inst, "-h"])
assert rc == 0, f"install.sh -h rc={rc}"
assert "\x1b[38;2;" in raw, "install.sh -h missing TrueColor ANSI"
assert "Installer Help" in plain, "install.sh -h missing Installer Help header"
assert "--no-modify-path" in plain, "install.sh -h missing --no-modify-path"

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
echo "OK: scripts/update.sh offline mock E2E (check, patches --from, floor guard, staging isolation, TTY help & errors)"
