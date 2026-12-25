#!/usr/bin/env node
// CI/dev-only compiler that turns upstream deepseek-ai/deepseek-harness GitHub Releases
// into UPSTREAM_CHANGELOG.md (zh) and UPSTREAM_CHANGELOG.en.md (en) using the exact same
// schema as dsh-termux's CHANGELOG.md, so client scripts need zero upstream HTML/API parsing.
//
// Usage:
//   node packaging/sync-upstream-changelog.mjs [--out-dir <dir>] [--repo <owner/repo>]
//        [--floor <semver>] [--input <releases.json>]

import fs from "node:fs";
import path from "node:path";

const DEFAULT_REPO = "deepseek-ai/deepseek-harness";
const DEFAULT_FLOOR = "0.2.2-rc.5";

function parseArgs(argv) {
  const flags = { "out-dir": ".", repo: DEFAULT_REPO, floor: DEFAULT_FLOOR, input: "" };
  for (let i = 0; i < argv.length; i += 1) {
    if (argv[i].startsWith("--") && i + 1 < argv.length) {
      flags[argv[i].slice(2)] = argv[i + 1];
      i += 1;
    }
  }
  return flags;
}

function parseSemver(raw) {
  const m = String(raw ?? "").trim().replace(/^v/, "").match(/^(\d+)\.(\d+)\.(\d+)(?:-([0-9A-Za-z.-]+))?$/);
  if (!m) return null;
  return { major: +m[1], minor: +m[2], patch: +m[3], pre: m[4] ? m[4].split(".") : [] };
}

function compareSemver(a, b) {
  const pa = parseSemver(a);
  const pb = parseSemver(b);
  if (!pa || !pb) return null;
  for (const k of ["major", "minor", "patch"]) {
    if (pa[k] !== pb[k]) return pa[k] < pb[k] ? -1 : 1;
  }
  if (!pa.pre.length && !pb.pre.length) return 0;
  if (!pa.pre.length) return 1;
  if (!pb.pre.length) return -1;
  for (let i = 0; i < Math.max(pa.pre.length, pb.pre.length); i += 1) {
    if (i >= pa.pre.length) return -1;
    if (i >= pb.pre.length) return 1;
    const [x, y] = [pa.pre[i], pb.pre[i]];
    if (x === y) continue;
    const [xn, yn] = [/^\d+$/.test(x), /^\d+$/.test(y)];
    if (xn && yn) return BigInt(x) < BigInt(y) ? -1 : 1;
    if (xn !== yn) return xn ? -1 : 1;
    return x < y ? -1 : 1;
  }
  return 0;
}

function cleanBodyLines(raw) {
  const out = [];
  let prevBlank = true;
  for (const rawLine of String(raw ?? "").replace(/\r\n/g, "\n").split("\n")) {
    let line = rawLine.trimEnd();
    if (/^\s*\[[^\]]+\]\(#(?:cn|en)-[^)]+\)\s*\|\s*\[[^\]]+\]\(#(?:cn|en)-[^)]+\)\s*$/i.test(line)) continue;
    if (/^\s*(?:\*\*)?Full Changelog(?:\*\*)?\s*:/i.test(line)) continue;
    if (/^\s*<!--[\s\S]*?-->\s*$/.test(line)) continue;
    // Normalize HTML headings (<h3 id="cn-...">Title</h3> -> ### Title)
    line = line.replace(/^\s*<h([2-4])[^>]*>(.*?)<\/h\1>\s*$/i, (_, lvl, title) => `${"#".repeat(Math.max(3, Number(lvl)))} ${title.trim()}`);
    // Demote any stray ## headings inside a release body to ### so they never split versions
    line = line.replace(/^##\s+/, "### ");
    // Trim noisy trailing GitHub contributor mentions on bullet lines
    if (/^\s*[-*]\s+/.test(line)) {
      line = line.replace(/(?:\s+by)?(?:\s+@[A-Za-z0-9-]+,?)+\s*$/, "").trimEnd();
    }
    if (!line.trim()) {
      if (!prevBlank) { out.push(""); prevBlank = true; }
      continue;
    }
    prevBlank = false;
    out.push(line);
  }
  while (out.length > 0 && !out[out.length - 1].trim()) out.pop();
  return out.join("\n").trim();
}

function splitBilingual(rawBody) {
  const normalized = String(rawBody ?? "").replace(/\r\n/g, "\n");
  const cnMatch = normalized.match(/<h[2-4]\s+[^>]*id=["']cn-[^"']*["'][^>]*>/i);
  const enMatch = normalized.match(/<h[2-4]\s+[^>]*id=["']en-[^"']*["'][^>]*>/i);
  if (cnMatch && enMatch) {
    const cnIdx = cnMatch.index;
    const enIdx = enMatch.index;
    const zhRaw = cnIdx < enIdx ? normalized.slice(cnIdx, enIdx) : normalized.slice(cnIdx);
    const enRaw = enIdx < cnIdx ? normalized.slice(enIdx, cnIdx) : normalized.slice(enIdx);
    const zh = cleanBodyLines(zhRaw);
    const en = cleanBodyLines(enRaw);
    return { zh: zh || en, en: en || zh };
  }
  const single = cleanBodyLines(normalized);
  return { zh: single, en: single };
}

async function fetchReleases(repo) {
  const token = process.env.GITHUB_TOKEN || process.env.GH_TOKEN || "";
  const headers = {
    Accept: "application/vnd.github+json",
    "User-Agent": "dsh-termux-upstream-changelog-sync",
    ...(token ? { Authorization: `Bearer ${token}` } : {}),
  };
  const all = [];
  for (let page = 1; page <= 5; page += 1) {
    const url = `https://api.github.com/repos/${repo}/releases?per_page=100&page=${page}`;
    const res = await fetch(url, { headers });
    if (!res.ok) throw new Error(`GitHub API ${res.status} for ${url}`);
    const batch = await res.json();
    if (!Array.isArray(batch) || batch.length === 0) break;
    all.push(...batch);
    if (batch.length < 100) break;
  }
  return all;
}

function formatDoc(lang, repo, entries) {
  const header = lang === "zh"
    ? `<!-- Auto-generated from ${repo} GitHub Releases by packaging/sync-upstream-changelog.mjs (zh). -->`
    : `<!-- Auto-generated from ${repo} GitHub Releases by packaging/sync-upstream-changelog.mjs (en). -->`;
  const blocks = entries.map((e) => {
    const body = lang === "zh" ? e.zh : e.en;
    const heading = e.date ? `## v${e.version} (${e.date})` : `## v${e.version}`;
    return `${heading}\n\n${body}`;
  });
  return `${header}\n\n${blocks.join("\n\n")}\n`;
}

async function main() {
  const flags = parseArgs(process.argv.slice(2));
  const releases = flags.input
    ? JSON.parse(fs.readFileSync(flags.input, "utf8"))
    : await fetchReleases(flags.repo);

  const entries = [];
  const seen = new Set();
  for (const rel of releases) {
    if (!rel || rel.draft) continue;
    const m = String(rel.tag_name ?? "").match(/^dsh-v(\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?)$/);
    if (!m) continue;
    const version = m[1];
    if (seen.has(version)) continue;
    if (flags.floor && (compareSemver(version, flags.floor) ?? -1) < 0) continue;
    const { zh, en } = splitBilingual(rel.body || "");
    if (!zh && !en) continue;
    seen.add(version);
    const date = String(rel.published_at || rel.created_at || "").slice(0, 10);
    entries.push({ version, date, zh, en });
  }

  entries.sort((a, b) => (compareSemver(b.version, a.version) ?? 0));
  if (entries.length === 0) {
    throw new Error(`No matching dsh-v* releases >= ${flags.floor} found`);
  }

  fs.mkdirSync(flags["out-dir"], { recursive: true });
  const zhPath = path.join(flags["out-dir"], "UPSTREAM_CHANGELOG.md");
  const enPath = path.join(flags["out-dir"], "UPSTREAM_CHANGELOG.en.md");
  fs.writeFileSync(zhPath, formatDoc("zh", flags.repo, entries), "utf8");
  fs.writeFileSync(enPath, formatDoc("en", flags.repo, entries), "utf8");
  console.log(`Synced ${entries.length} upstream releases (latest v${entries[0].version}) -> ${zhPath}, ${enPath}`);
}

main().catch((err) => {
  console.error(`sync-upstream-changelog: ${err?.message || err}`);
  process.exit(1);
});
