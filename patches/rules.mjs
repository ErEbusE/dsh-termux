// Declarative Android / Termux patch rules for @deepseek-ai/dsh compiled libs.
// Zero external dependencies; executed by patches/apply.mjs using the bundled Node.js runtime.

const LINK_DENIED_CODES = '["EACCES", "EPERM", "ENOTSUP", "EOPNOTSUPP"]';

/**
 * Replace an exact string or regex pattern and fail loudly when the match count
 * differs from `expected` (default 1). Prevents silent drift across releases.
 */
export function replaceExact(src, pattern, replacement, expected = 1, label = String(pattern)) {
  const isRegex = pattern instanceof RegExp;
  if (isRegex) {
    const flags = pattern.flags.includes("g") ? pattern.flags : `${pattern.flags}g`;
    const re = new RegExp(pattern.source, flags);
    const matches = src.match(re);
    const count = matches ? matches.length : 0;
    if (expected === "at-least-1") {
      if (count < 1) throw new Error(`Expected >=1 match for ${label}, found 0`);
    } else if (count !== expected) {
      throw new Error(`Expected ${expected} match(es) for ${label}, found ${count}`);
    }
    return src.replace(re, replacement);
  }
  const parts = src.split(pattern);
  const count = parts.length - 1;
  if (expected === "at-least-1") {
    if (count < 1) throw new Error(`Expected >=1 match for ${label}, found 0`);
  } else if (count !== expected) {
    throw new Error(`Expected ${expected} match(es) for ${label}, found ${count}`);
  }
  if (typeof replacement === "function") {
    let idx = 0;
    return src.replaceAll(pattern, (m) => replacement(m, idx++));
  }
  return parts.join(replacement);
}

/**
 * Patch rule registry. Every rule preserves the canonical `dsh-termux-*` markers
 * consumed by tests/probes.sh and legacy unmanifested-file detection.
 */
export const PATCH_RULES = [
  {
    id: "jsonl-materialize-link",
    description: "Fall back to same-directory rename() when Android SELinux denies link() on session creation.",
    required: true,
    targets: [{ rel: "dsh-session-persistence-jsonl/lib/index.js", marker: "platformLinkDenied" }],
    apply(src) {
      return replaceExact(
        src,
        /([ \t]*)await link\(tmp, finalPath\);/,
        (_, ind) => [
          `${ind}try {`,
          `${ind}\tawait link(tmp, finalPath);`,
          `${ind}} catch (error) {`,
          `${ind}\tconst errno = error && error.code !== void 0 ? error.code : void 0;`,
          `${ind}\tconst platformLinkDenied = errno !== void 0 && ${LINK_DENIED_CODES}.includes(errno);`,
          `${ind}\tif (platformLinkDenied) {`,
          `${ind}\t\t/* Termux: Android forbids hard links in app-private storage; dynamic import avoids top-level import churn. */`,
          `${ind}\t\tconst { rename } = await import("node:fs/promises");`,
          `${ind}\t\tawait rename(tmp, finalPath);`,
          `${ind}\t} else throw error;`,
          `${ind}}`,
        ].join("\n"),
        1,
        "await link(tmp, finalPath);",
      );
    },
  },
  {
    id: "jsonl-migration-link",
    description: "Fall back to rename() when publishing migrated session generations (index.js & worker.cjs).",
    required: false,
    targets: [
      { rel: "dsh-session-persistence-jsonl/lib/index.js", marker: "dsh-termux-session-link-rename-015" },
      { rel: "dsh-session-persistence-jsonl/lib/worker.cjs", marker: "dsh-termux-session-worker-link-rename-015" },
    ],
    when: (src) => src.includes("await internals.fs.link(staged, currentPath)"),
    apply(src, { marker }) {
      return replaceExact(
        src,
        /([ \t]*)try \{\r?\n([ \t]*)await internals\.fs\.link\(staged, currentPath\);\r?\n\1\} catch \(error\) \{\r?\n[\s\S]*?if \(isEEXIST\(error\)\) return false;\r?\n[\s\S]*?throw error;\r?\n\1\}/,
        (_, ind, inner) => [
          `${ind}try {`,
          `${inner}await internals.fs.link(staged, currentPath);`,
          `${ind}} catch (error) {`,
          `${inner}const errno = error && error.code !== void 0 ? error.code : void 0;`,
          `${inner}const platformLinkDenied = errno !== void 0 && ${LINK_DENIED_CODES}.includes(errno);`,
          `${inner}if (platformLinkDenied) {`,
          `${inner}\t/* ${marker}: Android SELinux forbids hard links; publish migrated generation via rename(). */`,
          `${inner}\tconst { rename } = await import("node:fs/promises");`,
          `${inner}\tawait rename(staged, currentPath);`,
          `${inner}} else {`,
          `${inner}\tif (isEEXIST(error)) return false;`,
          `${inner}\tthrow error;`,
          `${inner}}`,
          `${ind}}`,
        ].join("\n"),
        1,
        "publishCurrentExclusive internals.fs.link",
      );
    },
  },
  {
    id: "fs-local-legacy-link",
    description: "Legacy 0.2.2..0.2.3-alpha.3 dsh-fs-local createIfAbsent link() fallback to rename().",
    required: false,
    targets: [{ rel: "dsh-fs-local/lib/index.js", marker: "platformLinkDenied" }],
    when: (src) => src.includes("await linkFile(tempPath, absolutePath);"),
    apply(src) {
      return replaceExact(
        src,
        /([ \t]*)if \(options\.createIfAbsent\) try \{\r?\n([ \t]*)await linkFile\(tempPath, absolutePath\);\r?\n\1\} catch \(error\) \{\r?\n[ \t]*await throwGuardedCreateFailure\(error, absolutePath, displayPath, inspectPublicationTarget\);\r?\n\1\}/,
        (_, ind, inner) => [
          `${ind}if (options.createIfAbsent) try {`,
          `${inner}await linkFile(tempPath, absolutePath);`,
          `${ind}} catch (error) {`,
          `${inner}const errno = error && error.code !== void 0 ? error.code : void 0;`,
          `${inner}const platformLinkDenied = errno !== void 0 && ${LINK_DENIED_CODES}.includes(errno);`,
          `${inner}if (platformLinkDenied) try {`,
          `${inner}\tawait rename(tempPath, absolutePath);`,
          `${inner}} catch (renameError) {`,
          `${inner}\tawait throwGuardedCreateFailure(renameError, absolutePath, displayPath, inspectPublicationTarget);`,
          `${inner}}`,
          `${inner}else await throwGuardedCreateFailure(error, absolutePath, displayPath, inspectPublicationTarget);`,
          `${ind}}`,
        ].join("\n"),
        1,
        "dsh-fs-local writeFileAtomic createIfAbsent",
      );
    },
  },
  {
    id: "file-ops-create-if-absent",
    description: "Use COPYFILE_EXCL (O_CREAT|O_EXCL) when link() is denied on createIfAbsent (shared file-ops & exec-host daemon).",
    required: false,
    targets: [
      { rel: "dsh-util-file-operations/lib/index.js", marker: "dsh-termux-file-ops-link-fallback" },
      { rel: "dsh-exec-host/lib/daemon.js", marker: "dsh-termux-exec-host-daemon-link-fallback" },
    ],
    when: (src) => src.includes("await (hooks.linkFile ?? fs.link)(tempPath, path);"),
    apply(src, { marker }) {
      return replaceExact(
        src,
        /([ \t]*)if \(options\.createIfAbsent === true\) try \{\r?\n([ \t]*)await \(hooks\.linkFile \?\? fs\.link\)\(tempPath, path\);\r?\n\1\} catch \(error\) \{\r?\n[ \t]*await guardedCreateFailure\(error, path, display\);\r?\n\1\}/,
        (_, ind, inner) => [
          `${ind}if (options.createIfAbsent === true) try {`,
          `${inner}await (hooks.linkFile ?? fs.link)(tempPath, path);`,
          `${ind}} catch (error) {`,
          `${inner}// ${marker}: Android SELinux forbids hardlink(2); COPYFILE_EXCL keeps concurrent createIfAbsent exclusivity.`,
          `${inner}const errno = codeOf(error);`,
          `${inner}const platformLinkDenied = typeof errno === "string" && ${LINK_DENIED_CODES}.includes(errno);`,
          `${inner}if (platformLinkDenied) try {`,
          `${inner}\tawait fs.copyFile(tempPath, path, fs.constants?.COPYFILE_EXCL ?? 1);`,
          `${inner}} catch (copyError) {`,
          `${inner}\tawait guardedCreateFailure(copyError, path, display);`,
          `${inner}}`,
          `${inner}else await guardedCreateFailure(error, path, display);`,
          `${ind}}`,
        ].join("\n"),
        1,
        "fileOperation createIfAbsent link",
      );
    },
  },
  {
    id: "exec-host-ssh-daemon-link",
    description: "Fall back to locked inspect()+renameSync() in the SSH remote bootstrap template for Termux-to-Termux SSH.",
    required: false,
    targets: [{ rel: "dsh-exec-host-ssh/lib/index.js", marker: "dsh-termux-exec-host-ssh-link-fallback" }],
    when: (src) => src.includes("try { fs.linkSync(temporary, daemonPath); }"),
    apply(src, { marker }) {
      return replaceExact(
        src,
        /([ \t]*)try \{ fs\.linkSync\(temporary, daemonPath\); \}\r?\n\1catch \(error\) \{ if \(error\.code !== 'EEXIST'\) throw error; \}/,
        (_, ind) => [
          `${ind}try { fs.linkSync(temporary, daemonPath); }`,
          `${ind}catch (error) {`,
          `${ind}  // ${marker}: Android SELinux forbids hardlink(2)`,
          `${ind}  if (error.code === 'EACCES' || error.code === 'EPERM' || error.code === 'ENOTSUP' || error.code === 'EOPNOTSUPP') {`,
          `${ind}    if (inspect() === null) fs.renameSync(temporary, daemonPath);`,
          `${ind}  } else if (error.code !== 'EEXIST') throw error;`,
          `${ind}}`,
        ].join("\n"),
        1,
        "exec-host-ssh fs.linkSync(temporary, daemonPath)",
      );
    },
  },
  {
    id: "sandbox-landlock-tmpdir",
    description: "Grant os.tmpdir() ($PREFIX/tmp) read-write inside Landlock workspace-write sandboxes.",
    required: true,
    targets: [{ rel: "dsh-sandbox-local/lib/index.js", marker: "dsh-termux-landlock-tmpdir" }],
    apply(src, { marker }) {
      return replaceExact(
        src,
        /([ \t]*)if \(policy\.mode === "workspace-write"\) readWrite\.push\("\/tmp", \.\.\.workspaceWritableRoots\(policy\)\);/,
        (_, ind) => [
          `${ind}// ${marker}: Termux TMPDIR is $PREFIX/tmp, distinct from /tmp; rules bind to inodes at exec time.`,
          `${ind}if (policy.mode === "workspace-write") readWrite.push("/tmp", tmpdir(), ...workspaceWritableRoots(policy));`,
        ].join("\n"),
        1,
        "landlockProfileArgs workspace-write",
      );
    },
  },
  {
    id: "samesite-lax",
    description: "Relax browser session cookies from SameSite=Strict to SameSite=Lax for Android VIEW intent redirects.",
    required: false,
    targets: [
      { rel: "dsh-client-connection/lib/index.js", marker: "dsh-termux-samesite-lax" },
      { rel: "dsh-host-authentication-token/lib/index.js", marker: "dsh-termux-host-auth-samesite-lax" },
      { rel: "dsh-client-remote-connection/lib/index.js", marker: "dsh-termux-remote-sign-cookie-samesite-lax" },
    ],
    when: (src) => src.includes("HttpOnly; SameSite=Strict"),
    apply(src, { marker }) {
      return replaceExact(
        src,
        /^([ \t]*)(.*HttpOnly; SameSite=Strict.*)$/gm,
        (_, ind, line) => `${ind}// ${marker}: Android intent navigation is cross-site; SameSite=Lax allows top-level GET redirects.\n${ind}${line.replaceAll("HttpOnly; SameSite=Strict", "HttpOnly; SameSite=Lax")}`,
        "at-least-1",
        "HttpOnly; SameSite=Strict",
      );
    },
  },
  {
    id: "client-connection-cross-site-navigate",
    description: "Exempt top-level GET/HEAD document navigations from the cross-site Fetch Metadata fence.",
    required: false,
    targets: [{ rel: "dsh-client-connection/lib/index.js", marker: "dsh-termux-cross-site-navigate" }],
    when: (src) => src.includes('ctx.on("webserver/authorize",'),
    apply(src, { marker }) {
      return replaceExact(
        src,
        /([ \t]*)if \(header\(request\.headers, "sec-fetch-site"\) === "cross-site"\) return false;/,
        (_, ind) => [
          `${ind}if (header(request.headers, "sec-fetch-site") === "cross-site") {`,
          `${ind}\t// ${marker}: Android VIEW intents carry Sec-Fetch-Site: cross-site on redirects/reloads.`,
          `${ind}\tconst method = request.method?.toUpperCase();`,
          `${ind}\tconst isTopLevelNav = (method === "GET" || method === "HEAD")`,
          `${ind}\t\t&& header(request.headers, "sec-fetch-mode") === "navigate"`,
          `${ind}\t\t&& header(request.headers, "sec-fetch-dest") === "document";`,
          `${ind}\tif (!isTopLevelNav) return false;`,
          `${ind}}`,
        ].join("\n"),
        1,
        "isTrustedApiRequest sec-fetch-site cross-site",
      );
    },
  },
  {
    id: "attachment-local-durability-and-link",
    description: "Treat unreadable Android ancestors (/data/data, /data, /) as fsync boundaries and fall back on link() denial.",
    required: true,
    targets: [{ rel: "dsh-attachment-local/lib/index.js", marker: "dsh-termux-att-durability" }],
    extraMarkers: ["dsh-termux-att-link-rename-015"],
    apply(src) {
      let out = replaceExact(
        src,
        /([ \t]*)const handle = await open\(path, constants\.O_RDONLY\);/,
        (_, ind) => [
          `${ind}let handle;`,
          `${ind}try {`,
          `${ind}\thandle = await open(path, constants.O_RDONLY);`,
          `${ind}} catch (error) {`,
          `${ind}\t// dsh-termux-att-durability: Android app uid cannot open /data/data, /data, or /; stop ancestor walk.`,
          `${ind}\tif (error?.code === "EACCES" || error?.code === "EPERM") return;`,
          `${ind}\tthrow error;`,
          `${ind}}`,
        ].join("\n"),
        1,
        "syncDirectory open(path, constants.O_RDONLY)",
      );
      out = replaceExact(
        out,
        /([ \t]*)try \{\r?\n([ \t]*)await link\(source, target\);\r?\n\1\} catch \(error\) \{\r?\n[\s\S]*?if \(!\(error instanceof Error && "code" in error && error\.code === "EEXIST"\)\) throw error;\r?\n[ \t]*if \(await digestFile\(target\) !== sha256\) throw new AttachmentError\("Stored attachment failed integrity verification\.", "ATTACHMENT_CORRUPT"\);\r?\n\1\}/,
        (_, ind, inner) => [
          `${ind}try {`,
          `${inner}await link(source, target);`,
          `${ind}} catch (error) {`,
          `${inner}const errno = error instanceof Error && "code" in error ? error.code : void 0;`,
          `${inner}const platformLinkDenied = errno !== void 0 && ${LINK_DENIED_CODES}.includes(errno);`,
          `${inner}if (platformLinkDenied) {`,
          `${inner}\t// dsh-termux-att-link-rename-015: copy alias with wx so existing read-only targets yield EEXIST.`,
          `${inner}\ttry {`,
          `${inner}\t\tawait writeFile(target, await readFile(source), { flag: "wx" });`,
          `${inner}\t} catch (copyError) {`,
          `${inner}\t\tif (!(copyError instanceof Error && "code" in copyError && copyError.code === "EEXIST")) throw copyError;`,
          `${inner}\t}`,
          `${inner}} else if (!(error instanceof Error && "code" in error && error.code === "EEXIST")) throw error;`,
          `${inner}if (await digestFile(target) !== sha256) throw new AttachmentError("Stored attachment failed integrity verification.", "ATTACHMENT_CORRUPT");`,
          `${ind}}`,
        ].join("\n"),
        1,
        "publishImmutableAlias link(source, target)",
      );
      out = replaceExact(
        out,
        /([ \t]*)try \{\r?\n([ \t]*)await link\(staged\.path, target\);\r?\n\1\} catch \(error\) \{\r?\n[\s\S]*?if \(!\(error instanceof Error && "code" in error && error\.code === "EEXIST"\)\) throw error;\r?\n[ \t]*if \(await digestFile\(target\) !== staged\.sha256\) throw new AttachmentError\("Stored attachment failed integrity verification\.", "ATTACHMENT_CORRUPT"\);\r?\n\1\}\r?\n\1await unlink\(staged\.path\);/,
        (_, ind, inner) => [
          `${ind}let renamed = false;`,
          `${ind}try {`,
          `${inner}await link(staged.path, target);`,
          `${ind}} catch (error) {`,
          `${inner}const errno = error instanceof Error && "code" in error ? error.code : void 0;`,
          `${inner}const platformLinkDenied = errno !== void 0 && ${LINK_DENIED_CODES}.includes(errno);`,
          `${inner}if (platformLinkDenied) {`,
          `${inner}\t// dsh-termux-att-link-rename-015: publish staged object via rename() and skip unlink().`,
          `${inner}\tawait rename(staged.path, target);`,
          `${inner}\trenamed = true;`,
          `${inner}} else {`,
          `${inner}\tif (!(error instanceof Error && "code" in error && error.code === "EEXIST")) throw error;`,
          `${inner}\tif (await digestFile(target) !== staged.sha256) throw new AttachmentError("Stored attachment failed integrity verification.", "ATTACHMENT_CORRUPT");`,
          `${inner}}`,
          `${ind}}`,
          `${ind}if (!renamed) await unlink(staged.path);`,
        ].join("\n"),
        1,
        "publishStagedObject link(staged.path, target)",
      );
      return out;
    },
  },
  {
    id: "terminal-bash-default-shell",
    description: "Resolve DEFAULT_BASH_SHELL via PATH ('bash') instead of hardcoded '/bin/bash'.",
    required: true,
    targets: [{ rel: "dsh-terminal-bash/lib/index.js", marker: "dsh-termux-default-bash-shell" }],
    apply(src, { marker }) {
      return replaceExact(
        src,
        /([ \t]*)const DEFAULT_BASH_SHELL = "\/bin\/bash";/,
        (_, ind) => `${ind}// ${marker}: Termux has no /bin/bash ($PREFIX/bin/bash lives on PATH).\n${ind}const DEFAULT_BASH_SHELL = "bash";`,
        1,
        'const DEFAULT_BASH_SHELL = "/bin/bash";',
      );
    },
  },
  {
    id: "terminal-controller-history-tmpdir",
    description: "Place confined agent terminal HISTFILE in os.tmpdir() ($PREFIX/tmp) instead of '/tmp'.",
    required: true,
    targets: [{ rel: "dsh-api-terminal-controller/lib/index.js", marker: "dsh-termux-terminal-history-tmpdir" }],
    apply(src, { marker }) {
      return replaceExact(
        src,
        /([ \t]*)const historyFile = `\/tmp\/dsh-agent-history-\$\{id\}`;/,
        (_, ind) => [
          `${ind}// ${marker}: Termux /tmp is not writable; use os.tmpdir() ($PREFIX/tmp, granted rw by Landlock).`,
          `${ind}const { tmpdir } = await import("node:os");`,
          `${ind}const historyFile = \`\${tmpdir().replace(/\\/+$/, "")}/dsh-agent-history-\${id}\`;`,
        ].join("\n"),
        1,
        "historyFile /tmp/dsh-agent-history-",
      );
    },
  },
  {
    id: "sqlite-link-fallback",
    description: "Fall back to rename() when publishing SQLite archives and route markers on Android.",
    required: false,
    targets: [{ rel: "dsh-session-persistence-sqlite/lib/index.js", marker: "dsh-termux-sqlite-link-fallback" }],
    when: (src) => src.includes("publishNewFileWin32(staging, destination)"),
    apply(src, { marker }) {
      let out = replaceExact(
        src,
        /([ \t]*)else \{\r?\n([ \t]*)await link\(staging, destination\);/,
        (_, ind, inner) => [
          `${ind}else {`,
          `${inner}try {`,
          `${inner}\tawait link(staging, destination);`,
          `${inner}} catch (linkError) {`,
          `${inner}\tconst errno = linkError && typeof linkError === "object" && "code" in linkError ? linkError.code : void 0;`,
          `${inner}\tif (errno !== void 0 && ${LINK_DENIED_CODES}.includes(errno)) {`,
          `${inner}\t\t// ${marker}: Android SELinux forbids hard links; fall back to same-directory rename().`,
          `${inner}\t\tawait rename(staging, destination);`,
          `${inner}\t} else throw linkError;`,
          `${inner}}`,
        ].join("\n"),
        1,
        "archiveSession await link(staging, destination)",
      );
      out = replaceExact(
        out,
        /([ \t]*)if \(error !== null && typeof error === "object" && "code" in error && error\.code === "EEXIST"\) this\.readMarker\(await readFile\(path, "utf8"\), path, id\);/,
        (_, ind) => [
          `${ind}const errno = error !== null && typeof error === "object" && "code" in error ? error.code : void 0;`,
          `${ind}if (errno !== void 0 && ${LINK_DENIED_CODES}.includes(errno)) {`,
          `${ind}\t// ${marker}: publish route marker via same-directory rename().`,
          `${ind}\tawait rename(temporary, path);`,
          `${ind}} else if (errno === "EEXIST") this.readMarker(await readFile(path, "utf8"), path, id);`,
        ].join("\n"),
        1,
        "SqliteSessionPersistence route marker link catch",
      );
      return out;
    },
  },
  {
    id: "liveshare-claim-link-fallback",
    description: "Fall back to renameSync() when publishing LiveShare host claims on Android.",
    required: false,
    targets: [{ rel: "dsh-experimental-liveshare/lib/index.js", marker: "dsh-termux-liveshare-link-fallback" }],
    when: (src) => src.includes("function publishClaim(path, record, hostId)"),
    apply(src, { marker }) {
      return replaceExact(
        src,
        /(function publishClaim\(path, record, hostId\) \{[\s\S]*?linkSync\(staged, path\);[\s\S]*?catch \(error\) \{[\s\S]*?)if \(error\.code !== "EEXIST"\) throw error;/,
        (_, prefix) => [
          `${prefix}const errno = error && typeof error === "object" && "code" in error ? error.code : void 0;`,
          `\t\tif (errno !== void 0 && ${LINK_DENIED_CODES}.includes(errno)) {`,
          `\t\t\t// ${marker}: Android SELinux forbids hard links; fall back to same-directory renameSync().`,
          `\t\t\trenameSync(staged, path);`,
          `\t\t\treturn true;`,
          `\t\t}`,
          `\t\tif (errno !== "EEXIST") throw error;`,
        ].join("\n"),
        1,
        "publishClaim linkSync catch",
      );
    },
  },
  {
    id: "native-command-termux-desktop",
    description: "Enable Termux desktop file opening (termux-open view/chooser/share) and directory reveal (Android DocumentsProvider).",
    required: false,
    targets: [{ rel: "dsh-native-command/lib/index.js", marker: "dsh-termux-native-command-desktop" }],
    when: (src) => src.includes("function canOpenNativePath(internals = {})"),
    apply(src, { marker }) {
      let out = replaceExact(
        src,
        "function present(value) {\n\treturn value !== void 0 && value !== \"\";\n}",
        [
          "function present(value) {",
          "\treturn value !== void 0 && value !== \"\";",
          "}",
          `// ${marker}: Android/Termux desktop detection, file handoff via termux-open,`,
          "// and directory reveal via Android DocumentsProvider (TermuxDocumentsProvider / ExternalStorage).",
          "const TERMUX_FILE_APPS = [",
          "\t{ id: \"termux:open\", name: \"Android\", default: true, icon: null },",
          "\t{ id: \"termux:chooser\", name: \"Android · Choose app\", default: false, icon: null },",
          "\t{ id: \"termux:share\", name: \"Android · Share\", default: false, icon: null }",
          "];",
          "const TERMUX_TEXT_EXTENSIONS = new Set([\".yml\", \".yaml\", \".toml\", \".json\", \".jsonc\", \".json5\", \".jsonl\", \".ini\", \".conf\", \".cfg\", \".properties\", \".env\", \".sh\", \".bash\", \".zsh\", \".fish\", \".ts\", \".tsx\", \".mts\", \".cts\", \".js\", \".jsx\", \".mjs\", \".cjs\", \".py\", \".rb\", \".rs\", \".go\", \".java\", \".kt\", \".kts\", \".c\", \".h\", \".cc\", \".cpp\", \".hpp\", \".cs\", \".php\", \".lua\", \".sql\", \".graphql\", \".gql\", \".xml\", \".css\", \".scss\", \".less\", \".log\", \".diff\", \".patch\", \".lock\"]);",
          "const TERMUX_TEXT_BASENAMES = new Set([\"makefile\", \"dockerfile\", \"license\", \"readme\", \"changelog\", \"procfile\", \"gemfile\", \"rakefile\", \"justfile\", \"vagrantfile\", \"caddyfile\", \".env\", \".gitignore\", \".gitattributes\", \".editorconfig\", \".dockerignore\", \".npmrc\", \".nvmrc\", \".bashrc\", \".zshrc\", \".profile\"]);",
          "function termuxContentType(filePath, forceText = false) {",
          "\tif (forceText) return \"text/plain\";",
          "\tconst base = filePath.slice(Math.max(filePath.lastIndexOf(\"/\"), filePath.lastIndexOf(\"\\\\\")) + 1).toLowerCase();",
          "\tif (TERMUX_TEXT_BASENAMES.has(base) || base.startsWith(\".env.\") || TERMUX_TEXT_EXTENSIONS.has(extname(base))) return \"text/plain\";",
          "\treturn null;",
          "}",
          "function isTermuxDesktop(env) {",
          "\treturn present(env.TERMUX_VERSION) || typeof env.PREFIX === \"string\" && env.PREFIX.includes(\"com.termux\");",
          "}",
          "function termuxAndroidUserId(env) {",
          "\tconst raw = env.TERMUX__USER_ID;",
          "\treturn typeof raw === \"string\" && /^(?:0|[1-9][0-9]*)$/.test(raw) ? raw : \"0\";",
          "}",
          "function termuxDirectoryContentUri(dirPath, env) {",
          "\tconst normalized = dirPath.length > 1 ? dirPath.replace(/\\/+$/, \"\") : dirPath;",
          "\tconst termuxHome = (present(env.HOME) ? env.HOME : \"/data/data/com.termux/files/home\").replace(/\\/+$/, \"\");",
          "\tif (normalized === termuxHome || normalized.startsWith(`${termuxHome}/`)) {",
          "\t\treturn `content://com.termux.documents/document/${encodeURIComponent(normalized)}`;",
          "\t}",
          "\tfor (const root of [\"/storage/emulated/0\", \"/sdcard\"]) {",
          "\t\tif (normalized === root || normalized.startsWith(`${root}/`)) {",
          "\t\t\tconst rel = normalized.slice(root.length).replace(/^\\/+/, \"\");",
          "\t\t\treturn `content://com.android.externalstorage.documents/document/${encodeURIComponent(`primary:${rel}`)}`;",
          "\t\t}",
          "\t}",
          "\treturn null;",
          "}",
          "async function openTermuxDirectory(dirPath, signal, run, env) {",
          "\tlet target = dirPath;",
          "\ttry {",
          "\t\tconst { realpath } = await import(\"node:fs/promises\");",
          "\t\ttarget = await realpath(dirPath);",
          "\t} catch {}",
          "\tconst uri = termuxDirectoryContentUri(target, env);",
          "\tif (uri !== null) {",
          "\t\ttry {",
          "\t\t\tawait run(\"am\", [",
          "\t\t\t\t\"start\",",
          "\t\t\t\t\"--user\",",
          "\t\t\t\ttermuxAndroidUserId(env),",
          "\t\t\t\t\"-a\",",
          "\t\t\t\t\"android.intent.action.VIEW\",",
          "\t\t\t\t\"-d\",",
          "\t\t\t\turi,",
          "\t\t\t\t\"-t\",",
          "\t\t\t\t\"vnd.android.document/directory\"",
          "\t\t\t], signal, \"hidden\");",
          "\t\t\treturn;",
          "\t\t} catch {",
          "\t\t\tsignal.throwIfAborted();",
          "\t\t}",
          "\t}",
          "\tawait run(\"termux-open\", [target], signal, \"hidden\");",
          "}",
          "async function openTermuxPath(path, signal, run, env, mode = \"view\", contentType = null) {",
          "\tlet isDir = false;",
          "\ttry {",
          "\t\tisDir = (await stat(path)).isDirectory();",
          "\t} catch {}",
          "\tif (isDir) {",
          "\t\tawait openTermuxDirectory(path, signal, run, env);",
          "\t\treturn;",
          "\t}",
          "\tconst mime = contentType ?? termuxContentType(path, false);",
          "\tconst mimeArgs = mime === null ? [] : [\"--content-type\", mime];",
          "\tif (mode === \"chooser\") {",
          "\t\tawait run(\"termux-open\", [\"--view\", \"--chooser\", ...mimeArgs, path], signal, \"hidden\");",
          "\t\treturn;",
          "\t}",
          "\tif (mode === \"share\") {",
          "\t\tawait run(\"termux-open\", [\"--send\", ...mimeArgs, path], signal, \"hidden\");",
          "\t\treturn;",
          "\t}",
          "\tawait run(\"termux-open\", [\"--view\", ...mimeArgs, path], signal, \"hidden\");",
          "}",
        ].join("\n"),
        1,
        "function present(value)",
      );
      out = replaceExact(
        out,
        [
          "\tif (platform === \"linux\") {",
          "\t\tif (wsl) {",
          "\t\t\tawait openWslPath(path, signal, run);",
          "\t\t\treturn;",
          "\t\t}",
          "\t\tawait run(\"xdg-open\", [path], signal, \"hidden\");",
          "\t\treturn;",
          "\t}",
        ].join("\n"),
        [
          "\tif (platform === \"linux\") {",
          "\t\tif (wsl) {",
          "\t\t\tawait openWslPath(path, signal, run);",
          "\t\t\treturn;",
          "\t\t}",
          "\t\tif (isTermuxDesktop(env)) {",
          "\t\t\tawait openTermuxPath(path, signal, run, env, \"view\", intent === \"text-editor\" ? \"text/plain\" : null);",
          "\t\t\treturn;",
          "\t\t}",
          "\t\tawait run(\"xdg-open\", [path], signal, \"hidden\");",
          "\t\treturn;",
          "\t}",
        ].join("\n"),
        1,
        "openNativePathWithIntent linux branch",
      );
      out = replaceExact(
        out,
        "\treturn isWsl(internals) || present(env.DISPLAY) || present(env.WAYLAND_DISPLAY);",
        "\treturn isWsl(internals) || present(env.DISPLAY) || present(env.WAYLAND_DISPLAY) || isTermuxDesktop(env);",
        1,
        "canOpenNativePath linux return",
      );
      out = replaceExact(
        out,
        [
          "\tif (manager === \"directory\") {",
          "\t\tawait run(\"xdg-open\", [dirname(path)], signal, \"hidden\");",
          "\t\treturn;",
          "\t}",
        ].join("\n"),
        [
          "\tif (manager === \"directory\") {",
          "\t\tconst env = internals.env ?? process.env;",
          "\t\tif (isTermuxDesktop(env)) {",
          "\t\t\tawait openTermuxDirectory(dirname(path), signal, run, env);",
          "\t\t\treturn;",
          "\t\t}",
          "\t\tawait run(\"xdg-open\", [dirname(path)], signal, \"hidden\");",
          "\t\treturn;",
          "\t}",
        ].join("\n"),
        1,
        "revealNativePath directory branch",
      );
      out = replaceExact(
        out,
        "\tif (target.platform === \"linux\") return linuxFileApplications(path, signal, run, internals.env ?? process.env);",
        [
          "\tif (target.platform === \"linux\") {",
          "\t\tconst env = internals.env ?? process.env;",
          "\t\tif (isTermuxDesktop(env)) return TERMUX_FILE_APPS.map((entry) => ({ ...entry }));",
          "\t\treturn linuxFileApplications(path, signal, run, env);",
          "\t}",
        ].join("\n"),
        1,
        "queryFileApplications linux branch",
      );
      out = replaceExact(
        out,
        [
          "\tif (target.platform === \"linux\") await run(\"gio\", [",
          "\t\t\"launch\",",
          "\t\tapplication,",
          "\t\tpath",
          "\t], signal, \"hidden\");",
        ].join("\n"),
        [
          "\tif (target.platform === \"linux\") {",
          "\t\tconst env = internals.env ?? process.env;",
          "\t\tif (isTermuxDesktop(env)) {",
          "\t\t\tconst mode = application === \"termux:chooser\" ? \"chooser\" : application === \"termux:share\" ? \"share\" : \"view\";",
          "\t\t\tawait openTermuxPath(path, signal, run, env, mode);",
          "\t\t} else {",
          "\t\t\tawait run(\"gio\", [",
          "\t\t\t\t\"launch\",",
          "\t\t\t\tapplication,",
          "\t\t\t\tpath",
          "\t\t\t], signal, \"hidden\");",
          "\t\t}",
          "\t}",
        ].join("\n"),
        1,
        "openNativeFileApplication linux branch",
      );
      return out;
    },
  },
  {
    id: "open-in-app-termux-filemanager",
    description: "Route workspace filemanager xdg-open launches through openNativePath so Termux opens directories via DocumentsProvider.",
    required: false,
    targets: [{ rel: "dsh-host-open-in-app/lib/index.js", marker: "dsh-termux-open-in-app-filemanager" }],
    when: (src) => src.includes('case "shell-open": return runShellOpen(path, watchMs, internals);'),
    apply(src, { marker }) {
      return replaceExact(
        src,
        [
          "\t\tcase \"argv\": try {",
          "\t\t\tawait internals.launch(launch.command, launchArgs(launch.args, path), {",
          "\t\t\t\twatchMs,",
          "\t\t\t\t...launch.env === void 0 ? {} : { env: launch.env },",
          "\t\t\t\t...launch.windowsHide === void 0 ? {} : { windowsHide: launch.windowsHide }",
          "\t\t\t});",
          "\t\t\treturn \"launched\";",
          "\t\t} catch (error) {",
          "\t\t\treturn isMissingExecutable(error) ? \"missing\" : \"failed\";",
          "\t\t}",
        ].join("\n"),
        [
          "\t\tcase \"argv\": {",
          `\t\t\t// ${marker}: route workspace filemanager xdg-open through openNativePath so directories open via TermuxDocumentsProvider.`,
          "\t\t\tconst termuxEnv = internals.env ?? process.env;",
          "\t\t\tif ((Boolean(termuxEnv.TERMUX_VERSION) || typeof termuxEnv.PREFIX === \"string\" && termuxEnv.PREFIX.includes(\"com.termux\")) && (launch.command === \"xdg-open\" || launch.command.endsWith(\"/xdg-open\"))) {",
          "\t\t\t\treturn runShellOpen(path, watchMs, internals);",
          "\t\t\t}",
          "\t\t\ttry {",
          "\t\t\t\tawait internals.launch(launch.command, launchArgs(launch.args, path), {",
          "\t\t\t\t\twatchMs,",
          "\t\t\t\t\t...launch.env === void 0 ? {} : { env: launch.env },",
          "\t\t\t\t\t...launch.windowsHide === void 0 ? {} : { windowsHide: launch.windowsHide }",
          "\t\t\t\t});",
          "\t\t\t\treturn \"launched\";",
          "\t\t\t} catch (error) {",
          "\t\t\t\treturn isMissingExecutable(error) ? \"missing\" : \"failed\";",
          "\t\t\t}",
          "\t\t}",
        ].join("\n"),
        1,
        "runLaunch argv xdg-open branch",
      );
    },
  },
];

export const GLOBAL_INVARIANTS = [
  {
    id: "no-samesite-strict",
    files: [
      "dsh-client-connection/lib/index.js",
      "dsh-host-authentication-token/lib/index.js",
      "dsh-client-remote-connection/lib/index.js",
    ],
    check: (src) => !src.includes("HttpOnly; SameSite=Strict"),
    message: "unpatched 'HttpOnly; SameSite=Strict' remains",
  },
  {
    id: "no-bin-bash-default",
    files: ["dsh-terminal-bash/lib/index.js"],
    check: (src) => !src.includes('DEFAULT_BASH_SHELL = "/bin/bash"'),
    message: "hardcoded DEFAULT_BASH_SHELL = \"/bin/bash\" remains",
  },
  {
    id: "no-hardcoded-agent-history-tmp",
    files: ["dsh-api-terminal-controller/lib/index.js"],
    check: (src) => !src.includes("`/tmp/dsh-agent-history-"),
    message: "hardcoded /tmp/dsh-agent-history- remains",
  },
];
