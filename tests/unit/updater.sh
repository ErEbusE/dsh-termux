#!/usr/bin/env bash
# Offline mock E2E tests for scripts/update.sh.
set -euo pipefail

# shellcheck disable=SC2034
UNIT_NAME="updater"
# shellcheck source=./helpers.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/helpers.sh"

unit_make_mock_env "$TMP/mock"
NODE_PIN="$(tr -d '[:space:]' < "$REPO/NODE_VERSION")"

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
cp "$REPO/lib/update-help.sh" "$U_FROM/lib/update-help.sh"
cp "$REPO/lib/changelog.mjs" "$U_FROM/lib/changelog.mjs"
cp "$REPO/scripts/update.sh" "$U_FROM/scripts/update.sh"
printf '9.9.9-test\n' > "$U_FROM/VERSION"
cp "$REPO/NODE_VERSION" "$U_FROM/NODE_VERSION"
cat > "$U_FROM/CHANGELOG.md" <<'MCLOG'
## v9.9.10-test (2026-12-25)

### 新特性

- **新增跨版本更新日志摘要**：
  - 子条目不应出现在精简摘要中。

### 升级提示

- 重启 `dsh web` 后生效。

## v9.9.9-test (2026-12-24)

### 修复

- 初始测试版本。
MCLOG

cat > "$U_FROM/CHANGELOG.en.md" <<'MCLOGEN'
## v9.9.10-test (2026-12-25)

### Features

- **Cross-version changelog summary added**:
  - Sub-bullet detail should stay out of compact summaries.

### Upgrade Notes

- Restart `dsh web` to apply.

## v9.9.9-test (2026-12-24)

### Fixes

- Initial test release.
MCLOGEN

cp "$U_FROM"/lib/* "$U_RT/lib/"
cp "$U_FROM/scripts/update.sh" "$U_RT/scripts/"
cp "$U_FROM/patches/apply.mjs" "$U_FROM/patches/rules.mjs" "$U_FROM/patches/compat-v2.patch" "$U_RT/patches/"
cp "$U_FROM/VERSION" "$U_RT/VERSION"
cp "$U_FROM/NODE_VERSION" "$U_RT/NODE_VERSION"
cp "$U_FROM/CHANGELOG.md" "$U_RT/CHANGELOG.md"
cp "$U_FROM/CHANGELOG.en.md" "$U_RT/CHANGELOG.en.md"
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

# 11a. A pre-split updater copies only known lib files during self-upgrade.
cp -R "$U_RT" "$TMP/no-help"
rm "$TMP/no-help/lib/update-help.sh"
u_check_out="$(PATH="$U_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$TMP/no-help" DSH_BIN_DIR="$U_BIN" \
  bash "$TMP/no-help/scripts/update.sh" check)"
grep -qF 'v9.9.9-test' <<< "$u_check_out" || fail "update.sh check missing v9.9.9-test: $u_check_out"
grep -qF 'up to date' <<< "$u_check_out" || fail "update.sh check missing up to date: $u_check_out"
grep -qF "$DSH_NODE_VERSION_REQ" <<< "$u_check_out" || fail "update.sh check missing Node requirement ($DSH_NODE_VERSION_REQ): $u_check_out"
grep -qF '0.3.0-test' <<< "$u_check_out" || fail "update.sh check missing 0.3.0-test: $u_check_out"
grep -qF '(installed)' <<< "$u_check_out" || fail "update.sh check missing (installed) badge: $u_check_out"

# 11b. Identical updater files do not prove the app was patched.
u_target="app/node_modules/@deepseek-ai/dsh-mock/lib/index.js"
PATH="$U_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$U_RT" DSH_BIN_DIR="$U_BIN" \
  bash "$U_RT/scripts/update.sh" patches --from "$U_FROM" >/dev/null
grep -qF dsh-mock-marker "$U_RT/$u_target" || fail "skipped first application"
u_same_out="$(PATH="$U_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$U_RT" DSH_BIN_DIR="$U_BIN" \
  bash "$U_RT/scripts/update.sh" patches --from "$U_FROM")"
grep -qF 'already current' <<< "$u_same_out" || fail "update.sh patches should report already current: $u_same_out"
if grep -qF "What's New" <<< "$u_same_out"; then
  fail "update.sh patches printed What's New when already current: $u_same_out"
fi

# An automatic refresh can install new machinery, then hit EOF before npm runs.
(
  export DSH_RUNTIME_DIR="$TMP/auto" DSH_BIN_DIR="$TMP/auto-bin" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC"
  cp -R "$U_RT" "$DSH_RUNTIME_DIR"
  printf '9.9.8-test\n' > "$DSH_RUNTIME_DIR/VERSION"
  cp -R "$U_FROM" "$TMP/new"
  sed -i 's/; \/\/ dsh-mock-marker/; \/\/ dsh-mock-marker-new/' "$TMP/new/patches/rules.mjs"
  tar -czf "$TMP/dsh-termux-patches.tar.gz" -C "$TMP/new" lib scripts patches VERSION NODE_VERSION CHANGELOG{,.en}.md
  (cd "$TMP" && sha256sum dsh-termux-patches.tar.gz > SHA256SUMS)
  mkdir "$TMP/auto-tools"
  cat > "$TMP/auto-tools/curl" <<'CURL'
#!/bin/sh
while [ "$#" -gt 0 ]; do
  case "$1" in
    -o) shift; out="$1" ;;
    */download/*) cp "$TMPDIR/${1##*/}" "$out" && printf 200; exit ;;
  esac
  shift
done
printf 'https://github.com/ErEbusE/dsh-termux/releases/tag/v9.9.9-test'
CURL
  chmod +x "$TMP/auto-tools/curl"
  export PATH="$TMP/auto-tools:$U_TOOLS:$PATH"
  upd="$DSH_RUNTIME_DIR/scripts/update.sh"
  file="$DSH_RUNTIME_DIR/$u_target"
  if bash "$upd" </dev/null >"$TMP/auto.log" 2>&1; then fail "accepted EOF"; fi
  grep -q 'Unexpected EOF' "$TMP/auto.log" || fail "did not reach menu"
  cmp "$TMP/new/patches/rules.mjs" "$DSH_RUNTIME_DIR/patches/rules.mjs" || fail "refresh failed"
  if grep -q 'marker-new' "$file"; then fail "fixture already patched"; fi
  bash "$upd" patches >/dev/null
  grep -q 'marker-new' "$file" || fail "skipped application after interrupted refresh"
  printf 'const x = 1;\n' > "$file"
  bash "$upd" patches >/dev/null
  grep -q 'marker-new' "$file" || fail "ignored replaced target"
  bash "$upd" patches --from "$U_FROM" >/dev/null
  grep -q 'dsh-mock-marker$' "$file" || fail "ignored same-version rule change"
  printf '{' > "$DSH_RUNTIME_DIR/app/.dsh-termux-patches/manifest.json"
  if bash "$upd" -v 0.3.0-test -y >"$TMP/auto.log" 2>&1; then fail "ignored corrupt manifest"; fi
  grep -q 'npm install was not started' "$TMP/auto.log" || fail "did not stop before npm"
)

# 11c. update.sh patches --from (bumped VERSION -> applies patch & verifies marker)
rm "$U_RT/lib/update-help.sh"
printf '9.9.10-test\n' > "$U_FROM/VERSION"
u_bump_out="$(PATH="$U_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$U_RT" DSH_BIN_DIR="$U_BIN" DSH_LANG=zh \
  bash "$U_RT/scripts/update.sh" patches --from "$U_FROM")"
grep -qF 'applied 1, skipped 0 (1 markers verified)' <<< "$u_bump_out" \
  || fail "update.sh patches missing compact summary: $u_bump_out"
grep -qF 'dsh-mock-marker' "$U_RT/app/node_modules/@deepseek-ai/dsh-mock/lib/index.js" \
  || fail "update.sh patches did not apply mock-fix.patch"
[ "$(tr -d '[:space:]' < "$U_RT/VERSION")" = "9.9.10-test" ] || fail "update.sh patches did not update VERSION"
cmp "$U_FROM/lib/update-help.sh" "$U_RT/lib/update-help.sh" || fail "missing renderer after patch update"
grep -qF "What's New · dsh-termux (v9.9.9-test -> v9.9.10-test)" <<< "$u_bump_out" \
  || fail "update.sh patches missing What's New section: $u_bump_out"
grep -qF '新增跨版本更新日志摘要' <<< "$u_bump_out" \
  || fail "update.sh patches missing highlight text: $u_bump_out"
if grep -qF '子条目不应出现在精简摘要中' <<< "$u_bump_out"; then
  fail "update.sh patches leaked sub-bullet detail in summary: $u_bump_out"
fi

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

# 11f. Behavioral TTY smoke for help & unknown-option errors (no pixel/RGB assertions)
python3 - "$REPO/scripts/update.sh" "$REPO/packaging/install.sh" "$TMP/no-help/scripts/update.sh" <<'PY' || fail "TTY help/error smoke failed"
import fcntl, os, pty, re, struct, subprocess, sys, termios

upd, inst, legacy = sys.argv[1:]
ansi_re = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]")

def run_tty(cmd, cols=80, **extra):
    m, s = pty.openpty()
    fcntl.ioctl(m, termios.TIOCSWINSZ, struct.pack("HHHH", 40, cols, 0, 0))
    env = os.environ.copy()
    env.update({"TERM": "xterm-256color", "COLORTERM": "truecolor", "COLUMNS": str(cols)})
    env.pop("NO_COLOR", None)
    env.update(extra)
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
    if "\x1b]8;;https://" in raw:
        assert "\x1b[4m" not in raw, f"{cmd} underlines wrapped links"
    plain = ansi_re.sub("", raw)
    return rc, plain

for args in (["-h"], ["help"]):
    rc, plain = run_tty(["bash", upd, *args])
    assert rc == 0, f"update.sh {args} rc={rc}"
    assert "Updater Help" in plain, f"update.sh {args} missing Updater Help header"
    assert "\n# " not in plain, f"update.sh {args} leaked raw comment prefix"
    for tok in ("node", "patches", "check", "notes", "--tag", "--version", "--from", "--since", "--all", "--force"):
        assert tok in plain, f"update.sh {args} missing {tok}"

for args, token in [([], "--tag"), (["notes"], "--since")]:
    for cols in (36, 100):
        rc, styled = run_tty(["bash", upd, *args, "-h"], cols, DSH_CMD_NAME="dsh-staging")
        assert rc == 0 and "Updater Help" in styled and token in styled and "dsh-staging" in styled, styled
    rc, fallback = run_tty(["bash", legacy, *args, "-h"], DSH_CMD_NAME="dsh-staging")
    assert rc == 0 and "Updater Help" not in fallback and token in fallback and "dsh-staging" in fallback, fallback
    rc, plain = run_tty(["bash", upd, *args, "-h"], DSH_CMD_NAME="dsh-staging", NO_COLOR="1")
    assert rc == 0 and plain == fallback, plain

rc, plain = run_tty(["bash", inst, "-h"])
assert rc == 0, f"install.sh -h rc={rc}"
assert "Installer Help" in plain, "install.sh -h missing Installer Help header"
assert "--no-modify-path" in plain, "install.sh -h missing --no-modify-path"

rc, plain = run_tty(["bash", upd, "--unknown-flag"])
assert rc == 1, f"update.sh --unknown-flag expected rc=1, got {rc}"
assert "unknown option" in plain and "update -h" in plain, f"update.sh error text: {plain}"

rc, plain = run_tty(["bash", inst, "--unknown-flag"])
assert rc == 1, f"install.sh --unknown-flag expected rc=1, got {rc}"
assert "unknown option" in plain and "install.sh -h" in plain, f"install.sh error text: {plain}"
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

# Build mock Node .tar.xz archives (vulnerable 26.15.0, valid 26.15.1, valid NODE_PIN)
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
    "DSH_RUNTIME_DIR": rt, "DSH_BIN_DIR": bdir, "DSH_LANG": "zh",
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

# 11j. Reliability regressions: bad patch, read-only check, missing npm, node-only, downgrade, legacy v2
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
for rel in VERSION lib/common.sh scripts/update.sh patches/rules.mjs app/.dsh-termux-patches/manifest.json app/node_modules/@deepseek-ai/dsh-mock/lib/index.js; do
  cmp "$U_RT/$rel" "$FAIL_PATCH_RT/$rel" || fail "failed patch changed $rel"
done
if PATH="$U_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$FAIL_PATCH_RT" DSH_BIN_DIR="$U_BIN" \
  bash "$FAIL_PATCH_RT/scripts/update.sh" patches --from "$FAIL_PATCH_SRC" >"$TMP/retry" 2>&1; then
  fail "retry of failed patch falsely reported success"
fi
grep -qF 'version drift' "$TMP/retry" || fail "retry did not attempt the same patch"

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

# --- 14a. auto_refresh_machinery must NOT downgrade a newer local VERSION (9.9.9 > v3.1.3)
U_AHEAD_RT="$TMP/upd-ahead-rt"
cp -R "$U_RT" "$U_AHEAD_RT"
printf '9.9.9\n' > "$U_AHEAD_RT/VERSION"
U_AHEAD_TOOLS="$TMP/upd-ahead-tools"
mkdir -p "$U_AHEAD_TOOLS"
cp "$U_TOOLS/patchelf" "$U_TOOLS/uname" "$U_AHEAD_TOOLS/"
cat > "$U_AHEAD_TOOLS/curl" <<'ACURL'
#!/bin/sh
printf 'https://github.com/ErEbusE/dsh-termux/releases/tag/v3.1.3'
ACURL
chmod +x "$U_AHEAD_TOOLS/curl"
u_ahead_out="$(PATH="$U_AHEAD_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$U_AHEAD_RT" DSH_BIN_DIR="$U_BIN" \
  bash "$U_AHEAD_RT/scripts/update.sh" -v 0.3.0-test -y 2>&1)"
grep -qF 'ahead of latest (v9.9.9 > v3.1.3)' <<< "$u_ahead_out" \
  || fail "auto_refresh_machinery did not skip older remote release: $u_ahead_out"
[ "$(tr -d '[:space:]' < "$U_AHEAD_RT/VERSION")" = "9.9.9" ] \
  || fail "auto_refresh_machinery downgraded local VERSION from 9.9.9!"

# --- 14b. update.sh interactive menu EOF error message -----------------------
eof_rc=0
eof_err="$(PATH="$U_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$U_RT" DSH_BIN_DIR="$U_BIN" DSH_UPDATER_REFRESHED=1 \
  bash "$U_RT/scripts/update.sh" < /dev/null 2>&1 >/dev/null)" || eof_rc=$?
[ "$eof_rc" -ne 0 ] || fail "update.sh interactive menu succeeded on EOF"
grep -qF 'EOF' <<< "$eof_err" || fail "update.sh interactive menu missing EOF message: $eof_err"

# --- 14c. validate_patch_set rejects syntax error in staged rules.mjs --------
U_BADRULES="$TMP/upd-badrules"
cp -R "$U_FROM" "$U_BADRULES"
printf 'export const PATCH_RULES = [ ( ;\n' > "$U_BADRULES/patches/rules.mjs"
printf '9.9.20-bad\n' > "$U_BADRULES/VERSION"
bad_rules_rc=0
PATH="$U_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$U_RT" DSH_BIN_DIR="$U_BIN" \
  bash "$U_RT/scripts/update.sh" patches --from "$U_BADRULES" >/dev/null 2>&1 || bad_rules_rc=$?
[ "$bad_rules_rc" -ne 0 ] || fail "validate_patch_set accepted staged rules.mjs with syntax error"

# --- 14c2. validate_patch_set fails closed when no executable Node is available
NO_NODE_BIN="$TMP/no-node-bin"
mkdir -p "$NO_NODE_BIN"
for tool in bash cat awk grep sed tr head mkdir rm; do
  tpath="$(command -v "$tool" || true)"
  [ -n "$tpath" ] && ln -sf "$tpath" "$NO_NODE_BIN/$tool"
done
no_node_rc=0
(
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

# --- 14e. `update.sh notes` and dual-track post-update summary ---------------
u_notes_local="$(PATH="$U_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$U_RT" DSH_BIN_DIR="$U_BIN" \
  bash "$U_RT/scripts/update.sh" notes --lang zh)"
grep -qF 'v9.9.10-test' <<< "$u_notes_local" || fail "update.sh notes missing v9.9.10-test: $u_notes_local"
grep -qF '子条目不应出现在精简摘要中' <<< "$u_notes_local" || fail "update.sh notes full mode missing sub-bullet: $u_notes_local"
for glyph in '◆' '▸' '•' '›' '!'; do
  grep -qF "$glyph" <<< "$u_notes_local" || fail "update.sh notes missing styled glyph '$glyph': $u_notes_local"
done
u_notes_help="$(bash "$U_RT/scripts/update.sh" notes -h 2>&1)"
grep -qF -- '--since' <<< "$u_notes_help" && grep -qF -- '--lang' <<< "$u_notes_help" \
  || fail "update.sh notes -h missing notes flags: $u_notes_help"
if grep -qF -- '--from' <<< "$u_notes_help"; then
  fail "update.sh notes -h leaked unrelated --from flag: $u_notes_help"
fi
u_node_help="$(bash "$U_RT/scripts/update.sh" node -h 2>&1)"
grep -qF -- '--from' <<< "$u_node_help" || fail "update.sh node -h missing --from flag: $u_node_help"
if grep -qF -- '--since' <<< "$u_node_help"; then
  fail "update.sh node -h leaked unrelated --since flag: $u_node_help"
fi
if grep -qE '^## |^### |\*\*' <<< "$u_notes_local"; then
  fail "update.sh notes leaked raw markdown markers: $u_notes_local"
fi
if grep -q $'\x1b\[' <<< "$u_notes_local"; then
  fail "update.sh notes leaked ANSI escape sequences to pipe: $u_notes_local"
fi

# Locale priority: Android getprop (zh-CN) beats LANG=en_US.UTF-8; DSH_LANG & --lang override getprop
U_LOC_TOOLS="$TMP/upd-loc-tools"
mkdir -p "$U_LOC_TOOLS"
cp "$U_TOOLS/patchelf" "$U_TOOLS/uname" "$U_TOOLS/curl" "$U_LOC_TOOLS/"
printf '#!/bin/sh\necho "zh-CN"\n' > "$U_LOC_TOOLS/getprop"
chmod +x "$U_LOC_TOOLS/getprop"
u_notes_gp="$(PATH="$U_LOC_TOOLS:$PATH" LANG="en_US.UTF-8" LC_ALL="en_US.UTF-8" DSH_LANG="" \
  TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" DSH_RUNTIME_DIR="$U_RT" DSH_BIN_DIR="$U_BIN" \
  bash "$U_RT/scripts/update.sh" notes)"
grep -qF '新增跨版本更新日志摘要' <<< "$u_notes_gp" || fail "getprop zh-CN did not beat LANG=en_US.UTF-8: $u_notes_gp"
u_notes_en_flag="$(PATH="$U_LOC_TOOLS:$PATH" LANG="en_US.UTF-8" DSH_LANG="" \
  TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" DSH_RUNTIME_DIR="$U_RT" DSH_BIN_DIR="$U_BIN" \
  bash "$U_RT/scripts/update.sh" notes --lang en)"
grep -qF 'Cross-version changelog summary added' <<< "$u_notes_en_flag" || fail "--lang en did not override getprop: $u_notes_en_flag"
u_notes_en_env="$(PATH="$U_LOC_TOOLS:$PATH" DSH_LANG="en" \
  TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" DSH_RUNTIME_DIR="$U_RT" DSH_BIN_DIR="$U_BIN" \
  bash "$U_RT/scripts/update.sh" notes)"
grep -qF 'Cross-version changelog summary added' <<< "$u_notes_en_env" || fail "DSH_LANG=en did not override getprop: $u_notes_en_env"

# Upstream `update.sh notes dsh` consuming cached/compiled UPSTREAM_CHANGELOG*.md + offline URL fallback
U_UP_RT="$TMP/upd-up-rt"
rm -rf "$U_UP_RT"
cp -R "$U_RT" "$U_UP_RT"
cat > "$U_UP_RT/UPSTREAM_CHANGELOG.md" <<'UPMD'
## v0.4.0-alpha.1 (2026-12-23)

### 新增功能

- 新增辅助模型配置。

## v0.3.0-rc.5 (2026-12-23)

### 体验优化

- 优化参数兼容性。
UPMD
cat > "$U_UP_RT/UPSTREAM_CHANGELOG.en.md" <<'UPMDEN'
## v0.4.0-alpha.1 (2026-12-23)

### New Features

- Add auxiliary model configuration.

## v0.3.0-rc.5 (2026-12-23)

### Improvements

- Improve flag compatibility.
UPMDEN
u_notes_dsh_zh="$(PATH="$U_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$U_UP_RT" DSH_BIN_DIR="$U_BIN" DSH_UPSTREAM_NOTES_OFFLINE=1 \
  bash "$U_UP_RT/scripts/update.sh" notes dsh --since 0.3.0-rc.4 --lang zh)"
grep -qF '新增辅助模型配置' <<< "$u_notes_dsh_zh" && grep -qF '优化参数兼容性' <<< "$u_notes_dsh_zh" \
  || fail "notes dsh --since zh missing expected versions: $u_notes_dsh_zh"
u_notes_dsh_en="$(PATH="$U_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$U_UP_RT" DSH_BIN_DIR="$U_BIN" DSH_UPSTREAM_NOTES_OFFLINE=1 \
  bash "$U_UP_RT/scripts/update.sh" notes dsh -v 0.4.0-alpha.1 --lang en)"
grep -qF 'Add auxiliary model configuration.' <<< "$u_notes_dsh_en" \
  || fail "notes dsh -v en missing expected bullet: $u_notes_dsh_en"
rm -f "$U_UP_RT/UPSTREAM_CHANGELOG.md" "$U_UP_RT/UPSTREAM_CHANGELOG.en.md"
u_notes_dsh_off="$(PATH="$U_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$U_UP_RT" DSH_BIN_DIR="$U_BIN" DSH_UPSTREAM_NOTES_OFFLINE=1 \
  bash "$U_UP_RT/scripts/update.sh" notes dsh -v 0.4.0-alpha.1)"
grep -qF 'https://github.com/deepseek-ai/deepseek-harness/releases/tag/dsh-v0.4.0-alpha.1' <<< "$u_notes_dsh_off" \
  || fail "notes dsh offline fallback missing GitHub release URL: $u_notes_dsh_off"

# TTY styled notes check (colors enabled on PTY, clean hierarchy)
python3 - "$U_RT/scripts/update.sh" "$U_RT" "$U_BIN" "$U_TOOLS:$PATH" "$M_GLIBC" "$TMP" <<'PY' || fail "TTY styled notes check failed"
import fcntl, os, pty, re, struct, subprocess, sys, termios

upd, rt, bdir, path_env, glibc, tmpdir = sys.argv[1:]
ansi_re = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]")
m, s = pty.openpty()
fcntl.ioctl(m, termios.TIOCSWINSZ, struct.pack("HHHH", 40, 80, 0, 0))
env = os.environ.copy()
env.update({
    "PATH": path_env, "GLIBC_PREFIX": glibc, "TMPDIR": tmpdir,
    "DSH_RUNTIME_DIR": rt, "DSH_BIN_DIR": bdir, "DSH_LANG": "zh",
    "TERM": "xterm-256color", "COLORTERM": "truecolor", "COLUMNS": "80",
})
env.pop("NO_COLOR", None)
p = subprocess.Popen(["bash", upd, "notes"], stdin=s, stdout=s, stderr=s, env=env)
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
plain = ansi_re.sub("", raw)
assert rc == 0, f"TTY update.sh notes rc={rc}: {plain}"
assert "\x1b[" in raw, "TTY update.sh notes missing ANSI colors"
assert "v9.9.10-test" in plain and "子条目不应出现在精简摘要中" in plain, f"unexpected TTY notes: {plain}"
PY

# Missing CHANGELOG.md + offline curl gives actionable hint and releases URL
U_NO_CL_RT="$TMP/upd-no-cl"
rm -rf "$U_NO_CL_RT"
cp -R "$U_RT" "$U_NO_CL_RT"
rm -f "$U_NO_CL_RT/CHANGELOG.md" "$U_NO_CL_RT/CHANGELOG.en.md"
U_NO_CL_TOOLS="$TMP/upd-no-cl-tools"
mkdir -p "$U_NO_CL_TOOLS"
cp "$U_TOOLS/patchelf" "$U_TOOLS/uname" "$U_NO_CL_TOOLS/"
printf '#!/bin/sh\nexit 22\n' > "$U_NO_CL_TOOLS/curl"
chmod +x "$U_NO_CL_TOOLS/curl"
no_cl_rc=0
no_cl_out="$(PATH="$U_NO_CL_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$U_NO_CL_RT" DSH_BIN_DIR="$U_BIN" \
  bash "$U_NO_CL_RT/scripts/update.sh" notes 2>&1)" || no_cl_rc=$?
[ "$no_cl_rc" -ne 0 ] || fail "update.sh notes unexpectedly succeeded without CHANGELOG.md offline"
grep -qF 'update patches --force' <<< "$no_cl_out" || fail "missing self-heal hint: $no_cl_out"
grep -qF 'github.com/ErEbusE/dsh-termux/releases' <<< "$no_cl_out" || fail "missing releases URL: $no_cl_out"

u_notes_since="$(PATH="$U_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$U_RT" DSH_BIN_DIR="$U_BIN" DSH_LANG=zh \
  bash "$U_RT/scripts/update.sh" notes --since 9.9.9-test)"
grep -qF 'v9.9.10-test' <<< "$u_notes_since" || fail "update.sh notes --since missing v9.9.10-test: $u_notes_since"
if grep -qF '初始测试版本' <<< "$u_notes_since"; then
  fail "update.sh notes --since included excluded older version: $u_notes_since"
fi

# Post-update dual output in cmd_dsh (local What's New + zero-network upstream compare link)
U_DUAL_RT="$TMP/upd-dual"
rm -rf "$U_DUAL_RT"
cp -R "$U_RT" "$U_DUAL_RT"
printf 'const x = 1;\n' > "$U_DUAL_RT/app/node_modules/@deepseek-ai/dsh-mock/lib/index.js"
rm -rf "$U_DUAL_RT/app/.dsh-termux-patches"
cat > "$U_DUAL_RT/node/bin/node" <<'DUALNODE'
#!/bin/sh
if [ "${1:-}" = "--version" ]; then
  echo "v24.23.0"
elif [ "${1:-}" = "--expose-internals" ]; then
  cat "${DSH_FAKE_VER_FILE:-/dev/null}" 2>/dev/null || echo "0.3.0-rc.4"
elif [ "${1:-}" = "-e" ]; then
  if [ "$#" -ge 4 ]; then
    python3 -c 'import json,sys; d=json.loads(sys.argv[1]); v=d.get(sys.argv[2]); print(v) if isinstance(v,str) else None' "$3" "$4"
  else
    python3 -c 'import json,sys; d=json.loads(sys.argv[1]); [print(f"{k}\t{v}") for k,v in d.items()]' "$3"
  fi
elif [ "${2:-}" = "view" ]; then
  printf '{"latest":"0.4.0-alpha.1"}\n'
elif [ "${2:-}" = "install" ]; then
  printf '0.4.0-alpha.1\n' > "${DSH_FAKE_VER_FILE}"
fi
DUALNODE
chmod +x "$U_DUAL_RT/node/bin/node"

FAKE_VER_OK="$TMP/dual-ver-ok"
printf '0.3.0-rc.4\n' > "$FAKE_VER_OK"
u_dual_ok="$(PATH="$U_NO_CL_TOOLS:$PATH" TMPDIR="$TMP" GLIBC_PREFIX="$M_GLIBC" \
  DSH_RUNTIME_DIR="$U_DUAL_RT" DSH_BIN_DIR="$U_BIN" \
  DSH_FAKE_VER_FILE="$FAKE_VER_OK" \
  DSH_UPDATER_REFRESHED=1 DSH_UPDATER_REFRESHED_FROM="9.9.9-test" \
  bash "$U_DUAL_RT/scripts/update.sh" -v 0.4.0-alpha.1 -y)"
grep -qF "What's New · dsh-termux (v9.9.9-test -> v9.9.10-test)" <<< "$u_dual_ok" \
  || fail "cmd_dsh missing dsh-termux What's New section: $u_dual_ok"
grep -qF 'compare/dsh-v0.3.0-rc.4...dsh-v0.4.0-alpha.1' <<< "$u_dual_ok" \
  || fail "cmd_dsh missing upstream compare URL: $u_dual_ok"

# --- 14f. Wrapper synchronous launch-time _wrapper-check (snapshot diff) -----
WC_RT="$TMP/wc-rt"
WC_TOOLS="$TMP/wc-tools"
mkdir -p "$WC_RT/lib" "$WC_RT/scripts" "$WC_RT/app/node_modules/@deepseek-ai/dsh" "$WC_TOOLS"
cp "$REPO/lib/common.sh" "$REPO/lib/patches.sh" "$REPO/lib/changelog.mjs" "$WC_RT/lib/"
cp "$REPO/scripts/update.sh" "$WC_RT/scripts/"
printf '9.9.10-test\n' > "$WC_RT/VERSION"
printf '{"version":"0.3.0-test"}\n' > "$WC_RT/app/node_modules/@deepseek-ai/dsh/package.json"
cp "$U_TOOLS/patchelf" "$U_TOOLS/uname" "$WC_TOOLS/"
cat > "$WC_TOOLS/curl" <<'WCCURL'
#!/bin/sh
echo request >> "$DSH_RUNTIME_DIR/requests"
if [ "${MOCK_WC_FAIL:-0}" = "1" ]; then exit 22; fi
write_fmt=""
url=""
while [ $# -gt 0 ]; do
  case "$1" in
    -w) write_fmt="$2"; shift ;;
    http://*|https://*) url="$1" ;;
  esac
  shift
done
case "$url" in
  *releases/latest*)
    if [ "$write_fmt" = "%{redirect_url}" ]; then
      printf 'https://github.com/ErEbusE/dsh-termux/releases/tag/%s' "${MOCK_WC_TAG:-v9.9.11}"
    fi
    ;;
  *dist-tags*)
    printf '%s' "${MOCK_WC_TAGS_JSON}"
    ;;
esac
WCCURL
chmod +x "$WC_TOOLS/curl"

wc_run() {
  PATH="$WC_TOOLS:$PATH" COLUMNS="${MOCK_WC_COLS:-80}" \
    DSH_RUNTIME_DIR="$WC_RT" DSH_APP_DIR="$WC_RT/app" DSH_CMD_NAME="dsh" \
    DSH_RELEASE_LATEST_URL="https://mock.test/releases/latest" \
    DSH_NPM_DIST_TAGS_URL="https://mock.test/dist-tags" \
    MOCK_WC_TAG="${1:-v9.9.11}" MOCK_WC_TAGS_JSON="${2:-}" MOCK_WC_FAIL="${3:-0}" \
    DSH_NO_UPDATE_CHECK="${4:-0}" DSH_UPDATE_CHECK_TTL="${5-0}" \
    bash "$WC_RT/scripts/update.sh" _wrapper-check 2>&1
}

# 1st run: seeds dist-tags silently (no false dsh alert), alerts once for newer dsh-termux
wc_out1="$(wc_run "v9.9.11" '{"latest":"0.3.0-rc.4","next":"0.3.0-rc.5","alpha":"0.4.0-alpha.1"}')"
grep -qF 'dsh-termux' <<< "$wc_out1" && grep -qF 'v9.9.11' <<< "$wc_out1" \
  || fail "_wrapper-check 1st run missing dsh-termux alert: $wc_out1"
if grep -qF '0.4.0-alpha.1' <<< "$wc_out1"; then
  fail "_wrapper-check 1st run should seed dsh dist-tags silently without alerting: $wc_out1"
fi

# 2nd run: identical remote -> silent (remind-once)
wc_out2="$(wc_run "v9.9.11" '{"latest":"0.3.0-rc.4","next":"0.3.0-rc.5","alpha":"0.4.0-alpha.1"}')"
[ -z "$wc_out2" ] || fail "_wrapper-check 2nd run should be silent (remind-once), got: $wc_out2"

# 3rd run: alpha bumps -> narrow-screen 2-line alert with channel and new version
wc_out3="$(MOCK_WC_COLS=44 wc_run "v9.9.11" '{"latest":"0.3.0-rc.4","next":"0.3.0-rc.5","alpha":"0.4.0-alpha.2"}')"
grep -qF 'dsh alpha -> 0.4.0-alpha.2' <<< "$wc_out3" \
  || fail "_wrapper-check 3rd run missing narrow alpha alert: $wc_out3"
grep -qF 'run: dsh update -t alpha' <<< "$wc_out3" \
  || fail "_wrapper-check 3rd run missing actionable command: $wc_out3"

# 4th run: same alpha -> silent
wc_out4="$(wc_run "v9.9.11" '{"latest":"0.3.0-rc.4","next":"0.3.0-rc.5","alpha":"0.4.0-alpha.2"}')"
[ -z "$wc_out4" ] || fail "_wrapper-check 4th run should be silent, got: $wc_out4"

# Bumping a channel to the already-installed version (0.3.0-test) stays silent
wc_out5="$(wc_run "v9.9.11" '{"latest":"0.3.0-test","next":"0.3.0-rc.5","alpha":"0.4.0-alpha.2"}')"
[ -z "$wc_out5" ] || fail "_wrapper-check should stay silent when tag matches installed version: $wc_out5"

# Failing curl exits 0 silently
: > "$WC_RT/requests"
wc_out6="$(wc_run "v9.9.11" '{}' 1)"
[ -z "$wc_out6" ] || fail "_wrapper-check should be silent on network failure: $wc_out6"
[ "$(wc -l < "$WC_RT/requests")" -eq 2 ] || fail "TTL=0 skipped a check"
: > "$WC_RT/requests"

# DSH_NO_UPDATE_CHECK=1 skips without creating alert
wc_out7="$(wc_run "v9.9.99" '{"latest":"0.9.0","next":"0.9.0","alpha":"0.9.0"}' 0 1)"
[ -z "$wc_out7" ] || fail "_wrapper-check ignored DSH_NO_UPDATE_CHECK=1: $wc_out7"

wc_run "v9.9.99" '{}' 0 0 "" >/dev/null
[ ! -s "$WC_RT/requests" ] || fail "disabled check or failure backoff issued requests"
printf 'CHECKED_AT=%s\nCHECK_FAILED=1\n' "$(($(date +%s) - 301))" > "$WC_RT/.update-check"
wc_run "v9.9.11" '{"latest":"0.3.0-test"}' 0 0 "" >/dev/null
[ -s "$WC_RT/requests" ] || fail "failure backoff did not expire"
: > "$WC_RT/requests"
printf 'CHECKED_AT=%s\n' "$(($(date +%s) - 21500))" > "$WC_RT/.update-check"
wc_run "v9.9.11" '{}' 0 0 "" >/dev/null
[ ! -s "$WC_RT/requests" ] || fail "default TTL did not cache a successful check"
printf 'CHECKED_AT=%s\n' "$(($(date +%s) - 21601))" > "$WC_RT/.update-check"
wc_run "v9.9.11" '{}' 0 0 "" >/dev/null
[ -s "$WC_RT/requests" ] || fail "six-hour TTL did not expire"

unset DSH_PATCH_NODE
echo "OK: scripts/update.sh offline mock E2E (check read-only, Node patch engine, self-update, TTY reload, downgrade guard, node SHA-256/auto-upgrade, floor guard, staging isolation, EOF, rules validation, notes, dual-track changelog & _wrapper-check)"
