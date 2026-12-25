#!/usr/bin/env node
// Zero-dependency declarative patch engine for dsh-termux.
// Usage:
//   node patches/apply.mjs apply <work_dir>
//   node patches/apply.mjs reverse <work_dir>
//   node patches/apply.mjs verify <work_dir>
//   node patches/apply.mjs list
//   node patches/apply.mjs unmanifested <work_dir>
//   node patches/apply.mjs check-rules

import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const ENGINE_VERSION = 3;
const STATE_DIRNAME = ".dsh-termux-patches";
const SELF_DIR = path.dirname(fileURLToPath(import.meta.url));
const RULES_PATH = path.resolve(process.env.DSH_PATCH_RULES || path.join(SELF_DIR, "rules.mjs"));

const { PATCH_RULES, GLOBAL_INVARIANTS = [] } = await import(pathToFileURL(RULES_PATH).href);

const sha256 = (buf) => createHash("sha256").update(buf).digest("hex");
const hasLegacyPatchMarkers = (text) => text.includes("dsh-termux-") || text.includes("platformLinkDenied");
const pkgRoot = (workDir) => path.join(workDir, "node_modules", "@deepseek-ai");
const stateDir = (workDir) => path.join(workDir, STATE_DIRNAME);
const manifestPath = (workDir) => path.join(stateDir(workDir), "manifest.json");

function writeAtomic(filePath, content) {
  const dir = path.dirname(filePath);
  fs.mkdirSync(dir, { recursive: true });
  const tmp = path.join(dir, `.${path.basename(filePath)}.dsh-tmp-${process.pid}-${Date.now()}`);
  fs.writeFileSync(tmp, content);
  try {
    fs.renameSync(tmp, filePath);
  } catch (err) {
    fs.rmSync(tmp, { force: true });
    throw err;
  }
}

function loadManifest(workDir) {
  const mp = manifestPath(workDir);
  if (!fs.existsSync(mp)) return { engineVersion: ENGINE_VERSION, files: {} };
  try {
    const parsed = JSON.parse(fs.readFileSync(mp, "utf8"));
    if (parsed && typeof parsed === "object" && parsed.files && typeof parsed.files === "object") {
      return parsed;
    }
  } catch {
    // Corrupted manifest treated as absent so caller errors loudly on legacy markers if present.
  }
  return { engineVersion: ENGINE_VERSION, files: {} };
}

function uniqueTargets() {
  const seen = new Set();
  for (const rule of PATCH_RULES) {
    for (const t of rule.targets) seen.add(t.rel);
  }
  return [...seen].sort();
}

function checkRules() {
  if (!Array.isArray(PATCH_RULES) || PATCH_RULES.length === 0) {
    throw new Error("PATCH_RULES must be a non-empty array");
  }
  const ids = new Set();
  for (const rule of PATCH_RULES) {
    if (!rule.id || typeof rule.id !== "string") throw new Error("Rule missing string id");
    if (ids.has(rule.id)) throw new Error(`Duplicate rule id: ${rule.id}`);
    ids.add(rule.id);
    if (!Array.isArray(rule.targets) || rule.targets.length === 0) {
      throw new Error(`Rule ${rule.id} has no targets`);
    }
    if (typeof rule.apply !== "function") throw new Error(`Rule ${rule.id} missing apply()`);
    if (rule.when !== undefined && typeof rule.when !== "function") {
      throw new Error(`Rule ${rule.id} has non-function when`);
    }
    for (const t of rule.targets) {
      if (!t.rel || !t.marker) throw new Error(`Rule ${rule.id} has target missing rel or marker`);
    }
  }
  console.log(`OK: ${PATCH_RULES.length} rule(s) validated (${uniqueTargets().length} unique target files)`);
}

function checkInvariants(workDir, label) {
  const root = pkgRoot(workDir);
  const readTarget = (rel) => {
    const p = path.join(root, rel);
    return fs.existsSync(p) ? fs.readFileSync(p, "utf8") : null;
  };
  let ok = true;
  for (const inv of GLOBAL_INVARIANTS) {
    for (const rel of inv.files) {
      const target = path.join(root, rel);
      if (!fs.existsSync(target)) continue;
      const src = fs.readFileSync(target, "utf8");
      if (!inv.check(src, { readTarget })) {
        console.error(`    !! invariant '${inv.id}' failed on ${rel}: ${inv.message} (${label})`);
        ok = false;
      }
    }
  }
  return ok;
}

function syntaxCheck(filePath) {
  execFileSync(process.execPath, ["--check", filePath], { stdio: "pipe" });
}

function applyAll(workDir) {
  const root = pkgRoot(workDir);
  const sDir = stateDir(workDir);
  const oldManifest = loadManifest(workDir);
  const targets = uniqueTargets();

  // Phase 1: resolve pristine bytes in memory for every existing target file.
  const pristine = new Map();
  for (const rel of targets) {
    const abs = path.join(root, rel);
    if (!fs.existsSync(abs)) continue;
    const diskBuf = fs.readFileSync(abs);
    const diskSha = sha256(diskBuf);
    const entry = oldManifest.files[rel];
    if (entry && diskSha === entry.patchedSha256 && entry.backupRel) {
      const backupAbs = path.join(sDir, entry.backupRel);
      if (!fs.existsSync(backupAbs)) {
        console.error(`    !! missing pristine backup for ${rel}: ${backupAbs}`);
        return 1;
      }
      const bakBuf = fs.readFileSync(backupAbs);
      if (sha256(bakBuf) !== entry.pristineSha256) {
        console.error(`    !! pristine backup checksum mismatch for ${rel}`);
        return 1;
      }
      pristine.set(rel, { abs, buf: bakBuf, sha: entry.pristineSha256, diskBuf, diskSha, backupRel: entry.backupRel });
    } else {
      const text = diskBuf.toString("utf8");
      if (hasLegacyPatchMarkers(text)) {
        console.error(`    !! ${rel} appears already patched without a matching manifest.`);
        console.error("       Reinstall pristine packages first (e.g. dsh update -v <version> -y).");
        return 1;
      }
      pristine.set(rel, { abs, buf: diskBuf, sha: diskSha, diskBuf, diskSha, backupRel: path.join("pristine", rel) });
    }
  }

  // Phase 2: apply rules sequentially in memory against pristine content.
  const working = new Map();
  for (const [rel, info] of pristine) {
    working.set(rel, { text: info.buf.toString("utf8"), rules: [], markers: [] });
  }

  const appliedChecks = [];
  for (const rule of PATCH_RULES) {
    for (const target of rule.targets) {
      const { rel, marker } = target;
      const state = working.get(rel);
      if (!state) {
        if (rule.required) {
          console.log(`==> ${rule.id} -> ${rel}`);
          console.error(`    !! target not found: ${path.join(root, rel)}`);
          return 1;
        }
        console.log(`==> ${rule.id} -> ${rel}`);
        console.log("    -- skipped: target not installed in this dsh version (not applicable)");
        continue;
      }

      const pristineText = pristine.get(rel).buf.toString("utf8");
      if (rule.when && !rule.when(pristineText)) {
        console.log(`==> ${rule.id} -> ${rel}`);
        console.log("    -- skipped: precondition not present in this dsh version (not applicable)");
        continue;
      }

      console.log(`==> ${rule.id} -> ${rel}`);
      let next;
      try {
        next = rule.apply(state.text, target);
      } catch (err) {
        console.error(`    !! ${rule.id} failed on ${rel} (version drift): ${err.message}`);
        return 1;
      }
      if (next === state.text) {
        console.error(`    !! ${rule.id} produced no change on ${rel}`);
        return 1;
      }
      state.text = next;
      state.rules.push(rule.id);
      const markers = [marker, ...(rule.extraMarkers || [])];
      state.markers.push(...markers);
      appliedChecks.push({ rel, markers });
      console.log("    OK (patch matches the installed version)");
    }
  }

  // Phase 3: backup pristine bytes, write patched files atomically, syntax check.
  const nextManifest = { engineVersion: ENGINE_VERSION, files: {} };
  const written = [];
  try {
    for (const [rel, state] of working) {
      if (state.rules.length === 0) continue;
      const info = pristine.get(rel);
      const backupAbs = path.join(sDir, info.backupRel);
      writeAtomic(backupAbs, info.buf);
      const outBuf = Buffer.from(state.text, "utf8");
      writeAtomic(info.abs, outBuf);
      written.push(info);
      syntaxCheck(info.abs);
      nextManifest.files[rel] = {
        pristineSha256: info.sha,
        patchedSha256: sha256(outBuf),
        backupRel: info.backupRel,
        rules: state.rules,
        markers: [...new Set(state.markers)],
      };
    }
  } catch (err) {
    console.error(`    !! write or syntax check failed: ${err.message}`);
    for (const info of written) {
      try {
        writeAtomic(info.abs, info.diskBuf);
      } catch {
        // Best-effort rollback of already-written files.
      }
    }
    return 1;
  }

  // Phase 4: verify markers & global invariants.
  console.log("==> Verifying patch markers");
  let markerOk = true;
  for (const { rel, markers } of appliedChecks) {
    const abs = path.join(root, rel);
    const text = fs.readFileSync(abs, "utf8");
    let allPresent = true;
    for (const m of markers) {
      if (!text.includes(m)) {
        console.error(`    !! marker '${m}' missing: ${abs}`);
        allPresent = false;
        markerOk = false;
      }
    }
    if (allPresent) console.log(`    OK marker present: ${rel}`);
  }
  if (!markerOk || !checkInvariants(workDir, "post-apply")) {
    for (const info of written) {
      try {
        writeAtomic(info.abs, info.diskBuf);
      } catch {
        // Best-effort rollback.
      }
    }
    return 1;
  }

  writeAtomic(manifestPath(workDir), `${JSON.stringify(nextManifest, null, 2)}\n`);
  return 0;
}

function reverseAll(workDir) {
  const root = pkgRoot(workDir);
  const sDir = stateDir(workDir);
  const mp = manifestPath(workDir);
  if (!fs.existsSync(mp)) {
    console.log("==> Reversed 0 file(s); no manifest present");
    return 0;
  }
  const manifest = loadManifest(workDir);
  let reversed = 0;
  let skipped = 0;
  let remaining = 0;
  for (const [rel, entry] of Object.entries(manifest.files)) {
    const abs = path.join(root, rel);
    const bakAbs = path.join(sDir, entry.backupRel);
    if (!fs.existsSync(abs) || !fs.existsSync(bakAbs)) {
      console.log(`    -- missing target or backup, skipped: ${rel}`);
      skipped += 1;
      remaining += 1;
      continue;
    }
    const diskSha = sha256(fs.readFileSync(abs));
    const bakBuf = fs.readFileSync(bakAbs);
    if (diskSha !== entry.patchedSha256 || sha256(bakBuf) !== entry.pristineSha256) {
      console.log(`    -- checksum changed, skipped: ${rel}`);
      skipped += 1;
      remaining += 1;
      continue;
    }
    writeAtomic(abs, bakBuf);
    console.log(`    reversed: ${rel}`);
    reversed += 1;
  }
  if (remaining === 0) {
    fs.rmSync(sDir, { recursive: true, force: true });
  }
  console.log(`==> Reversed ${reversed} file(s); ${skipped} skipped`);
  return remaining === 0 ? 0 : 1;
}

function verifyAll(workDir) {
  const root = pkgRoot(workDir);
  const mp = manifestPath(workDir);
  if (!fs.existsSync(mp)) {
    console.error(`    !! missing patch manifest: ${mp}`);
    return 1;
  }
  const manifest = loadManifest(workDir);
  let ok = true;
  for (const [rel, entry] of Object.entries(manifest.files)) {
    const abs = path.join(root, rel);
    if (!fs.existsSync(abs)) {
      console.error(`    !! patched file missing: ${abs}`);
      ok = false;
      continue;
    }
    const text = fs.readFileSync(abs, "utf8");
    const diskSha = sha256(Buffer.from(text, "utf8"));
    if (diskSha !== entry.patchedSha256) {
      console.error(`    !! patched file modified or reverted: ${rel}`);
      ok = false;
      continue;
    }
    for (const m of entry.markers || []) {
      if (!text.includes(m)) {
        console.error(`    !! marker '${m}' missing: ${rel}`);
        ok = false;
      }
    }
    console.log(`    OK verified: ${rel}`);
  }
  if (!checkInvariants(workDir, "verify")) ok = false;
  return ok ? 0 : 1;
}

function listUnmanifested(workDir) {
  const root = pkgRoot(workDir);
  const sDir = stateDir(workDir);
  const oldManifest = loadManifest(workDir);
  const pkgs = new Set();
  for (const rel of uniqueTargets()) {
    const abs = path.join(root, rel);
    if (!fs.existsSync(abs)) continue;
    const diskBuf = fs.readFileSync(abs);
    const diskSha = sha256(diskBuf);
    const entry = oldManifest.files[rel];
    const hasValidManifest = Boolean(
      entry &&
      diskSha === entry.patchedSha256 &&
      entry.backupRel &&
      fs.existsSync(path.join(sDir, entry.backupRel)) &&
      sha256(fs.readFileSync(path.join(sDir, entry.backupRel))) === entry.pristineSha256,
    );
    if (!hasValidManifest && hasLegacyPatchMarkers(diskBuf.toString("utf8"))) {
      pkgs.add(rel.split("/")[0]);
    }
  }
  for (const pkg of [...pkgs].sort()) console.log(pkg);
  return 0;
}

const [cmd, arg] = process.argv.slice(2);
if (cmd === "check-rules") {
  checkRules();
} else if (cmd === "list") {
  for (const rel of uniqueTargets()) console.log(rel);
} else if (cmd === "unmanifested" && arg) {
  process.exitCode = listUnmanifested(path.resolve(arg));
} else if (cmd === "apply" && arg) {
  process.exitCode = applyAll(path.resolve(arg));
} else if (cmd === "reverse" && arg) {
  process.exitCode = reverseAll(path.resolve(arg));
} else if (cmd === "verify" && arg) {
  process.exitCode = verifyAll(path.resolve(arg));
} else {
  console.error("Usage: node patches/apply.mjs <apply|reverse|verify|unmanifested|list|check-rules> [work_dir]");
  process.exitCode = 2;
}
