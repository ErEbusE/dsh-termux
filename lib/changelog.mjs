#!/usr/bin/env node
// Zero-dependency local changelog parser & lightweight renderer for dsh-termux.
//
// Usage:
//   node lib/changelog.mjs release-body <changelog_path> [version]
//   node lib/changelog.mjs local <changelog_path> [--since <old>] [--to <new>] [--all]
//        [--fallback-latest] [--mode summary|full] [--max-versions 5] [--max-items 15]
//        [--render --width <cols> --color <0|1> --truecolor <0|1>
//         --title <str> --footer-label <str> --footer-cmd <str> --footer-url <str>]
//
// Raw summary mode (without --render) emits line-prefixed records:
//   H\t<version>\t<date>
//   B\t<highlight text>
//   N\t<upgrade/breaking notice text>
//   M\t<overflow notice text>

import fs from "node:fs";

const BOOL_FLAGS = new Set(["all", "fallback-latest", "render"]);
const NOTICE_RE = /(升级|注意|迁移|breaking|upgrade|migration)/i;

function parseArgs(argv) {
  const positionals = [];
  const flags = {};
  for (let i = 0; i < argv.length; i += 1) {
    const tok = argv[i];
    if (tok.startsWith("--") && BOOL_FLAGS.has(tok.slice(2))) {
      flags[tok.slice(2)] = true;
    } else if (tok.startsWith("--") && i + 1 < argv.length) {
      flags[tok.slice(2)] = argv[i + 1];
      i += 1;
    } else if (tok.startsWith("--")) {
      flags[tok.slice(2)] = true;
    } else {
      positionals.push(tok);
    }
  }
  return { positionals, flags };
}

const toInt = (val, fallback) => {
  const n = Number.parseInt(String(val ?? ""), 10);
  return Number.isFinite(n) && n > 0 ? n : fallback;
};

const normVer = (raw) => String(raw ?? "").trim().replace(/^v/, "");

function parseSemver(raw) {
  const m = normVer(raw).match(/^(\d+)\.(\d+)\.(\d+)(?:-([0-9A-Za-z.-]+))?(?:\+[0-9A-Za-z.-]+)?$/);
  if (!m) return null;
  return {
    major: Number.parseInt(m[1], 10),
    minor: Number.parseInt(m[2], 10),
    patch: Number.parseInt(m[3], 10),
    pre: m[4] ? m[4].split(".") : [],
  };
}

function compareSemver(a, b) {
  const pa = parseSemver(a);
  const pb = parseSemver(b);
  if (!pa || !pb) return null;
  for (const k of ["major", "minor", "patch"]) {
    if (pa[k] !== pb[k]) return pa[k] < pb[k] ? -1 : 1;
  }
  if (pa.pre.length === 0 && pb.pre.length === 0) return 0;
  if (pa.pre.length === 0) return 1;
  if (pb.pre.length === 0) return -1;
  const len = Math.max(pa.pre.length, pb.pre.length);
  for (let i = 0; i < len; i += 1) {
    if (i >= pa.pre.length) return -1;
    if (i >= pb.pre.length) return 1;
    const x = pa.pre[i];
    const y = pb.pre[i];
    if (x === y) continue;
    const xn = /^\d+$/.test(x);
    const yn = /^\d+$/.test(y);
    if (xn && yn) return BigInt(x) < BigInt(y) ? -1 : 1;
    if (xn !== yn) return xn ? -1 : 1;
    return x < y ? -1 : 1;
  }
  return 0;
}

function makePalette(color, trueColor) {
  if (!color) return { blue450: "", blue300: "", ice: "", text: "", sub: "", muted: "", dim: "", amber: "", bold: "", nc: "" };
  if (trueColor) {
    return {
      blue450: "\x1b[38;2;86;134;254m", blue300: "\x1b[38;2;122;170;255m",
      ice: "\x1b[38;2;183;200;254m", text: "\x1b[38;2;249;250;251m",
      sub: "\x1b[38;2;207;211;214m", muted: "\x1b[38;2;129;133;140m",
      dim: "\x1b[38;2;97;102;107m", amber: "\x1b[38;2;221;134;41m",
      bold: "\x1b[1m", nc: "\x1b[0m",
    };
  }
  return {
    blue450: "\x1b[1;34m", blue300: "\x1b[0;36m", ice: "\x1b[1;36m",
    text: "\x1b[1;37m", sub: "\x1b[0;37m", muted: "\x1b[0;2m",
    dim: "\x1b[0;2m", amber: "\x1b[0;33m", bold: "\x1b[1m", nc: "\x1b[0m",
  };
}

// Simplify [label](url), __em__, **bold**, and `code` (including `code` nested in **bold**).
function tokenizeInline(raw, bold = false) {
  const s = String(raw ?? "").replace(/\[([^\]]+)\]\([^)]+\)/g, "$1").replace(/__([^_]+)__/g, "$1");
  const out = [];
  let i = 0;
  let plain = "";
  const flush = () => { if (plain) { out.push({ text: plain, kind: bold ? "bold" : "plain" }); plain = ""; } };
  while (i < s.length) {
    if (!bold && s.startsWith("**", i)) {
      const end = s.indexOf("**", i + 2);
      if (end > i + 2) { flush(); out.push(...tokenizeInline(s.slice(i + 2, end), true)); i = end + 2; continue; }
    }
    if (s[i] === "`") {
      const end = s.indexOf("`", i + 1);
      if (end > i + 1) { flush(); out.push({ text: s.slice(i + 1, end), kind: bold ? "bold-code" : "code" }); i = end + 1; continue; }
    }
    plain += s[i];
    i += 1;
  }
  flush();
  return out;
}

const stripInline = (raw) => tokenizeInline(raw).map((t) => t.text).join("");

function charWidth(cp) {
  if (cp <= 0x1f || (cp >= 0x7f && cp <= 0x9f) || (cp >= 0x0300 && cp <= 0x036f) || cp === 0x200d || (cp >= 0xfe00 && cp <= 0xfe0f)) return 0;
  if (
    (cp >= 0x1100 && cp <= 0x115f) || cp === 0x2329 || cp === 0x232a ||
    (cp >= 0x2e80 && cp <= 0x303e) || (cp >= 0x3040 && cp <= 0xa4cf) ||
    (cp >= 0xac00 && cp <= 0xd7a3) || (cp >= 0xf900 && cp <= 0xfaff) ||
    (cp >= 0xfe10 && cp <= 0xfe19) || (cp >= 0xfe30 && cp <= 0xfe6f) ||
    (cp >= 0xff00 && cp <= 0xff60) || (cp >= 0xffe0 && cp <= 0xffe6) ||
    (cp >= 0x1f300 && cp <= 0x1faff) || (cp >= 0x20000 && cp <= 0x3fffd)
  ) return 2;
  return 1;
}

function paintKind(kind, base, pal) {
  if (!pal.nc) return "";
  if (kind === "bold") return `${pal.bold}${pal.text}`;
  if (kind === "code") return pal.ice;
  if (kind === "bold-code") return `${pal.bold}${pal.ice}`;
  return base;
}

function renderCells(cells, base, pal) {
  let out = "";
  let curKind = null;
  let buf = "";
  const flush = () => {
    if (!buf) return;
    const seq = paintKind(curKind, base, pal);
    out += seq ? `${seq}${buf}${pal.nc}` : buf;
    buf = "";
  };
  for (const c of cells) {
    if (c.kind !== curKind) { flush(); curKind = c.kind; }
    buf += c.ch;
  }
  flush();
  return out;
}

// Wrap styled inline text with hanging indent for both English (word boundaries) and CJK (2-col width).
function wrapStyled(raw, firstLead, contLead, firstCols, contCols, base, pal) {
  const cells = [];
  for (const tok of tokenizeInline(raw)) {
    for (const ch of tok.text) cells.push({ ch, w: charWidth(ch.codePointAt(0)), kind: tok.kind });
  }
  if (cells.length === 0) return [firstLead.trimEnd()];
  const lines = [];
  let idx = 0;
  let first = true;
  while (idx < cells.length) {
    while (!first && idx < cells.length && cells[idx].ch === " ") idx += 1;
    if (idx >= cells.length) break;
    const limit = Math.max(12, first ? firstCols : contCols);
    let w = 0;
    let end = idx;
    let lastBreak = -1;
    while (end < cells.length) {
      const cw = cells[end].w;
      if (w + cw > limit) break;
      w += cw;
      const ch = cells[end].ch;
      if (ch === " ") lastBreak = end;
      else if (cw === 2) lastBreak = end + 1;
      end += 1;
    }
    let sliceEnd = end;
    let nextIdx = end;
    if (end < cells.length) {
      if (lastBreak > idx) {
        sliceEnd = lastBreak;
        nextIdx = cells[lastBreak]?.ch === " " ? lastBreak + 1 : lastBreak;
      } else if (sliceEnd === idx) {
        sliceEnd = idx + 1;
        nextIdx = idx + 1;
      }
    }
    while (sliceEnd > idx && cells[sliceEnd - 1].ch === " ") sliceEnd -= 1;
    lines.push(`${first ? firstLead : contLead}${renderCells(cells.slice(idx, sliceEnd), base, pal)}`);
    idx = nextIdx;
    first = false;
  }
  return lines;
}

function paintUrl(url, pal) {
  if (!pal.nc) return url;
  return `\x1b]8;;${url}\x1b\\${pal.blue300}\x1b[4m${url}\x1b[24m${pal.nc}\x1b]8;;\x1b\\`;
}

function renderFooter(cols, narrow, pal, { label = "", cmd = "", url = "" }) {
  if (!cmd && !url) return [];
  const indent = narrow ? " " : "    ";
  const lead = `${indent}${pal.dim}╰${pal.nc} `;
  const contPad = " ".repeat(indent.length + 2);
  const lbl = label ? `${pal.muted}${label}${pal.nc} ` : "";
  const rawOne = `${indent}╰ ${label ? `${label} ` : ""}${cmd}${cmd && url ? "  ·  " : ""}${url}`;
  const styledUrl = url ? paintUrl(url, pal) : "";
  if (rawOne.length <= cols && cmd && url) {
    return [`${lead}${lbl}${pal.blue300}${cmd}${pal.nc}  ${pal.dim}·${pal.nc}  ${styledUrl}`];
  }
  if (cmd && url) return [`${lead}${lbl}${pal.blue300}${cmd}${pal.nc}`, `${contPad}${styledUrl}`];
  const single = cmd ? `${pal.blue300}${cmd}${pal.nc}` : styledUrl;
  if (rawOne.length <= cols) return [`${lead}${lbl}${single}`];
  return label ? [`${lead}${pal.muted}${label}${pal.nc}`, `${contPad}${single}`] : [`${lead}${single}`];
}

function parseSections(rawMd) {
  const lines = String(rawMd ?? "").replace(/<!--[\s\S]*?-->/g, "").replace(/\r\n/g, "\n").split("\n");
  const sections = [];
  let cur = null;
  for (const line of lines) {
    const m = line.match(/^##\s+v?(\d+\.\d+\.\d+[^\s(]*)(?:\s*\(([^)]+)\))?\s*$/);
    if (m) {
      if (cur) { cur.body = cur.lines.join("\n").trim(); delete cur.lines; sections.push(cur); }
      cur = { version: normVer(m[1]), date: (m[2] || "").trim(), lines: [] };
      continue;
    }
    if (cur) cur.lines.push(line);
  }
  if (cur) { cur.body = cur.lines.join("\n").trim(); delete cur.lines; sections.push(cur); }
  return sections;
}

function selectVersions(items, flags) {
  const since = flags.since ? normVer(flags.since) : "";
  const to = flags.to ? normVer(flags.to) : "";
  const hasSince = Boolean(since && parseSemver(since));
  const hasTo = Boolean(to && parseSemver(to));
  let selected = [];
  if (flags.all) {
    selected = [...items];
  } else if (hasSince) {
    selected = items
      .filter((it) => {
        const cOld = compareSemver(it.version, since);
        if (cOld === null || cOld <= 0) return false;
        if (hasTo) { const cNew = compareSemver(it.version, to); if (cNew === null || cNew > 0) return false; }
        return true;
      })
      .sort((a, b) => (compareSemver(b.version, a.version) ?? 0));
  } else if (to) {
    selected = items.filter((it) => normVer(it.version) === to);
  } else if (items.length > 0) {
    selected = [items[0]];
  }
  if (selected.length === 0 && flags["fallback-latest"] && items.length > 0) {
    selected = [(to && items.find((it) => normVer(it.version) === to)) || items[0]];
  }
  return selected;
}

function cleanSummaryText(text, maxLen = 160) {
  let s = stripInline(text).replace(/[\t\r\n]+/g, " ").replace(/\s{2,}/g, " ").trim().replace(/[：:]\s*$/, "");
  return s.length > maxLen ? `${s.slice(0, maxLen - 1).trimEnd()}…` : s;
}

function buildSummary(sections, maxVersions, maxItems) {
  const parsed = sections.map((s) => {
    const bullets = [];
    const notices = [];
    let inNotice = false;
    for (const rawLine of s.body.split("\n")) {
      const line = rawLine.replace(/\r$/, "");
      const hm = line.match(/^#{3,4}\s+(.+?)\s*$/);
      if (hm) { inNotice = NOTICE_RE.test(hm[1]); continue; }
      const bm = line.match(/^[-*]\s+(.+)$/);
      if (!bm) continue;
      const cleaned = cleanSummaryText(bm[1]);
      if (cleaned) (inNotice ? notices : bullets).push(cleaned);
    }
    return { version: `v${s.version}`, date: s.date, bullets, notices, items: [], extra: 0 };
  });
  const kept = parsed.slice(0, maxVersions);
  const droppedVersions = Math.max(0, parsed.length - kept.length);
  let used = 0;
  for (const g of kept) for (const n of g.notices) used < maxItems ? (g.items.push({ kind: "N", text: n }), used += 1) : (g.extra += 1);
  for (const g of kept) if (g.bullets[0]) used < maxItems ? (g.items.unshift({ kind: "B", text: g.bullets[0] }), used += 1) : (g.extra += 1);
  for (const g of kept) {
    let pos = g.items.length - g.items.filter((x) => x.kind === "N").length;
    for (let j = 1; j < g.bullets.length; j += 1) used < maxItems ? (g.items.splice(pos, 0, { kind: "B", text: g.bullets[j] }), pos += 1, used += 1) : (g.extra += 1);
  }
  let droppedItems = 0;
  const active = kept.filter((g) => { droppedItems += g.extra; return g.items.length > 0; });
  const more = [];
  if (droppedItems > 0) more.push(`+${droppedItems} more item(s)`);
  if (droppedVersions > 0) more.push(`+${droppedVersions} earlier version(s)`);
  return { groups: active, overflowNote: more.length > 0 ? `... (${more.join(", ")})` : "" };
}

function renderSummary(summary, flags) {
  const cols = Math.max(32, Math.min(120, toInt(flags.width, 60)));
  const narrow = cols < 64;
  const pal = makePalette(flags.color === "1", flags.truecolor !== "0");
  const pad = narrow ? " " : "    ";
  const cont = " ".repeat(pad.length + 2);
  const w = Math.max(16, cols - cont.length);
  const lines = [];
  if (flags.title) lines.push(`${narrow ? " " : "  "}${pal.blue450}▸${pal.nc} ${pal.bold}${pal.text}${flags.title}${pal.nc}`);
  for (let gi = 0; gi < summary.groups.length; gi += 1) {
    const g = summary.groups[gi];
    if (gi > 0) lines.push("");
    lines.push(`${pad}${pal.blue300}${g.version}${pal.nc}${g.date ? `  ${pal.muted}${g.date}${pal.nc}` : ""}`);
    let prevLines = 0;
    for (const it of g.items) {
      const wrapped = it.kind === "N"
        ? wrapStyled(it.text, `${pad}${pal.bold}${pal.amber}!${pal.nc} `, cont, w, w, pal.sub, pal)
        : wrapStyled(it.text, `${pad}${pal.blue450}•${pal.nc} `, cont, w, w, pal.text, pal);
      if (prevLines > 0 && (prevLines >= 3 || wrapped.length >= 3)) lines.push("");
      lines.push(...wrapped);
      prevLines = wrapped.length;
    }
  }
  if (summary.overflowNote) lines.push(`${pad}${pal.muted}${summary.overflowNote}${pal.nc}`);
  lines.push(...renderFooter(cols, narrow, pal, { label: flags["footer-label"], cmd: flags["footer-cmd"], url: flags["footer-url"] }));
  return lines.join("\n");
}

function renderFull(sections, flags) {
  const cols = Math.max(32, Math.min(120, toInt(flags.width, 60)));
  const narrow = cols < 64;
  const pal = makePalette(flags.color === "1", flags.truecolor !== "0");
  const m = narrow ? " " : "  ";
  const b1 = narrow ? " " : "    ";
  const b2 = narrow ? "  " : "      ";
  const b3 = narrow ? "   " : "        ";
  const rule = `${m}${"─".repeat(narrow ? Math.max(16, cols - 2) : Math.min(56, cols - 4))}`;
  const out = [];

  for (let si = 0; si < sections.length; si += 1) {
    const s = sections[si];
    if (si > 0) out.push("", `${pal.dim}${rule}${pal.nc}`, "");
    out.push(`${m}${pal.blue450}◆${pal.nc} ${pal.bold}${pal.text}v${s.version}${pal.nc}${s.date ? `  ${pal.muted}${s.date}${pal.nc}` : ""}`);
    let inNotice = false;
    let prevBlank = false;
    let prevLevel = 0;
    let prevLines = 0;
    const emitItem = (lvl, text, lead, indentCols, base) => {
      const cont = " ".repeat(indentCols);
      const w = Math.max(16, cols - indentCols);
      const wrapped = wrapStyled(text, lead, cont, w, w, base, pal);
      if (!prevBlank && prevLevel > 0 && (
        prevLines >= 3 ||
        (wrapped.length >= 3 && lvl <= 2) ||
        (lvl === 1 && prevLevel > 1)
      )) {
        out.push("");
      }
      out.push(...wrapped);
      prevBlank = false;
      prevLevel = lvl;
      prevLines = wrapped.length;
    };

    for (const rawLine of s.body.split("\n")) {
      const line = rawLine.replace(/\r$/, "");
      if (!line.trim()) {
        if (!prevBlank) { out.push(""); prevBlank = true; }
        prevLevel = 0;
        prevLines = 0;
        continue;
      }
      let hit;
      if ((hit = line.match(/^#{3,4}\s+(.+?)\s*$/))) {
        inNotice = NOTICE_RE.test(hit[1]);
        out.push(inNotice
          ? `${m}${pal.amber}!${pal.nc} ${pal.bold}${pal.amber}${hit[1].trim()}${pal.nc}`
          : `${m}${pal.blue450}▸${pal.nc} ${pal.bold}${pal.text}${hit[1].trim()}${pal.nc}`);
        prevBlank = false;
        prevLevel = 0;
        prevLines = 0;
      } else if ((hit = line.match(/^ {4,}[-*]\s+(.+)$/))) {
        emitItem(3, hit[1], `${b3}${pal.muted}-${pal.nc} `, b3.length + 2, pal.sub);
      } else if ((hit = line.match(/^ {2,3}[-*]\s+(.+)$/))) {
        emitItem(2, hit[1], `${b2}${pal.blue300}›${pal.nc} `, b2.length + 2, pal.sub);
      } else if ((hit = line.match(/^ {2,3}(\d+)\.\s+(.+)$/))) {
        emitItem(2, hit[2], `${b2}${pal.blue300}${hit[1]}.${pal.nc} `, b2.length + hit[1].length + 2, pal.sub);
      } else if ((hit = line.match(/^[-*]\s+(.+)$/))) {
        if (inNotice) emitItem(1, hit[1], `${b1}${pal.bold}${pal.amber}!${pal.nc} `, b1.length + 2, pal.sub);
        else emitItem(1, hit[1], `${b1}${pal.blue450}•${pal.nc} `, b1.length + 2, pal.text);
      } else {
        emitItem(1, line.trim(), b1, b1.length, pal.sub);
      }
    }
  }
  const footer = renderFooter(cols, narrow, pal, { label: flags["footer-label"], cmd: flags["footer-cmd"], url: flags["footer-url"] });
  if (footer.length > 0) out.push("", ...footer);
  return out.join("\n");
}

const [subcmd, ...rest] = process.argv.slice(2);
const { positionals, flags } = parseArgs(rest);

let result = "";
try {
  const file = positionals[0];
  if (!file || (subcmd !== "release-body" && subcmd !== "local")) {
    console.error("Usage: node lib/changelog.mjs <release-body|local> <changelog_path> ...");
    process.exit(2);
  }
  const sections = parseSections(fs.readFileSync(file, "utf8"));
  if (subcmd === "release-body") {
    const want = positionals[1] ? normVer(positionals[1]) : "";
    const target = want ? sections.find((s) => s.version === want) : sections[0];
    result = target ? target.body : "";
  } else {
    const selected = selectVersions(sections, flags);
    if (selected.length > 0) {
      if (flags.mode === "full") {
        result = flags.render
          ? renderFull(selected, flags)
          : selected.map((s) => `${s.date ? `## v${s.version} (${s.date})` : `## v${s.version}`}\n\n${s.body}`).join("\n\n---\n\n");
      } else {
        const summary = buildSummary(selected, toInt(flags["max-versions"], 5), toInt(flags["max-items"], 15));
        if (summary.groups.length > 0) {
          result = flags.render
            ? renderSummary(summary, flags)
            : [...summary.groups.flatMap((g) => [`H\t${g.version}\t${g.date}`, ...g.items.map((it) => `${it.kind}\t${it.text}`)]), ...(summary.overflowNote ? [`M\t${summary.overflowNote}`] : [])].join("\n");
        }
      }
    }
  }
} catch (err) {
  console.error(`changelog.mjs: ${err?.message || err}`);
  process.exit(1);
}

if (result) process.stdout.write(`${result}\n`);
