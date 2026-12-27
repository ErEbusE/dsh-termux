#!/usr/bin/env bash
# patch-matrix.sh — verify the Node.js patch engine (apply + verify + idempotent
# re-apply + reverse to exact pristine SHA-256) against published npm sub-package
# tarballs using parallel downloads (seconds, no full npm install).
#
# Usage:
#   bash tests/patch-matrix.sh                            # npm latest + next + alpha
#   PATCH_MATRIX_VERSIONS="0.2.2-rc.5" bash ...           # explicit space-separated versions
#   PATCH_MATRIX_PATCHES=<dir> bash ...                   # alternate patches/ directory
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO"

fail() { echo "FAIL [patch-matrix]: $*" >&2; exit 1; }
ok()   { echo "OK [patch-matrix]: $*"; }

# shellcheck source=../lib/patches.sh
source "$REPO/lib/patches.sh"

PATCHES_DIR="${PATCH_MATRIX_PATCHES:-$REPO/patches}"
case "$PATCHES_DIR" in /*) ;; *) PATCHES_DIR="$REPO/${PATCHES_DIR#./}" ;; esac
[ -f "$PATCHES_DIR/apply.mjs" ] || fail "patch engine not found: $PATCHES_DIR/apply.mjs"

NODE_BIN="$(command -v node || true)"
[ -n "$NODE_BIN" ] || fail "node is required to run patch-matrix.sh"

# Keep temp trees inside the repo (Termux forbids system /tmp).
WORK="$(mktemp -d "$REPO/.patch-matrix.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT INT TERM

"$NODE_BIN" - "$WORK" "$PATCHES_DIR" "${PATCH_MATRIX_VERSIONS:-}" <<'MJS'
import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import fs from "node:fs";
import path from "node:path";

const [work, patchesDir, explicitVersions] = process.argv.slice(2);
const engine = path.join(patchesDir, "apply.mjs");

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const sha256 = (file) => createHash("sha256").update(fs.readFileSync(file)).digest("hex");

async function fetchWithRetry(url, { asJson = false, retries = 3, timeoutMs = 40000 } = {}) {
  let lastErr;
  for (let i = 0; i < retries; i++) {
    const ac = new AbortController();
    const timer = setTimeout(() => ac.abort(), timeoutMs);
    try {
      const res = await fetch(url, { signal: ac.signal });
      if (res.status === 404) return null;
      if (!res.ok) throw new Error(`HTTP ${res.status} for ${url}`);
      return asJson ? await res.json() : Buffer.from(await res.arrayBuffer());
    } catch (err) {
      lastErr = err;
      if (i + 1 < retries) await sleep(1000 * (i + 1));
    } finally {
      clearTimeout(timer);
    }
  }
  throw lastErr;
}

// Resolve target versions from explicit env or npm dist-tags (latest + next + alpha).
const targets = [];
const seen = new Set();
const snapshot = {};
if (explicitVersions.trim()) {
  for (const v of explicitVersions.trim().split(/\s+/)) {
    if (!seen.has(v)) {
      seen.add(v);
      targets.push({ version: v, source: "explicit" });
    }
  }
} else {
  const pkgMeta = await fetchWithRetry("https://registry.npmjs.org/@deepseek-ai%2Fdsh", { asJson: true });
  const distTags = pkgMeta?.["dist-tags"] || {};
  for (const tag of ["latest", "next", "alpha"]) {
    const v = distTags[tag];
    if (v) snapshot[tag] = v; // Retain aliases even when a build is tested only once.
    if (v && !seen.has(v)) {
      seen.add(v);
      targets.push({ version: v, source: `npm-${tag}` });
    }
  }
}
if (targets.length === 0) throw new Error("no target versions resolved");

const rels = execFileSync(process.execPath, [engine, "list"], { encoding: "utf8" })
  .trim()
  .split(/\r?\n/)
  .filter(Boolean);

// Group required inner files by package name so each tarball downloads once per version.
const byPkg = new Map();
for (const rel of rels) {
  const slash = rel.indexOf("/");
  const pkg = rel.slice(0, slash);
  const inner = rel.slice(slash + 1);
  if (!byPkg.has(pkg)) byPkg.set(pkg, []);
  byPkg.get(pkg).push({ rel, inner });
}

console.log(`=== patch-matrix (parallel · engine: ${path.basename(patchesDir)}/apply.mjs) · builds: ${targets.map((t) => t.version).join(" ")} · targets: ${rels.length} ===`);

let failed = false;
for (const { version, source } of targets) {
  const w = path.join(work, version, "work");
  const scopeDir = path.join(w, "node_modules", "@deepseek-ai");
  fs.mkdirSync(scopeDir, { recursive: true });
  console.log(`--- ${version} (source: ${source})`);

  // Fetch all sub-package tarballs for this version in parallel.
  const pkgs = [...byPkg.entries()];
  const fetched = await Promise.all(
    pkgs.map(async ([pkg, items]) => {
      const esc = encodeURIComponent(`@deepseek-ai/${pkg}`);
      const meta = await fetchWithRetry(`https://registry.npmjs.org/${esc}/${version}`, { asJson: true });
      const url = meta?.dist?.tarball;
      if (!url) return { pkg, items, status: "absent" };
      const buf = await fetchWithRetry(url, { timeoutMs: 120000 });
      if (!buf) return { pkg, items, status: "absent" };
      const tgz = path.join(work, `${version}-${pkg}.tgz`);
      fs.writeFileSync(tgz, buf);
      return { pkg, items, tgz, status: "ok" };
    }),
  );

  for (const { pkg, items, tgz, status } of fetched) {
    if (status !== "ok") {
      console.log(`note [patch-matrix]: ${pkg}@${version} absent from registry`);
      continue;
    }
    const pkgDir = path.join(scopeDir, pkg);
    fs.mkdirSync(pkgDir, { recursive: true });
    let listOut = "";
    try {
      listOut = execFileSync("tar", ["tzf", tgz], { encoding: "utf8" });
    } catch {
      fs.rmSync(tgz, { force: true });
      throw new Error(`${pkg}@${version}: corrupt tarball`);
    }
    const entries = new Set(listOut.split(/\r?\n/).filter(Boolean));
    for (const { inner } of items) {
      const member = `package/${inner}`;
      if (!entries.has(member)) {
        console.log(`note [patch-matrix]: ${pkg}@${version} lacks ${inner}`);
        continue;
      }
      execFileSync("tar", ["xzf", tgz, "-C", pkgDir, "--strip-components=1", member]);
    }
    fs.rmSync(tgz, { force: true });
  }

  // Record pristine SHA-256 of every extracted file.
  const pristineHashes = new Map();
  for (const rel of rels) {
    const abs = path.join(scopeDir, rel);
    if (fs.existsSync(abs)) pristineHashes.set(rel, sha256(abs));
  }

  try {
    execFileSync(process.execPath, [engine, "apply", w], { stdio: "pipe" });
    execFileSync(process.execPath, [engine, "verify", w], { stdio: "pipe" });
    // Second apply proves idempotency (restores pristine from manifest, re-applies cleanly).
    execFileSync(process.execPath, [engine, "apply", w], { stdio: "pipe" });
    execFileSync(process.execPath, [engine, "verify", w], { stdio: "pipe" });
    // Reverse must restore every single file byte-for-byte to pristine SHA-256.
    execFileSync(process.execPath, [engine, "reverse", w], { stdio: "pipe" });
    for (const [rel, expectedSha] of pristineHashes) {
      const actualSha = sha256(path.join(scopeDir, rel));
      if (actualSha !== expectedSha) {
        throw new Error(`reverse SHA-256 mismatch on ${rel}: got ${actualSha}, expected ${expectedSha}`);
      }
    }
    console.log(`OK [patch-matrix]: ${version} (${source}): apply + verify + idempotent re-apply + exact reverse clean`);
  } catch (err) {
    console.error(err.stdout?.toString() || "");
    console.error(err.stderr?.toString() || err.message);
    console.error(`FAIL [patch-matrix]: ${version} (${source}) failed`);
    failed = true;
  }
}

if (failed) process.exit(1);
if (process.env.GITHUB_OUTPUT && Object.keys(snapshot).length) {
  fs.appendFileSync(process.env.GITHUB_OUTPUT, `channels=${JSON.stringify(snapshot)}\n`);
}
console.log(`OK [patch-matrix]: all ${targets.length} build(s) x ${rels.length} target(s) passed`);
MJS
