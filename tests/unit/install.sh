#!/usr/bin/env bash
# Offline unit & mock E2E tests for packaging/install.sh, scripts/staging.sh,
# scripts/wire-launcher.sh, and packaging/build-runtime.sh.
set -euo pipefail

# shellcheck disable=SC2034
UNIT_NAME="install"
# shellcheck source=./helpers.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/helpers.sh"

unit_make_mock_env "$TMP/mock"
M_STAGE="$TMP/mock-stage"
M_TAR="$TMP/mock-runtime.tar.gz"
unit_make_mock_runtime_tar "$M_STAGE" "$M_TAR"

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

# --- 7. packaging/install.sh CLI contract -----------------------------------
inst_help="$(bash "$REPO/packaging/install.sh" -h)"
for opt in -y --yes -r --release -p --package --minimal --dsh -i --interactive --prefix --bin --no-modify-path -h --help; do
  grep -qF -- "$opt" <<< "$inst_help" || fail "install.sh -h missing $opt"
done
for bad_combo in "--minimal -p $M_TAR" "--dsh alpha" "-i" "--minimal -i -y" "--minimal -i --dsh alpha"; do
  combo_rc=0
  # shellcheck disable=SC2086
  bash "$REPO/packaging/install.sh" $bad_combo >/dev/null 2>&1 || combo_rc=$?
  [ "$combo_rc" = "2" ] || fail "install.sh $bad_combo expected rc=2, got $combo_rc"
done
# install.sh must never auto-hijack a leftover *-runtime.tar.gz in $PWD
if grep -q '\*-runtime\.tar\.gz' "$REPO/packaging/install.sh"; then
  fail "install.sh still auto-scans for *-runtime.tar.gz in PWD"
fi
echo "OK: packaging/install.sh CLI contract (no silent PWD tarball hijack)"

# A prefix names the entire tree the installer may replace, not a shared parent.
mock_install() {
  PATH="$M_TOOLS:$PATH" HOME="$TMP/guard-home" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
    bash "$REPO/packaging/install.sh" --bin "$TMP/guard-bin" --no-modify-path "$@" </dev/null >"$TMP/install-log" 2>&1
}
mkdir -p "$TMP/guard-home" "$TMP/shared" "$TMP/empty"
printf 'keep\n' > "$TMP/shared/.hidden"
ln -s "$TMP/empty" "$TMP/alias"
printf '#!/bin/sh\nexit 1\n' > "$M_TOOLS/curl"
chmod +x "$M_TOOLS/curl"
for dst in shared alias shared/.hidden; do
  if mock_install --prefix "$TMP/$dst" -p "$M_TAR"; then fail "replaced unrelated $dst"; fi
  grep -q 'dedicated' "$TMP/install-log" || fail "missing prefix guidance"
done
if mock_install -y --minimal --prefix "$TMP/shared"; then fail "minimal accepted shared prefix"; fi
grep -q 'dedicated' "$TMP/install-log" || fail "minimal did not reject prefix before download"
grep -qx keep "$TMP/shared/.hidden" || fail "unrelated data lost"
[ -L "$TMP/alias" ] || fail "prefix symlink replaced"
mock_install -p "$M_TAR" --prefix "$TMP/empty"
cp -R "$M_STAGE" "$TMP/broken"
printf '#!/bin/sh\nif [ "$1" = --version ]; then echo v24.99.0; else echo broken-cli >&2; exit 31; fi\n' > "$TMP/broken/node/bin/node"
tar -czf "$TMP/broken.tgz" -C "$TMP/broken" lib node app scripts VERSION
for dst in empty fresh; do
  if mock_install -p "$TMP/broken.tgz" --prefix "$TMP/$dst"; then fail "accepted broken dsh"; fi
  grep -q 'broken-cli' "$TMP/install-log" || fail "missing launcher error"
done
[ ! -e "$TMP/fresh" ] || fail "left a broken new runtime"
[ "$(bash "$TMP/guard-bin/dsh" --version)" = 0.3.0-test ] || fail "old launcher not restored"
rm "$M_TOOLS/curl"

# --- 10. Isolated offline mock end-to-end test of packaging/install.sh -------
M_HOME="$TMP/mock-home"
M_HOME2="$TMP/mock-home-nomod"
M_PREFIX="$TMP/mock-prefix"
M_BIN="$M_HOME/.local/bin"
mkdir -p "$M_HOME" "$M_HOME2"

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

# --- 12b. packaging/install.sh offline mock download SHA256SUMS checks ------
S256_DIR="$TMP/sha256sums-install"
S256_BIN="$S256_DIR/bin"
mkdir -p "$S256_BIN"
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
echo "OK: packaging/install.sh release asset SHA256SUMS verification (valid, mismatch, 404, strict 404)"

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
# shellcheck disable=SC2016
if grep -qF '${DSH_HOME:-' "$SP_RT/bin/dsh-staging"; then
  fail "staging.sh install -p wrapper still inherits external DSH_HOME"
fi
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
echo "OK: scripts/staging.sh install -p / -r (isolated tarball install + pinned DSH_HOME + mutual exclusion)"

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

# --- 14d. build-runtime.sh rejects below-floor exact npm version before fetching Node
# Prepend M_TOOLS so mocked `uname -m` returns aarch64 on x86_64 CI runners.
br_rc=0
br_err="$(PATH="$M_TOOLS:$PATH" DSH_DSH_VERSION="@deepseek-ai/dsh@0.1.0" DSH_RUNTIME_DIR="$TMP/br-rt" \
  bash "$REPO/packaging/build-runtime.sh" 2>&1 >/dev/null)" || br_rc=$?
[ "$br_rc" -ne 0 ] || fail "build-runtime.sh accepted below-floor DSH_DSH_VERSION=0.1.0"
grep -qF "$DSH_NPM_SUPPORT_FLOOR" <<< "$br_err" \
  || fail "build-runtime.sh floor refusal missing floor ($DSH_NPM_SUPPORT_FLOOR): $br_err"
echo "OK: build-runtime.sh floor guard rejects below-floor npm spec"

# --- 15. packaging/install.sh --minimal (bootstrap via patches tarball + .tar.gz fallback + -i)
MIN_DIR="$TMP/minimal-test"
MIN_TOOLS="$MIN_DIR/tools"
MIN_BIN_NOXZ="$MIN_DIR/no-xz-bin"
MIN_PATCH_TAR="$MIN_DIR/dsh-termux-patches.tar.gz"
MIN_NODE_STAGE="$MIN_DIR/node-stage/node-v24.24.0-linux-arm64"
MIN_NODE_TGZ="$MIN_DIR/node-v24.24.0-linux-arm64.tar.gz"
MIN_NODE_TXZ="$MIN_DIR/node-v24.24.0-linux-arm64.tar.xz"
MIN_SUMS="$MIN_DIR/release-SHA256SUMS"
MIN_NODE_SUMS="$MIN_DIR/node-SHASUMS256.txt"
MIN_CHANNELS="$MIN_DIR/VERIFIED_CHANNELS"
MIN_HOME="$MIN_DIR/home"
MIN_PREFIX="$MIN_DIR/prefix/dsh-termux"
MIN_USER_BIN="$MIN_DIR/user-bin"
mkdir -p "$MIN_TOOLS" "$MIN_BIN_NOXZ" "$MIN_HOME" "$MIN_USER_BIN" \
  "$MIN_NODE_STAGE/bin" "$MIN_NODE_STAGE/lib/node_modules/npm/bin"

# Pack real patchset (lib/common.sh, lib/patches.sh, scripts/update.sh, patches/*, VERSION, NODE_VERSION...)
bash "$REPO/packaging/build-patchset.sh" -r "$REPO" -o "$MIN_PATCH_TAR" >/dev/null
# Override patches/rules.mjs inside a test patchset so our mock npm package satisfies apply.mjs cleanly
MIN_PS_STAGE="$MIN_DIR/ps-stage"
mkdir -p "$MIN_PS_STAGE"
tar -xzf "$MIN_PATCH_TAR" -C "$MIN_PS_STAGE"
cmp "$REPO/DSH_VERSION" "$MIN_PS_STAGE/DSH_VERSION" || fail "patchset lost the repository pin"
printf '24.24.0\n' > "$MIN_PS_STAGE/NODE_VERSION"
cat > "$MIN_PS_STAGE/patches/rules.mjs" <<'MINRULES'
export const PATCH_RULES = [
  {
    id: "mock-minimal-rule",
    required: true,
    targets: [{ rel: "dsh-mock/lib/index.js", marker: "dsh-termux-mock-minimal" }],
    apply(src) { return src.replace("const m = 1;", "const m = 1; // dsh-termux-mock-minimal"); },
  },
];
export const GLOBAL_INVARIANTS = [];
MINRULES
tar -czf "$MIN_PATCH_TAR" -C "$MIN_PS_STAGE" lib scripts patches VERSION NODE_VERSION CHANGELOG.md CHANGELOG.en.md
printf '%s  dsh-termux-patches.tar.gz\n' "$(dsh_sha256_file "$MIN_PATCH_TAR")" > "$MIN_SUMS"

# Mock glibc Node archive (.tar.gz and .tar.xz) whose node binary simulates npm dist-tags & install
cat > "$MIN_NODE_STAGE/bin/node" <<'MINNODE'
#!/bin/sh
if [ "${1:-}" = "--version" ]; then
  echo "v24.24.0"
  exit 0
fi
if [ "${1:-}" = "-e" ]; then
  if [ "$2" = "process.exit(0)" ]; then exit 0; fi
  if printf '%s' "$2" | grep -q 'process\.versions'; then exit 1; fi
  exec "${REAL_HOST_NODE}" "$@"
fi
if [ "${1:-}" = "--expose-internals" ]; then
  cat "$(dirname "$2")/../.mock-ver" 2>/dev/null || echo "unknown"
  exit 0
fi
case "${2:-}" in
  view)
    if [ "${4:-}" = "dist-tags" ]; then
      printf '{"latest":"0.3.0-rc.4","next":"0.3.0-rc.5","alpha":"0.4.0-alpha.2"}\n'
    else
      spec="${3#@deepseek-ai/dsh@}"
      case "$spec" in
        latest) echo "0.3.0-rc.4" ;;
        next)   echo "0.3.0-rc.5" ;;
        alpha)  echo "0.4.0-alpha.2" ;;
        *)      echo "$spec" ;;
      esac
    fi
    exit 0 ;;
  install)
    ver="${3#@deepseek-ai/dsh@}"
    mkdir -p node_modules/@deepseek-ai/dsh/lib node_modules/@deepseek-ai/dsh-mock/lib
    printf '// mock dsh %s\n' "$ver" > node_modules/@deepseek-ai/dsh/lib/bin.js
    printf '{"name":"@deepseek-ai/dsh","version":"%s"}\n' "$ver" > node_modules/@deepseek-ai/dsh/package.json
    printf '%s\n' "$ver" > node_modules/@deepseek-ai/dsh/.mock-ver
    printf 'const m = 1;\n' > node_modules/@deepseek-ai/dsh-mock/lib/index.js
    exit 0 ;;
esac
exit 0
MINNODE
chmod +x "$MIN_NODE_STAGE/bin/node"
printf '// mock npm-cli\n' > "$MIN_NODE_STAGE/lib/node_modules/npm/bin/npm-cli.js"
tar -czf "$MIN_NODE_TGZ" -C "$MIN_DIR/node-stage" node-v24.24.0-linux-arm64
if command -v xz >/dev/null 2>&1; then
  tar -cJf "$MIN_NODE_TXZ" -C "$MIN_DIR/node-stage" node-v24.24.0-linux-arm64
fi
{
  printf '%s  node-v24.24.0-linux-arm64.tar.gz\n' "$(dsh_sha256_file "$MIN_NODE_TGZ")"
  [ -f "$MIN_NODE_TXZ" ] && printf '%s  node-v24.24.0-linux-arm64.tar.xz\n' "$(dsh_sha256_file "$MIN_NODE_TXZ")"
} > "$MIN_NODE_SUMS"

cat > "$MIN_CHANNELS" <<'MINCH'
DSH_LATEST=0.3.0-rc.4
DSH_NEXT=0.3.0-rc.5
DSH_ALPHA=0.4.0-alpha.2
DSH_RECOMMENDED=0.4.0-alpha.2
MINCH

# Mock tools (grun, patchelf, uname, curl) and a PATH directory with no `xz` to prove .tar.gz fallback
cp "$M_TOOLS/grun" "$M_TOOLS/patchelf" "$M_TOOLS/uname" "$MIN_TOOLS/"
cat > "$MIN_TOOLS/curl" <<MINCURL
#!/bin/sh
out="" write_fmt="" url=""
while [ \$# -gt 0 ]; do
  case "\$1" in
    -o) out="\$2"; shift ;;
    -w) write_fmt="\$2"; shift ;;
    http://*|https://*) url="\$1" ;;
  esac
  shift
done
code="200"
src=""
case "\$url" in
  *dsh-termux-patches.tar.gz) src="$MIN_PATCH_TAR" ;;
  *SHA256SUMS)                src="$MIN_SUMS" ;;
  *node-v24.24.0-linux-arm64.tar.gz) src="$MIN_NODE_TGZ" ;;
  *node-v24.24.0-linux-arm64.tar.xz) src="$MIN_NODE_TXZ" ;;
  *SHASUMS256.txt)            src="$MIN_NODE_SUMS" ;;
  *VERIFIED_CHANNELS)
    if [ "\${MOCK_CHANNELS_404:-0}" = "1" ]; then code="404"; else src="$MIN_CHANNELS"; fi ;;
  *) code="404" ;;
esac
if [ "\$code" = "200" ] && [ -n "\$src" ] && [ -f "\$src" ]; then
  if [ -n "\$out" ]; then cp "\$src" "\$out"; else cat "\$src"; fi
fi
if [ "\$write_fmt" = "%{http_code}" ]; then printf '%s' "\$code"; fi
[ "\$code" = "200" ] || exit 22
MINCURL
chmod +x "$MIN_TOOLS/curl"

# Populate a minimal tool dir without `xz` so command -v xz fails
for cmd in sh bash cat cp mv rm mkdir mktemp tar gzip ls sleep sed grep awk tr head tail cut chmod ln readlink dirname basename date sha256sum shasum cksum stat env timeout wc find; do
  cmd_path="$(command -v "$cmd" 2>/dev/null || true)"
  [ -n "$cmd_path" ] && ln -sf "$cmd_path" "$MIN_BIN_NOXZ/$cmd"
done
REAL_NODE_BIN="$(command -v node)"

# (a) --minimal without `xz`: falls back to .tar.gz with friendly notice, reads VERIFIED_CHANNELS -> 0.4.0-alpha.2
min_out="$(PATH="$MIN_TOOLS:$MIN_BIN_NOXZ" HOME="$MIN_HOME" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_SHELL="/usr/bin/bash" DSH_PATCH_NODE="$REAL_NODE_BIN" REAL_HOST_NODE="$REAL_NODE_BIN" \
  bash "$REPO/packaging/install.sh" --minimal --prefix "$MIN_PREFIX" --bin "$MIN_USER_BIN" --no-modify-path < /dev/null 2>&1)"
grep -qF 'xz not found; using .tar.gz fallback' <<< "$min_out" \
  || fail "minimal without xz missing friendly .tar.gz fallback notice: $min_out"
[ "$(cat "$MIN_PREFIX/app/node_modules/@deepseek-ai/dsh/.mock-ver")" = "0.4.0-alpha.2" ] \
  || fail "minimal did not install DSH_RECOMMENDED=0.4.0-alpha.2"
grep -qF 'dsh-termux-mock-minimal' "$MIN_PREFIX/app/node_modules/@deepseek-ai/dsh-mock/lib/index.js" \
  || fail "minimal did not apply patch set"
[ -x "$MIN_PREFIX/bin/dsh" ] && [ -L "$MIN_USER_BIN/dsh" ] || fail "minimal did not wire launcher/symlink"
cmp "$REPO/lib/update-help.sh" "$MIN_PREFIX/lib/update-help.sh" || fail "minimal lost help renderer"
[ -f "$MIN_PREFIX/.update-check" ] || fail "minimal did not seed .update-check snapshot"

# (b) --minimal with --dsh latest overrides VERIFIED_CHANNELS
MIN_PREFIX2="$MIN_DIR/prefix2/dsh-termux"
PATH="$MIN_TOOLS:$PATH" HOME="$MIN_HOME" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_SHELL="/usr/bin/bash" DSH_PATCH_NODE="$REAL_NODE_BIN" REAL_HOST_NODE="$REAL_NODE_BIN" \
  bash "$REPO/packaging/install.sh" --minimal --dsh latest --prefix "$MIN_PREFIX2" --bin "$MIN_USER_BIN" --no-modify-path < /dev/null >/dev/null
[ "$(cat "$MIN_PREFIX2/app/node_modules/@deepseek-ai/dsh/.mock-ver")" = "0.3.0-rc.4" ] \
  || fail "minimal --dsh latest did not install 0.3.0-rc.4"

# (c) --minimal when VERIFIED_CHANNELS returns 404 falls back to highest SemVer from dist-tags (0.4.0-alpha.2)
MIN_PREFIX3="$MIN_DIR/prefix3/dsh-termux"
PATH="$MIN_TOOLS:$PATH" HOME="$MIN_HOME" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" MOCK_CHANNELS_404=1 \
  DSH_SHELL="/usr/bin/bash" DSH_PATCH_NODE="$REAL_NODE_BIN" REAL_HOST_NODE="$REAL_NODE_BIN" \
  bash "$REPO/packaging/install.sh" --minimal --prefix "$MIN_PREFIX3" --bin "$MIN_USER_BIN" --no-modify-path < /dev/null >/dev/null
[ "$(cat "$MIN_PREFIX3/app/node_modules/@deepseek-ai/dsh/.mock-ver")" = "0.4.0-alpha.2" ] \
  || fail "minimal 404 fallback did not pick highest SemVer 0.4.0-alpha.2"

# An exact release pin takes priority over newer unverified tags on network failure.
mkdir -p "$MIN_PS_STAGE/app/node_modules/@deepseek-ai/dsh" "$MIN_PS_STAGE/node/bin"
printf '{"version":"0.4.0-alpha.1"}\n' > "$MIN_PS_STAGE/app/node_modules/@deepseek-ai/dsh/package.json"
ln -s "$REAL_NODE_BIN" "$MIN_PS_STAGE/node/bin/node"
bash "$REPO/packaging/build-patchset.sh" -r "$MIN_PS_STAGE" -o "$MIN_PATCH_TAR" >/dev/null
printf '%s  dsh-termux-patches.tar.gz\n' "$(dsh_sha256_file "$MIN_PATCH_TAR")" > "$MIN_SUMS"
MIN_PIN_PREFIX="$MIN_DIR/prefix/pinned"
PATH="$MIN_TOOLS:$PATH" HOME="$MIN_HOME" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" MOCK_CHANNELS_404=1 \
  REAL_HOST_NODE="$REAL_NODE_BIN" DSH_PATCH_NODE="$REAL_NODE_BIN" \
  bash "$REPO/packaging/install.sh" --minimal -y --prefix "$MIN_PIN_PREFIX" --bin "$MIN_USER_BIN" --no-modify-path >/dev/null
grep -qx '0.4.0-alpha.1' "$MIN_PIN_PREFIX/app/node_modules/@deepseek-ai/dsh/.mock-ver" \
  || fail "minimal did not prefer release pin over unverified dist-tags"

# (d) --minimal -i under piped stdin (`curl | bash` simulation) reads channel choice from /dev/tty
MIN_PREFIX4="$MIN_DIR/prefix4/dsh-termux"
python3 - "$REPO/packaging/install.sh" "$MIN_TOOLS:$PATH" "$MIN_HOME" "$TMP" "$M_GLIBC" \
  "$REAL_NODE_BIN" "$MIN_PREFIX4" "$MIN_USER_BIN" <<'PY' || fail "minimal -i piped /dev/tty interactive test failed"
import os, pty, select, subprocess, sys, time

inst_sh, path_env, home, tmpdir, glibc, real_node, prefix, user_bin = sys.argv[1:]
master, slave = pty.openpty()
env = os.environ.copy()
env.update({
    "PATH": path_env, "HOME": home, "TMPDIR": tmpdir, "GLIBC_PREFIX": glibc,
    "DSH_SHELL": "/usr/bin/bash", "DSH_PATCH_NODE": real_node, "REAL_HOST_NODE": real_node,
    "TERM": "dumb",
})

def setup_ctty():
    os.setsid()
    import fcntl, termios
    fcntl.ioctl(slave, termios.TIOCSCTTY, 0)

# Pipe script on stdin (simulating `curl ... | bash -s -- --minimal -i`) while keeping slave as /dev/tty
script_bytes = open(inst_sh, "rb").read()
proc = subprocess.Popen(
    ["bash", "-s", "--", "--minimal", "-i", "--prefix", prefix, "--bin", user_bin, "--no-modify-path"],
    stdin=subprocess.PIPE, stdout=slave, stderr=slave, env=env, preexec_fn=setup_ctty,
)
os.close(slave)
proc.stdin.write(script_bytes)
proc.stdin.close()

buf = b""
sent = False
deadline = time.time() + 30
while time.time() < deadline:
    r, _, _ = select.select([master], [], [], 0.2)
    if r:
        try:
            chunk = os.read(master, 4096)
            if not chunk:
                break
            buf += chunk
            if not sent and b"Select [" in buf:
                # Choose option 2 (next -> 0.3.0-rc.5)
                os.write(master, b"2\n")
                sent = True
        except OSError:
            break
    if proc.poll() is not None:
        break
rc = proc.wait(timeout=10)
os.close(master)
assert rc == 0, f"piped --minimal -i exited {rc}:\n{buf.decode('utf-8', 'replace')}"
assert sent, f"piped --minimal -i never showed interactive menu:\n{buf.decode('utf-8', 'replace')}"
got_ver = open(os.path.join(prefix, "app/node_modules/@deepseek-ai/dsh/.mock-ver")).read().strip()
assert got_ver == "0.3.0-rc.5", f"expected selected option 2 (0.3.0-rc.5), got {got_ver}"
PY
echo "OK: packaging/install.sh --minimal (VERIFIED_CHANNELS, .tar.gz fallback, --dsh override, 404 highest SemVer, piped -i /dev/tty menu)"
