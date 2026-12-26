#!/usr/bin/env node
// Lightweight documentation anti-drift checker for dsh-termux.
//
// Enforces four invariants using a single manifest (tests/doc-sync.json):
//   1. Bilingual pairs (README.md <-> README.en.md, CHANGELOG.md <-> CHANGELOG.en.md):
//      matching ## section structure + per-section content hashes (outside code blocks).
//   2. PATCHES.md <-> code symbols:
//      every rule ID in patches/rules.mjs is documented in PATCHES.md, and hashes of
//      each rule's implementation + lib/common.sh environment-fix function bodies match.
//   3. CHANGELOG*.md <-> VERSION:
//      the top release section in both CHANGELOG.md and CHANGELOG.en.md equals v<VERSION>.
//   4. Demo SVGs (assets/demo-*.svg) <-> generator, UI block, and updater help.
//
// Usage:
//   node tests/doc-sync.mjs           # verify against tests/doc-sync.json
//   node tests/doc-sync.mjs --write   # verify structural invariants & refresh manifest

import crypto from "node:crypto";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const REPO = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const MANIFEST_PATH = path.join(REPO, "tests/doc-sync.json");
const WRITE = process.argv.includes("--write");

const BILINGUAL_PAIRS = [
  { key: "README", zh: "README.md", en: "README.en.md", checkVersionHeaders: false },
  { key: "CHANGELOG", zh: "CHANGELOG.md", en: "CHANGELOG.en.md", checkVersionHeaders: true },
];

const PATCHES_ENV_FUNCTIONS = [
  "_dsh_patchelf_set_interpreter",
  "configure_glibc_node",
  "configure_glibc_app_binaries",
  "run_glibc_node",
  "write_dsh_opener",
  "write_dsh_wrapper",
];

const DEMO_SVGS = [
  "assets/demo-install.svg",
  "assets/demo-update.svg",
  "assets/demo-help.svg",
];

const sha12 = (text) => crypto.createHash("sha256").update(String(text)).digest("hex").slice(0, 12);
const readRepo = (rel) => fs.readFileSync(path.join(REPO, rel), "utf8").replace(/\r\n/g, "\n");

function extractSentinelBlock(src, beginMarker, endMarker) {
  const lines = src.split("\n");
  const start = lines.indexOf(beginMarker);
  const end = lines.indexOf(endMarker, start + 1);
  if (start === -1 || end === -1) return null;
  return lines.slice(start + 1, end).join("\n");
}

// Split markdown by ## headings; hash prose outside HTML comments and fenced code blocks.
function parseMarkdownSections(raw) {
  const cleaned = raw.replace(/<!--[\s\S]*?-->/g, "");
  const sections = [];
  let cur = { title: "_preamble", lines: [] };
  let inFence = false;
  for (const line of cleaned.split("\n")) {
    if (/^\s*```/.test(line)) {
      inFence = !inFence;
      continue;
    }
    if (inFence) continue;
    const hm = line.match(/^##\s+(.+?)\s*$/);
    if (hm) {
      sections.push(cur);
      cur = { title: hm[1].trim(), lines: [] };
      continue;
    }
    cur.lines.push(line.trim());
  }
  sections.push(cur);
  return sections.map((s, idx) => ({
    index: idx,
    title: s.title,
    hash: sha12(`${s.title}\n${s.lines.filter(Boolean).join("\n")}`),
  }));
}

function extractShellFunction(src, fnName) {
  const lines = src.split("\n");
  const startRe = new RegExp(`^${fnName}\\(\\)\\s*\\{\\s*$`);
  const start = lines.findIndex((l) => startRe.test(l));
  if (start === -1) return null;
  let end = -1;
  for (let i = start + 1; i < lines.length; i += 1) {
    if (lines[i] === "}") { end = i; break; }
  }
  if (end === -1) return null;
  return lines.slice(start, end + 1).join("\n");
}

function versionFromHeading(title) {
  const m = title.match(/^v?(\d+\.\d+\.\d+[^\s(]*)/);
  return m ? m[1] : "";
}

async function computeState() {
  const structuralErrors = [];
  const state = { pairs: {}, patches: { doc: "", rules: {}, envFunctions: {} }, assets: { sources: {}, svgs: {} } };

  const version = readRepo("VERSION").trim();

  // 1. Bilingual pairs + CHANGELOG <-> VERSION binding
  for (const pair of BILINGUAL_PAIRS) {
    const zhSec = parseMarkdownSections(readRepo(pair.zh));
    const enSec = parseMarkdownSections(readRepo(pair.en));
    if (zhSec.length !== enSec.length) {
      structuralErrors.push(
        `${pair.zh} (${zhSec.length} sections) and ${pair.en} (${enSec.length} sections) have different ## section counts.`,
      );
      continue;
    }
    if (pair.checkVersionHeaders) {
      const zhVers = zhSec.slice(1).map((s) => versionFromHeading(s.title));
      const enVers = enSec.slice(1).map((s) => versionFromHeading(s.title));
      if (zhVers[0] !== version) {
        structuralErrors.push(`${pair.zh} top section is v${zhVers[0] || "<none>"}, expected v${version} (from VERSION).`);
      }
      if (enVers[0] !== version) {
        structuralErrors.push(`${pair.en} top section is v${enVers[0] || "<none>"}, expected v${version} (from VERSION).`);
      }
      for (let i = 0; i < zhVers.length; i += 1) {
        if (zhVers[i] !== enVers[i]) {
          structuralErrors.push(`CHANGELOG version mismatch at section #${i + 1}: ${pair.zh} has v${zhVers[i]}, ${pair.en} has v${enVers[i]}.`);
        }
      }
    }
    const entries = {};
    for (let i = 0; i < zhSec.length; i += 1) {
      const id = pair.checkVersionHeaders && i > 0
        ? `v${versionFromHeading(zhSec[i].title)}`
        : `${String(i).padStart(2, "0")}:${enSec[i].title}`;
      entries[id] = { zh: zhSec[i].hash, en: enSec[i].hash };
    }
    state.pairs[pair.key] = entries;
  }

  // 2. PATCHES.md <-> patches/rules.mjs rule IDs + lib/common.sh env-fix functions
  const patchesMd = readRepo("PATCHES.md");
  state.patches.doc = sha12(patchesMd);

  const rulesMod = await import(pathToFileURL(path.join(REPO, "patches/rules.mjs")).href);
  const rules = Array.isArray(rulesMod.PATCH_RULES) ? rulesMod.PATCH_RULES : [];
  for (const rule of rules) {
    if (!patchesMd.includes(`\`${rule.id}\``)) {
      structuralErrors.push(`PATCHES.md does not document patch rule \`${rule.id}\` from patches/rules.mjs.`);
    }
    state.patches.rules[rule.id] = sha12(JSON.stringify({
      id: rule.id,
      description: rule.description || "",
      required: Boolean(rule.required),
      targets: rule.targets || [],
      when: typeof rule.when === "function" ? rule.when.toString() : "",
      apply: typeof rule.apply === "function" ? rule.apply.toString() : "",
    }));
  }

  const commonSh = readRepo("lib/common.sh");
  for (const fn of PATCHES_ENV_FUNCTIONS) {
    const body = extractShellFunction(commonSh, fn);
    if (!body) {
      structuralErrors.push(`lib/common.sh is missing tracked environment-fix function '${fn}()'.`);
      continue;
    }
    state.patches.envFunctions[fn] = sha12(body);
  }

  // 3. Demo SVG freshness: track generator, shared UI block, and updater help
  //    (deliberately decoupled from VERSION / NODE_VERSION / DSH_VERSION so routine
  //    upstream version bumps never force noisy SVG regeneration).
  const updateSh = readRepo("scripts/update.sh");
  const uiBlock = extractSentinelBlock(commonSh, "# dsh-ui-embed-begin", "# dsh-ui-embed-end");
  const helpBlock = extractSentinelBlock(updateSh, "# help-begin", "# help-end");
  const subHelpFn = extractShellFunction(updateSh, "emit_subcmd_help_lines");
  if (!uiBlock) structuralErrors.push("lib/common.sh missing dsh-ui-embed sentinel block.");
  if (!helpBlock) structuralErrors.push("scripts/update.sh missing help-begin/help-end sentinel block.");
  if (!subHelpFn) structuralErrors.push("scripts/update.sh missing emit_subcmd_help_lines().");
  state.assets.sources = {
    generatePy: sha12(readRepo("assets/generate.py")),
    uiEmbed: sha12(uiBlock || ""),
    updateHelp: sha12(`${helpBlock || ""}\n---\n${subHelpFn || ""}`),
  };
  for (const svg of DEMO_SVGS) {
    const full = path.join(REPO, svg);
    if (!fs.existsSync(full)) {
      structuralErrors.push(`Missing demo SVG: ${svg} (run: python3 assets/generate.py)`);
      continue;
    }
    state.assets.svgs[svg] = sha12(readRepo(svg));
  }

  return { state, structuralErrors };
}

function diffAgainstManifest(cur, saved) {
  const drift = [];
  for (const pair of BILINGUAL_PAIRS) {
    const cMap = cur.pairs[pair.key] || {};
    const sMap = saved?.pairs?.[pair.key] || {};
    const keys = new Set([...Object.keys(cMap), ...Object.keys(sMap)]);
    for (const k of keys) {
      const c = cMap[k];
      const s = sMap[k];
      if (!s) { drift.push(`[${pair.key}] new section '${k}' not recorded in tests/doc-sync.json`); continue; }
      if (!c) { drift.push(`[${pair.key}] removed section '${k}' still in tests/doc-sync.json`); continue; }
      const zhChg = c.zh !== s.zh;
      const enChg = c.en !== s.en;
      if (zhChg && !enChg) drift.push(`[${pair.key}] section '${k}': ${pair.zh} changed (${s.zh} -> ${c.zh}) but ${pair.en} did not`);
      else if (!zhChg && enChg) drift.push(`[${pair.key}] section '${k}': ${pair.en} changed (${s.en} -> ${c.en}) but ${pair.zh} did not`);
      else if (zhChg && enChg) drift.push(`[${pair.key}] section '${k}': both sides updated — run --write to record`);
    }
  }

  const cRules = cur.patches.rules;
  const sRules = saved?.patches?.rules || {};
  for (const id of new Set([...Object.keys(cRules), ...Object.keys(sRules)])) {
    if (!sRules[id]) drift.push(`[PATCHES.md] new patch rule '${id}' in patches/rules.mjs — verify PATCHES.md and run --write`);
    else if (!cRules[id]) drift.push(`[PATCHES.md] removed patch rule '${id}' — update PATCHES.md and run --write`);
    else if (cRules[id] !== sRules[id]) drift.push(`[PATCHES.md] patch rule '${id}' changed (${sRules[id]} -> ${cRules[id]}) — review PATCHES.md and run --write`);
  }

  const cFns = cur.patches.envFunctions;
  const sFns = saved?.patches?.envFunctions || {};
  for (const fn of new Set([...Object.keys(cFns), ...Object.keys(sFns)])) {
    if (!sFns[fn] || cFns[fn] !== sFns[fn]) {
      drift.push(`[PATCHES.md] lib/common.sh '${fn}()' changed (${sFns[fn] || "none"} -> ${cFns[fn] || "removed"}) — review PATCHES.md and run --write`);
    }
  }

  const cSrc = cur.assets.sources;
  const sSrc = saved?.assets?.sources || {};
  const changedSources = Object.keys(cSrc).filter((k) => sSrc[k] !== cSrc[k]);
  const cSvgs = cur.assets.svgs;
  const sSvgs = saved?.assets?.svgs || {};
  const changedSvgs = Object.keys(cSvgs).filter((k) => sSvgs[k] !== cSvgs[k]);
  if (changedSources.length > 0 && changedSvgs.length === 0) {
    drift.push(`[assets] demo SVG inputs changed (${changedSources.join(", ")}) — regenerate with: python3 assets/generate.py && node tests/doc-sync.mjs --write`);
  } else if (changedSources.length > 0 || changedSvgs.length > 0) {
    drift.push(`[assets] demo SVGs or inputs updated (${[...changedSources, ...changedSvgs].join(", ")}) — run --write to record`);
  }

  return drift;
}

const { state, structuralErrors } = await computeState();
if (structuralErrors.length > 0) {
  for (const err of structuralErrors) console.error(`FAIL [doc-sync]: ${err}`);
  process.exit(1);
}

if (WRITE) {
  fs.writeFileSync(MANIFEST_PATH, `${JSON.stringify(state, null, 2)}\n`, "utf8");
  const ruleCount = Object.keys(state.patches.rules).length;
  const fnCount = Object.keys(state.patches.envFunctions).length;
  const svgCount = Object.keys(state.assets.svgs).length;
  console.log(`Wrote tests/doc-sync.json (${BILINGUAL_PAIRS.length} bilingual pairs, ${ruleCount} patch rules, ${fnCount} env functions, ${svgCount} demo SVGs)`);
  process.exit(0);
}

if (!fs.existsSync(MANIFEST_PATH)) {
  console.error("FAIL [doc-sync]: tests/doc-sync.json missing (run: node tests/doc-sync.mjs --write)");
  process.exit(1);
}
const saved = JSON.parse(fs.readFileSync(MANIFEST_PATH, "utf8"));
const drift = diffAgainstManifest(state, saved);
if (drift.length > 0) {
  for (const msg of drift) console.error(`FAIL [doc-sync]: ${msg}`);
  console.error("Hint: update the paired doc / PATCHES.md / demo SVGs if needed, then run: node tests/doc-sync.mjs --write");
  process.exit(1);
}

console.log(
  `OK: doc-sync verified (${BILINGUAL_PAIRS.length} bilingual pairs, ${Object.keys(state.patches.rules).length} patch rules, ${Object.keys(state.patches.envFunctions).length} env functions, ${Object.keys(state.assets.svgs).length} demo SVGs, CHANGELOG == v${readRepo("VERSION").trim()})`,
);
