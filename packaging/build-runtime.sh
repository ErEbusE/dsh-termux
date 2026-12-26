#!/data/data/com.termux/files/usr/bin/bash
# build-runtime.sh — build a dsh-termux runtime directory on arm64 Linux.
#
# Intended to run on an arm64 (aarch64) glibc Linux host (e.g. GitHub Actions
# ubuntu-24.04-arm) to produce a self-contained runtime that can be shipped and
# installed on Termux. It:
#   1. fetches the official Node.js linux-arm64 binary into $RUNTIME_DIR/node,
#   2. npm-installs dsh (with --ignore-scripts) into $RUNTIME_DIR/app,
#   3. applies the Android patches (DSH_PATCH_SET from lib/patches.sh)
#      to the installed libs and verifies the patch markers are present,
#   4. does a boot smoke test.
#
# On the build host (arm64 glibc) node runs directly and ships in the tarball
# in its pristine state; on the Termux device install.sh points its ELF
# interpreter at Termux's glibc loader and writes the direct-exec `bin/dsh`
# wrapper plus the `bin/dsh-open` $BROWSER opener, so this script does not
# touch any of that.
#
# Usage:
#   bash packaging/build-runtime.sh                        # defaults
#   DSH_NODE_VERSION=24.24.0 bash packaging/build-runtime.sh
#   DSH_DSH_VERSION=@deepseek-ai/dsh@next bash packaging/build-runtime.sh
#
# Env:
#   DSH_RUNTIME_DIR   where the runtime is built (default ./dsh-termux)
#   DSH_NODE_VERSION  node version to fetch (default: NODE_VERSION file)
#   DSH_DSH_VERSION   dsh npm spec to install (default: DSH_VERSION file, else @deepseek-ai/dsh@latest)
#   DSH_SOURCE_TREE   build FROM SOURCE instead of npm: path to an upstream
#                     checkout that has already been built and packed (see
#                     stage_from_source below). Ignored when unset, which is
#                     what every stable release does.
set -euo pipefail

BASE_DIR="$(cd "$(dirname "$0")/.." && pwd)"
PATCHES="$BASE_DIR/patches"
# shellcheck source=../lib/common.sh
source "$BASE_DIR/lib/common.sh"
# shellcheck source=../lib/patches.sh
source "$BASE_DIR/lib/patches.sh"

RUNTIME_DIR="${DSH_RUNTIME_DIR:-$BASE_DIR/dsh-termux}"
# Node 版本单一事实源: 仓库根 NODE_VERSION 文件 (DSH_NODE_VERSION 仍可覆盖)。
NODE_VERSION="${DSH_NODE_VERSION:-$(tr -d '[:space:]' < "$BASE_DIR/NODE_VERSION" 2>/dev/null || true)}"
[ -n "$NODE_VERSION" ] || { echo "!! NODE_VERSION file missing/empty at $BASE_DIR/NODE_VERSION" >&2; exit 1; }
if ! node_ver_err="$(validate_node_version "$NODE_VERSION")"; then
  echo "!! Unsupported Node.js version '${NODE_VERSION}' (required: ${DSH_NODE_VERSION_REQ})." >&2
  [ -n "$node_ver_err" ] && echo "$node_ver_err" >&2
  exit 1
fi
NODE_VERSION="${NODE_VERSION#v}"
# dsh 目标 spec 单一事实源: 仓库根 DSH_VERSION 文件 (DSH_DSH_VERSION 仍可覆盖)。
DSH_VERSION_FILE="$(tr -d '[:space:]' < "$BASE_DIR/DSH_VERSION" 2>/dev/null || true)"
DSH_VERSION="${DSH_DSH_VERSION:-${DSH_VERSION_FILE:-@deepseek-ai/dsh@latest}}"
SOURCE_TREE="${DSH_SOURCE_TREE:-}"

NODE_ROOT="$RUNTIME_DIR/node"
NODE_BIN="$NODE_ROOT/bin/node"
APP_DIR="$RUNTIME_DIR/app"

ARCH="$(uname -m)"
if [ "$ARCH" != "aarch64" ] && [ "$ARCH" != "arm64" ]; then
  echo "!! build-runtime.sh must run on arm64 (got $ARCH)." >&2
  exit 1
fi

echo "==> [build] dsh-termux runtime build"
echo "    runtime dir : $RUNTIME_DIR"
echo "    node version: $NODE_VERSION"
if [ -n "$SOURCE_TREE" ]; then
  echo "    dsh source  : $SOURCE_TREE (packed tarballs, not npm)"
else
  echo "    dsh version : $DSH_VERSION"
fi
echo "    arch        : $ARCH"

# Fast support-floor pre-check for exact npm versions before fetching Node.
if [ -z "$SOURCE_TREE" ]; then
  _pre_spec_ver="$(dsh_spec_version "$DSH_VERSION" || true)"
  if [ -n "$_pre_spec_ver" ] && _dsh_semver_parts "$_pre_spec_ver" >/dev/null 2>&1; then
    _pre_floor_rc=0; dsh_version_below_floor "$_pre_spec_ver" || _pre_floor_rc=$?
    if [ "$_pre_floor_rc" = "0" ]; then
      dsh_floor_refusal "$_pre_spec_ver" "build"
      exit 1
    fi
  fi
fi

# --- 1. Node ----------------------------------------------------------------
fetch_node() {
  local dl_root dl archive_name staged="$RUNTIME_DIR/node.new.$$"
  dl_root="${TMPDIR:-$RUNTIME_DIR}"
  mkdir -p "$dl_root" "$RUNTIME_DIR"
  dl="$(mktemp -d "$dl_root/dsh-node-dl.XXXXXXXX")"
  archive_name="$(dsh_node_archive_name "$NODE_VERSION")"
  echo "==> Downloading & verifying Node.js ${NODE_VERSION} (linux-arm64) ..."
  if ! dsh_download_and_verify_node "$NODE_VERSION" "$dl"; then
    rm -rf "$dl"
    exit 1
  fi
  if ! dsh_stage_and_swap_node "$dl" "$dl/$archive_name" "$NODE_VERSION" "$staged" "$NODE_ROOT" 1; then
    rm -rf "$dl"
    exit 1
  fi
  rm -rf "$dl"
}

installed_ver=""
if [ -x "$NODE_BIN" ]; then
  installed_ver="$("$NODE_BIN" --version 2>/dev/null || true)"
fi
if [ -n "$installed_ver" ] && [[ "$installed_ver" == *"v${NODE_VERSION}"* ]]; then
  echo "    Node.js $installed_ver already present."
else
  echo "    Node: ${installed_ver:-none} -> fetching v${NODE_VERSION}"
  fetch_node
fi
NODE_BIN="$NODE_ROOT/bin/node"
NPM_CLI="$NODE_ROOT/lib/node_modules/npm/bin/npm-cli.js"

# --- 2. install dsh ---------------------------------------------------------
mkdir -p "$APP_DIR"
cd "$APP_DIR"
if [ ! -f package.json ]; then
  "$NODE_BIN" "$NPM_CLI" init -y >/dev/null 2>&1
fi
# npm's arborist OOMs at the ~2GB default V8 heap when resolving dsh's
# ~60-dependency tree on arm64 hosts (verified on-device); give it 4GB.
export NODE_OPTIONS="${NODE_OPTIONS:+$NODE_OPTIONS }--max-old-space-size=4096"

# Full support-floor guard for npm builds (resolves dist-tags via registry).
if [ -z "$SOURCE_TREE" ]; then
  if ! DSH_TARGET_VERSION="$(dsh_resolve_target_version "$DSH_VERSION" "$NODE_BIN" "$NPM_CLI")"; then
    echo "!! Cannot resolve DSH_DSH_VERSION='$DSH_VERSION' to a single @deepseek-ai/dsh version." >&2
    exit 1
  fi
  _floor_rc=0; dsh_version_below_floor "$DSH_TARGET_VERSION" || _floor_rc=$?
  case "$_floor_rc" in
    0)
      dsh_floor_refusal "$DSH_TARGET_VERSION" "build"
      exit 1 ;;
    1) ;;
    *)
      echo "!! Resolved target '$DSH_TARGET_VERSION' is not a comparable version." >&2
      exit 1 ;;
  esac
  DSH_VERSION="@deepseek-ai/dsh@$DSH_TARGET_VERSION"
  echo "    resolved dsh: $DSH_VERSION"
fi

# Install every first-party package from tarballs the upstream checkout packed,
# and let the registry serve everything else. This mirrors what upstream's own
# release:verify-packed-install does, and for the same reason: a source tree can
# be AHEAD of npm, so its packages' mutual version ranges may not resolve
# against the registry at all. Naming each one as a file: dependency pins the
# closure to exactly what was built.
#
# The vendored framework packs as a separate family and is declared as a peer,
# so it has to be present too. The landlock native addon is NOT built here: it
# is versioned and released independently of dsh (0.1.1 while dsh is 0.1.2-*),
# so npm resolves it like any other external dependency.
stage_from_source() {
  local tree="$1" dir summary
  local -a dirs=()
  for dir in "$tree/dist/npm" "$tree/dist/npm-vendor"; do
    [ -d "$dir" ] || { echo "!! source build produced no $dir — run release:pack first" >&2; return 1; }
    dirs+=("$dir")
  done
  summary="$("$NODE_BIN" -e '
    const fs = require("node:fs"), path = require("node:path");
    const { execFileSync } = require("node:child_process");
    const acceptsNpmPlatform = (list, current) => {
      if (!Array.isArray(list) || list.length === 0) return true;
      const blocked = list.filter((e) => typeof e === "string" && e.startsWith("!")).map((e) => e.slice(1));
      if (blocked.includes(current)) return false;
      const allowed = list.filter((e) => typeof e === "string" && !e.startsWith("!"));
      return allowed.length === 0 || allowed.includes(current);
    };
    const dirs = process.argv.slice(1);
    const deps = {};
    const optDeps = {};
    for (const dir of dirs) {
      const tarballs = fs.readdirSync(dir).filter(n => n.endsWith(".tgz")).sort();
      if (tarballs.length === 0) throw new Error(dir + " holds no packed tarball");
      for (const name of tarballs) {
        // <name minus @, / -> ->-<version>.tgz; read the real name from the
        // tarball instead of parsing the filename back into a package name.
        const abs = path.resolve(dir, name);
        const meta = JSON.parse(execFileSync("tar",
          ["-xzOf", abs, "package/package.json"], { encoding: "utf8" }));
        const compatible = acceptsNpmPlatform(meta.os, process.platform) && acceptsNpmPlatform(meta.cpu, process.arch);
        if (compatible) {
          deps[meta.name] = "file:" + abs;
          delete optDeps[meta.name];
        } else {
          optDeps[meta.name] = "file:" + abs;
          delete deps[meta.name];
        }
      }
    }
    const pkg = JSON.parse(fs.readFileSync("package.json", "utf8"));
    pkg.dependencies = { ...(pkg.dependencies || {}), ...deps };
    const optCount = Object.keys(optDeps).length;
    if (optCount > 0 || pkg.optionalDependencies) {
      pkg.optionalDependencies = { ...(pkg.optionalDependencies || {}), ...optDeps };
    }
    fs.writeFileSync("package.json", JSON.stringify(pkg, null, 2) + "\n");
    const depCount = Object.keys(deps).length;
    console.log(`${depCount} packed packages as file: dependencies (${optCount} foreign-platform as optionalDependencies)`);
  ' "${dirs[@]}")" || return 1
  echo "    staged $summary"
}

if [ -n "$SOURCE_TREE" ]; then
  echo "==> Installing dsh FROM SOURCE ($SOURCE_TREE) ..."
  stage_from_source "$SOURCE_TREE" || exit 1
  "$NODE_BIN" "$NPM_CLI" install --ignore-scripts --no-audit --no-fund
else
  echo "==> Installing ${DSH_VERSION} (--ignore-scripts) ..."
  "$NODE_BIN" "$NPM_CLI" install "$DSH_VERSION" --ignore-scripts --no-audit --no-fund
fi

# --- 3. Apply patches -------------------------------------------------------
# Note: $WORK_DIR is usually *inside* a git checkout here (CI builds the runtime
# under $GITHUB_WORKSPACE), which is exactly the case plain
# `git apply --directory=...` skips while still exiting 0. dsh_apply_patch_set
# handles the prefix and verifies each file really changed.
echo "==> Applying Android patches (DSH_PATCH_SET)"
if ! dsh_apply_patch_set "$APP_DIR" "$PATCHES"; then
  echo "!! Patches do not apply to the installed dsh version; aborting build." >&2
  echo "   Regenerate them from the npm packages — see PATCHES.md." >&2
  exit 1
fi

# --- 4. Boot smoke ----------------------------------------------------------
echo "==> Boot smoke (CLI version)"
DSH_BIN="$APP_DIR/node_modules/@deepseek-ai/dsh/lib/bin.js"
"$NODE_BIN" --expose-internals "$DSH_BIN" --version

echo "==> [build] Done. Runtime built at $RUNTIME_DIR"
echo "    node : $NODE_ROOT"
echo "    app  : $APP_DIR"
