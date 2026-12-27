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
import { isDeepStrictEqual } from "node:util";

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
  const stat = fs.lstatSync(mp, { throwIfNoEntry: false });
  if (!stat) return null;
  const digest = (s) => typeof s === "string" && /^[0-9a-f]{64}$/.test(s);
  const strings = (a) => Array.isArray(a) && a.length && a.every((s) => typeof s === "string" && s);
  try {
    const manifest = stat.isFile() && JSON.parse(fs.readFileSync(mp, "utf8"));
    const { engineVersion, files } = manifest;
    if (engineVersion !== ENGINE_VERSION || !files || typeof files !== "object" || Array.isArray(files) || !Object.keys(files).length) {
      throw new Error("invalid header or file list");
    }
    for (const [rel, entry] of Object.entries(files)) {
      if (rel.split("/").some((part) => !part || part === "." || part === ".." || part.includes("\0")) ||
          entry?.backupRel !== `pristine/${rel}` || !digest(entry.pristineSha256) || !digest(entry.patchedSha256) ||
          !strings(entry.rules) || !strings(entry.markers)) {
        throw new Error(`invalid entry for ${rel}`);
      }
    }
    return manifest;
  } catch (err) {
    throw new Error(`Invalid patch manifest: ${mp} (${err.message}). Restore it from backup or reinstall dsh-termux.`);
  }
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

function planPatches(workDir, previous, log) {
  const root = pkgRoot(workDir);
  const working = new Map();
  const targets = new Set(uniqueTargets());
  for (const rel of new Set([...targets, ...Object.keys(previous)])) {
    const abs = path.join(root, rel);
    if (!fs.existsSync(abs)) continue;
    const diskBuf = fs.readFileSync(abs);
    const diskSha = sha256(diskBuf);
    const entry = previous[rel];
    const patched = entry && diskSha === entry.patchedSha256;
    if (!patched && !targets.has(rel)) continue;

    const backupRel = path.join("pristine", rel);
    const backup = path.join(stateDir(workDir), backupRel);
    const pristine = patched ? fs.readFileSync(backup) : diskBuf;
    if (patched && sha256(pristine) !== entry.pristineSha256) {
      throw new Error(`pristine backup checksum mismatch for ${rel}`);
    }
    const original = pristine.toString("utf8");
    if (!patched && hasLegacyPatchMarkers(original)) {
      throw new Error(`${rel} appears already patched without a matching manifest. Reinstall pristine packages first.`);
    }
    working.set(rel, {
      abs, diskBuf, patched, pristine, backup, backupRel,
      original, text: original, rules: [], markers: [],
    });
  }

  for (const rule of PATCH_RULES) {
    for (const target of rule.targets) {
      const { rel, marker } = target;
      const state = working.get(rel);
      log(`==> ${rule.id} -> ${rel}`);
      if (!state) {
        if (rule.required) throw new Error(`target not found: ${path.join(root, rel)}`);
        log("    -- skipped: target not installed in this dsh version (not applicable)");
        continue;
      }
      if (rule.when && !rule.when(state.original)) {
        log("    -- skipped: precondition not present in this dsh version (not applicable)");
        continue;
      }

      let next;
      try {
        next = rule.apply(state.text, target);
      } catch (err) {
        throw new Error(`${rule.id} failed on ${rel} (version drift): ${err.message}`);
      }
      if (next === state.text) throw new Error(`${rule.id} produced no change on ${rel}`);
      state.text = next;
      state.rules.push(rule.id);
      state.markers.push(marker, ...(rule.extraMarkers || []));
      log("    OK (patch matches the installed version)");
    }
  }

  const files = {};
  for (const [rel, state] of working) {
    if (!state.rules.length) continue;
    files[rel] = {
      pristineSha256: sha256(state.pristine),
      patchedSha256: sha256(state.text),
      backupRel: state.backupRel,
      rules: state.rules,
      markers: [...new Set(state.markers)],
    };
  }
  if (!Object.keys(files).length) throw new Error("No applicable patches for this installation");
  return { working, files };
}

function checkMarkers(rel, text, entry, log) {
  for (const marker of entry.markers) {
    if (!text.includes(marker)) throw new Error(`marker '${marker}' missing: ${rel}`);
    log?.(`    OK marker present: ${rel} (${marker})`);
  }
}

function applyAll(workDir) {
  const previous = loadManifest(workDir)?.files ?? {};
  const { working, files } = planPatches(workDir, previous, console.log);
  const written = [];
  try {
    for (const [rel, state] of working) {
      if (!files[rel] && !state.patched) continue;
      if (files[rel] && !state.patched) writeAtomic(state.backup, state.pristine);
      writeAtomic(state.abs, files[rel] ? state.text : state.pristine);
      written.push(state);
      syntaxCheck(state.abs);
      if (files[rel]) {
        checkMarkers(rel, fs.readFileSync(state.abs, "utf8"), files[rel], console.log);
      } else {
        console.log(`    retired: ${rel}`);
      }
    }
    if (!checkInvariants(workDir, "post-apply")) throw new Error("post-apply verification failed");
    const manifest = { engineVersion: ENGINE_VERSION, files };
    writeAtomic(manifestPath(workDir), `${JSON.stringify(manifest, null, 2)}\n`);
  } catch (err) {
    for (const { abs, diskBuf } of written) {
      try {
        writeAtomic(abs, diskBuf);
      } catch (rollbackError) {
        console.error(`    !! rollback failed: ${rollbackError.message}`);
      }
    }
    throw err;
  }
  return 0;
}

function reverseAll(workDir) {
  const root = pkgRoot(workDir);
  const sDir = stateDir(workDir);
  const manifest = loadManifest(workDir);
  if (!manifest) {
    console.log("==> Reversed 0 file(s); no manifest present");
    return 0;
  }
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
  const manifest = loadManifest(workDir);
  if (!manifest) throw new Error(`missing patch manifest: ${manifestPath(workDir)}`);
  const { working, files } = planPatches(workDir, manifest.files, () => {});
  if (!isDeepStrictEqual(files, manifest.files)) throw new Error("patch manifest does not match current rules or targets");
  for (const [rel, entry] of Object.entries(files)) {
    const state = working.get(rel);
    if (!state.patched) throw new Error(`patched file modified or reverted: ${rel}`);
    checkMarkers(rel, state.text, entry);
    console.log(`    OK verified: ${rel}`);
  }
  return checkInvariants(workDir, "verify") ? 0 : 1;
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
    const entry = oldManifest?.files[rel];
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
const commands = new Map([
  ["apply", applyAll], ["reverse", reverseAll], ["verify", verifyAll], ["unmanifested", listUnmanifested],
]);
try {
  if (cmd === "check-rules") {
    checkRules();
  } else if (cmd === "list") {
    for (const rel of uniqueTargets()) console.log(rel);
  } else if (arg && commands.has(cmd)) {
    process.exitCode = commands.get(cmd)(path.resolve(arg));
  } else {
    console.error("Usage: node patches/apply.mjs <apply|reverse|verify|unmanifested|list|check-rules> [work_dir]");
    process.exitCode = 2;
  }
} catch (err) {
  console.error(`    !! ${err.message}`);
  process.exitCode = 1;
}
