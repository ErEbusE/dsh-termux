#!/usr/bin/env bash
# tests/probes.sh — isolated behavior probes against a patched dsh tree.
#
# Exercises the real Android/Termux adaptations without touching the user's
# live runtime (~/.local/opt/dsh-termux or legacy ~/.local/opt/dsh-termux-runtime),
# ~/.dsh, ~/.local/bin, or ~/.bashrc. Requires a pre-installed, patched <app_dir>.
#
# Usage:
#   bash tests/probes.sh <app_dir> [node_bin]
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK_DIR="${1:-}"
DEFAULT_NODE="$HOME/.local/opt/dsh-termux/node/bin/node"
[ -x "$DEFAULT_NODE" ] || DEFAULT_NODE="$HOME/.local/opt/dsh-termux-runtime/node/bin/node"
NODE_BIN="${2:-$DEFAULT_NODE}"

if [ -z "$WORK_DIR" ] || [ ! -d "$WORK_DIR/node_modules/@deepseek-ai/dsh" ]; then
  echo "Usage: bash tests/probes.sh <app_dir> [node_bin]" >&2
  echo "  <app_dir> must contain node_modules/@deepseek-ai/dsh" >&2
  exit 2
fi
if [ ! -x "$NODE_BIN" ]; then
  echo "FAIL [probe]: node binary not executable: $NODE_BIN" >&2
  exit 1
fi

WORK_REAL="$(cd "$WORK_DIR" && pwd -P)"
for live_rt in "${HOME}/.local/opt/dsh-termux" "${HOME}/.local/opt/dsh-termux-runtime"; do
  case "$WORK_REAL" in
    "$live_rt"|"$live_rt"/*)
      echo "FAIL [probe]: refusing to run probes against live runtime ($WORK_REAL)" >&2
      exit 1 ;;
  esac
done

# shellcheck source=../lib/common.sh
source "$REPO/lib/common.sh"

TMP="$(mktemp -d "$REPO/.test-probes.XXXXXX")"
trap 'chmod -R u+rwx "$TMP" 2>/dev/null || true; rm -rf "$TMP"' EXIT INT TERM

# --- 1. JS behavior probes (fs-local, sandbox-local, attachment-local, terminal-bash)
run_glibc_node "$NODE_BIN" --input-type=module - "$WORK_REAL" "$TMP" <<'MJS'
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { pathToFileURL } from "node:url";

const [workDir, tmpDir] = process.argv.slice(2);
const pkgUrl = (rel) => pathToFileURL(path.join(workDir, "node_modules", rel)).href;

// Probe 1: dsh-fs-local / dsh-util-file-operations write (createIfAbsent) survives EACCES: link
{
  const dest = path.join(tmpDir, "fs-local-create.txt");
  const eaccesLink = async () => {
    const err = new Error("EACCES: permission denied, link");
    err.code = "EACCES";
    throw err;
  };
  const fileOpsFile = path.join(workDir, "node_modules/@deepseek-ai/dsh-util-file-operations/lib/index.js");
  if (fs.existsSync(fileOpsFile)) {
    const fileOpsSrc = fs.readFileSync(fileOpsFile, "utf8");
    assert.match(fileOpsSrc, /dsh-termux-file-ops-link-fallback/, "missing file-operations link-fallback marker");
    const { fileOperation } = await import(pkgUrl("@deepseek-ai/dsh-util-file-operations/lib/index.js"));
    const fsPromises = await import("node:fs/promises");
    const res = await fileOperation(
      {
        op: "write",
        path: dest,
        display: dest,
        content: "hello-termux\n",
        expected: { kind: "createIfAbsent" },
        basisMaxBytes: 1024,
      },
      {
        fs: fsPromises,
        path,
        platform: process.platform,
        cwd: tmpDir,
        hooks: { linkFile: eaccesLink },
      }
    );
    assert.equal(res.operation, "create");
    assert.equal(fs.readFileSync(dest, "utf8"), "hello-termux\n");
    await assert.rejects(
      () =>
        fileOperation(
          {
            op: "write",
            path: dest,
            display: dest,
            content: "overwrite-attempt\n",
            expected: { kind: "createIfAbsent" },
            basisMaxBytes: 1024,
          },
          {
            fs: fsPromises,
            path,
            platform: process.platform,
            cwd: tmpDir,
            hooks: { linkFile: eaccesLink },
          }
        ),
      (err) => err && err.code === "FS_NOT_OBSERVED"
    );
    // Concurrent race: two createIfAbsent callers passing inspectTemp together
    // must still produce exactly 1 success and 1 FS_NOT_OBSERVED via COPYFILE_EXCL.
    for (let round = 0; round < 5; round++) {
      const raceDest = path.join(tmpDir, `fs-local-race-${round}.txt`);
      let arrived = 0;
      let release;
      const gate = new Promise((resolve) => { release = resolve; });
      const barrier = async () => {
        arrived += 1;
        if (arrived === 2) release();
        await gate;
      };
      const attempt = (body) =>
        fileOperation(
          {
            op: "write",
            path: raceDest,
            display: raceDest,
            content: body,
            expected: { kind: "createIfAbsent" },
            basisMaxBytes: 1024,
          },
          {
            fs: fsPromises,
            path,
            platform: process.platform,
            cwd: tmpDir,
            hooks: { linkFile: eaccesLink, inspectTemp: barrier },
          }
        );
      const settled = await Promise.allSettled([attempt("writer-a\n"), attempt("writer-b\n")]);
      const ok = settled.filter((r) => r.status === "fulfilled");
      const err = settled.filter((r) => r.status === "rejected");
      assert.equal(ok.length, 1, `race round ${round}: expected 1 create winner, got ${ok.length}`);
      assert.equal(err.length, 1, `race round ${round}: expected 1 rejection, got ${err.length}`);
      assert.equal(err[0].reason?.code, "FS_NOT_OBSERVED", `race round ${round}: unexpected error ${err[0].reason?.code}`);
    }
    console.log("OK [probe]: dsh-util-file-operations createIfAbsent falls back to copyFile(COPYFILE_EXCL) on EACCES: link (concurrent race verified)");
  } else {
    const { LocalFileSystem } = await import(pkgUrl("@deepseek-ai/dsh-fs-local/lib/index.js"));
    const receiver = {
      withLock: (_key, fn) => fn(),
      writeTarget: async () => null,
      config: { diffBasisMaxBytes: 1024 },
      internals: { linkFile: eaccesLink },
      versionAfterWrite: () => "ok",
    };
    const res = await LocalFileSystem.prototype.writeText.call(
      receiver,
      { targetKey: dest, displayPath: dest },
      "hello-termux\n",
      { kind: "createIfAbsent" }
    );
    assert.equal(res.operation, "create");
    assert.equal(fs.readFileSync(dest, "utf8"), "hello-termux\n");
    console.log("OK [probe]: dsh-fs-local createIfAbsent falls back to rename on EACCES: link");
  }
  const execHostDaemon = path.join(workDir, "node_modules/@deepseek-ai/dsh-exec-host/lib/daemon.js");
  if (fs.existsSync(execHostDaemon)) {
    const daemonSrc = fs.readFileSync(execHostDaemon, "utf8");
    assert.match(daemonSrc, /dsh-termux-exec-host-daemon-link-fallback/, "missing exec-host daemon link-fallback marker");
    execFileSync(process.execPath, ["--check", execHostDaemon], { stdio: "pipe" });
    console.log("OK [probe]: dsh-exec-host/lib/daemon.js carries link-fallback marker and passes syntax check");
  }
  const execHostSsh = path.join(workDir, "node_modules/@deepseek-ai/dsh-exec-host-ssh/lib/index.js");
  if (fs.existsSync(execHostSsh)) {
    const sshSrc = fs.readFileSync(execHostSsh, "utf8");
    assert.match(sshSrc, /dsh-termux-exec-host-ssh-link-fallback/, "missing exec-host-ssh link-fallback marker");
    execFileSync(process.execPath, ["--check", execHostSsh], { stdio: "pipe" });
    console.log("OK [probe]: dsh-exec-host-ssh/lib/index.js carries link-fallback marker and passes syntax check");
  }
  const remoteConnFile = path.join(workDir, "node_modules/@deepseek-ai/dsh-client-remote-connection/lib/index.js");
  if (fs.existsSync(remoteConnFile)) {
    const remoteSrc = fs.readFileSync(remoteConnFile, "utf8");
    assert.ok(!remoteSrc.includes("HttpOnly; SameSite=Strict"), "unpatched HttpOnly; SameSite=Strict in dsh-client-remote-connection");
    assert.match(remoteSrc, /dsh-termux-remote-(sign-cookie-)?samesite-lax/, "missing remote-connection SameSite=Lax marker");
    execFileSync(process.execPath, ["--check", remoteConnFile], { stdio: "pipe" });
    console.log("OK [probe]: dsh-client-remote-connection patched to SameSite=Lax (no HttpOnly; SameSite=Strict)");
  }
}

// Probe 2: dsh-sandbox-local Landlock grants include os.tmpdir() and allow writing $TMPDIR
{
  const sandboxSrc = fs.readFileSync(path.join(workDir, "node_modules/@deepseek-ai/dsh-sandbox-local/lib/index.js"), "utf8");
  assert.match(sandboxSrc, /dsh-termux-landlock-tmpdir/, "missing landlock tmpdir marker");
  const llBin = path.join(workDir, "node_modules/@deepseek-ai/node-addon-system-linux-arm64/bin/landlock-run");
  if (fs.existsSync(llBin)) {
    const rw = ["/dev/null", "/tmp", os.tmpdir(), tmpDir];
    const args = ["--ro", "/", ...rw.flatMap((r) => ["--rw", r]), "--", "/bin/sh", "-c", 'f="$TMPDIR/dsh-probe-$$"; echo ok > "$f" && rm -f "$f" && echo PASS'];
    const out = execFileSync(llBin, args, { encoding: "utf8", env: { ...process.env, TMPDIR: os.tmpdir() } }).trim();
    assert.equal(out, "PASS");
    console.log("OK [probe]: landlock-run allows $TMPDIR with os.tmpdir() grant");

    const termCtrlFile = path.join(workDir, "node_modules/@deepseek-ai/dsh-api-terminal-controller/lib/index.js");
    if (fs.existsSync(termCtrlFile)) {
      const termCtrlSrc = fs.readFileSync(termCtrlFile, "utf8");
      assert.match(termCtrlSrc, /dsh-termux-terminal-history-tmpdir/, "missing terminal-controller history tmpdir marker");
      assert.ok(!termCtrlSrc.includes("`/tmp/dsh-agent-history-"), "hardcoded /tmp/dsh-agent-history- still present");
      execFileSync(process.execPath, ["--check", termCtrlFile], { stdio: "pipe" });
      const histPath = path.join(os.tmpdir(), `dsh-agent-history-probe-${process.pid}`);
      const histArgs = ["--ro", "/", ...rw.flatMap((r) => ["--rw", r]), "--", "bash", "-c", "history -s probe_ok && history -a"];
      const histRes = execFileSync(llBin, histArgs, {
        encoding: "utf8",
        env: { ...process.env, HISTFILE: histPath },
        stdio: ["ignore", "pipe", "pipe"],
      });
      assert.equal(histRes.trim(), "");
      assert.ok(fs.readFileSync(histPath, "utf8").includes("probe_ok"), "HISTFILE did not record command under Landlock");
      execFileSync("rm", ["-f", "--", histPath], { cwd: "/" });
      assert.equal(fs.existsSync(histPath), false, "removeHistory rm from cwd='/' did not delete HISTFILE");
      console.log("OK [probe]: dsh-api-terminal-controller uses os.tmpdir() HISTFILE (writable under Landlock and cleaned from cwd='/')");
    }
  } else {
    console.log("SKIP [probe]: landlock-run binary not present on this platform");
  }
}

// Probe 3: dsh-attachment-local commits 1x1 PNG through unreadable (0311) ancestor
{
  const att = await import(pkgUrl("@deepseek-ai/dsh-attachment-local/lib/index.js"));
  const attSrc = fs.readFileSync(path.join(workDir, "node_modules/@deepseek-ai/dsh-attachment-local/lib/index.js"), "utf8");
  assert.match(attSrc, /dsh-termux-att-durability/, "missing attachment durability marker");
  assert.match(attSrc, /dsh-termux-att-link-rename-015/, "missing attachment link-rename marker");
  const wall = path.join(tmpDir, "unreadable-ancestor");
  const home = path.join(wall, "dsh-home");
  fs.mkdirSync(home, { recursive: true });
  fs.chmodSync(wall, 0o311);
  // Minimal valid 1x1 transparent PNG
  const png = Buffer.from(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=",
    "base64"
  );
  try {
    const root = path.join(home, "attachments", "v1");
    const limits = {
      maxImageBytes: att.DEFAULT_MAX_IMAGE_BYTES,
      maxImageDimension: att.DEFAULT_MAX_IMAGE_DIMENSION,
      maxImagePixels: att.DEFAULT_MAX_IMAGE_PIXELS,
    };
    const policy = {
      maxBytes: att.DEFAULT_NORMALIZED_IMAGE_MAX_BYTES,
      maxDimension: att.DEFAULT_NORMALIZED_IMAGE_MAX_DIMENSION,
      maxPixels: att.DEFAULT_NORMALIZED_IMAGE_MAX_PIXELS,
    };
    const saved = await att.saveImageFile(root, { data: png, mediaType: "image/png" }, limits, policy);
    assert.ok(saved && saved.attachmentId, "expected saved attachment with attachmentId");
    console.log("OK [probe]: dsh-attachment-local saved PNG through 0311 ancestor (" + saved.attachmentId + ")");
  } finally {
    fs.chmodSync(wall, 0o700);
  }
}

// Probe 4: dsh-terminal-bash uses PATH "bash" and node-pty spawns it
{
  const termSrc = fs.readFileSync(path.join(workDir, "node_modules/@deepseek-ai/dsh-terminal-bash/lib/index.js"), "utf8");
  assert.match(termSrc, /dsh-termux-default-bash-shell/, "missing terminal-bash marker");
  assert.match(termSrc, /const DEFAULT_BASH_SHELL = "bash";/, "DEFAULT_BASH_SHELL not patched to bash");
  const pty = (await import(pkgUrl("node-pty/lib/index.js"))).default ?? await import(pkgUrl("node-pty/lib/index.js"));
  await new Promise((resolve, reject) => {
    let out = "";
    const t = pty.spawn("bash", ["-c", "echo pty-probe-ok"], { cwd: tmpDir, env: process.env });
    t.onData((d) => { out += d; });
    t.onExit(({ exitCode }) => {
      if (exitCode === 0 && out.includes("pty-probe-ok")) resolve();
      else reject(new Error(`node-pty failed: exit=${exitCode} out=${JSON.stringify(out)}`));
    });
  });
  console.log("OK [probe]: dsh-terminal-bash uses PATH 'bash' and node-pty spawns cleanly");
}

// Probe 5: 0.2.3+ bundled glibc dsoffice executable (when present)
{
  const dsoffice = path.join(workDir, "node_modules/@deepseek-ai/libreoffice-kit-linux-arm64-glibc/bin/dsoffice");
  if (fs.existsSync(dsoffice)) {
    let out = "";
    try {
      out = execFileSync(dsoffice, ["--help"], { encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] });
    } catch (e) {
      out = String(e.stdout || "") + String(e.stderr || "");
      assert.notEqual(e.code, "ENOENT", "dsoffice failed with ENOENT (ELF interpreter not patched?)");
    }
    assert.ok(out.length > 0, "dsoffice produced no output");
    console.log("OK [probe]: libreoffice-kit dsoffice executes directly on Termux");
  }
}

// Probe 6: dsh-native-command & dsh-host-open-in-app Termux desktop integration
{
  const ncFile = path.join(workDir, "node_modules/@deepseek-ai/dsh-native-command/lib/index.js");
  if (fs.existsSync(ncFile)) {
    const ncSrc = fs.readFileSync(ncFile, "utf8");
    assert.match(ncSrc, /dsh-termux-native-command-desktop/, "missing native-command Termux desktop marker");
    execFileSync(process.execPath, ["--check", ncFile], { stdio: "pipe" });
    const nc = await import(pkgUrl("@deepseek-ai/dsh-native-command/lib/index.js"));
    const calls = [];
    const mockRun = async (command, args) => {
      calls.push({ command, args });
      return { stdout: "", stderr: "" };
    };
    const signal = new AbortController().signal;
    const headlessEnv = {};
    const termuxHome = "/data/data/com.termux/files/home";
    const termuxEnv = { TERMUX_VERSION: "0.119.0", HOME: termuxHome, PATH: "" };
    const termuxInternals = { platform: "linux", osRelease: "6.1.0-android", env: termuxEnv, run: mockRun };

    assert.equal(nc.canOpenNativePath({ platform: "linux", osRelease: "6.8.0-generic", env: headlessEnv }), false);
    assert.equal(nc.canOpenNativePath(termuxInternals), true);

    const apps = await nc.nativeFileApplications(`${termuxHome}/a.md`, signal, termuxInternals);
    assert.equal(apps.length, 3, `expected 3 Termux file apps, got ${apps.length}`);
    assert.equal(apps[0].id, "termux:open");
    assert.equal(apps[0].default, true);
    assert.equal(apps[1].id, "termux:chooser");
    assert.equal(apps[2].id, "termux:share");
    assert.equal(calls.length, 0, "nativeFileApplications should not invoke gio on Termux");

    await nc.openNativeAssociatedPath(`${termuxHome}/a.md`, signal, termuxInternals);
    assert.deepEqual(calls.pop(), { command: "termux-open", args: ["--view", `${termuxHome}/a.md`] });

    await nc.openNativeFileApplication(`${termuxHome}/a.md`, "termux:open", signal, termuxInternals);
    assert.deepEqual(calls.pop(), { command: "termux-open", args: ["--view", `${termuxHome}/a.md`] });

    await nc.openNativeFileApplication(`${termuxHome}/a.md`, "termux:chooser", signal, termuxInternals);
    assert.deepEqual(calls.pop(), { command: "termux-open", args: ["--view", "--chooser", `${termuxHome}/a.md`] });

    await nc.openNativeFileApplication(`${termuxHome}/a.md`, "termux:share", signal, termuxInternals);
    assert.deepEqual(calls.pop(), { command: "termux-open", args: ["--send", `${termuxHome}/a.md`] });

    await nc.openNativeTextFile(`${termuxHome}/.dsh/cordis.patch.yml`, signal, termuxInternals);
    assert.deepEqual(calls.pop(), {
      command: "termux-open",
      args: ["--view", "--content-type", "text/plain", `${termuxHome}/.dsh/cordis.patch.yml`],
    });

    await nc.openNativeAssociatedPath(`${termuxHome}/app.ts`, signal, termuxInternals);
    assert.deepEqual(calls.pop(), {
      command: "termux-open",
      args: ["--view", "--content-type", "text/plain", `${termuxHome}/app.ts`],
    });

    await nc.openNativeFileApplication(`${termuxHome}/cordis.patch.yml`, "termux:chooser", signal, termuxInternals);
    assert.deepEqual(calls.pop(), {
      command: "termux-open",
      args: ["--view", "--chooser", "--content-type", "text/plain", `${termuxHome}/cordis.patch.yml`],
    });

    await nc.openNativeAssociatedPath(`${termuxHome}/Makefile`, signal, termuxInternals);
    assert.deepEqual(calls.pop(), {
      command: "termux-open",
      args: ["--view", "--content-type", "text/plain", `${termuxHome}/Makefile`],
    });

    await assert.rejects(
      () => nc.openNativeFileApplication(`${termuxHome}/a.md`, "bad:app", signal, termuxInternals),
      /not registered/,
    );

    await nc.revealNativePath(`${termuxHome}/proj/中文 文件.md`, signal, termuxInternals);
    assert.deepEqual(calls.pop(), {
      command: "am",
      args: [
        "startservice",
        "--user",
        "0",
        "-n",
        "com.termux/com.termux.app.RunCommandService",
        "-a",
        "com.termux.RUN_COMMAND",
        "--es",
        "com.termux.RUN_COMMAND_PATH",
        "/data/data/com.termux/files/usr/bin/bash",
        "--es",
        "com.termux.RUN_COMMAND_WORKDIR",
        `${termuxHome}/proj`,
        "--es",
        "com.termux.RUN_COMMAND_LABEL",
        "proj",
        "--ez",
        "com.termux.RUN_COMMAND_BACKGROUND",
        "false",
        "--es",
        "com.termux.RUN_COMMAND_SESSION_ACTION",
        "0",
      ],
    });

    await nc.revealNativePath("/storage/emulated/0/Download/report.pdf", signal, termuxInternals);
    assert.deepEqual(calls.pop(), {
      command: "am",
      args: [
        "start",
        "--user",
        "0",
        "-a",
        "android.intent.action.VIEW",
        "-d",
        "content://com.android.externalstorage.documents/document/primary%3ADownload",
        "-t",
        "vnd.android.document/directory",
        "-p",
        "com.google.android.documentsui",
      ],
    });

    // External storage fallback: google documentsui fails -> retry com.android.documentsui
    {
      const fbCalls = [];
      const fbRun = async (command, args) => {
        fbCalls.push({ command, args });
        if (args.includes("com.google.android.documentsui")) throw new Error("google documentsui unavailable");
        return { stdout: "", stderr: "" };
      };
      await nc.revealNativePath("/storage/emulated/0/Download/report.pdf", signal, { ...termuxInternals, run: fbRun });
      assert.equal(fbCalls.length, 2, `expected 2 attempts on google docs fallback, got ${fbCalls.length}`);
      assert.equal(fbCalls[0].args.at(-1), "com.google.android.documentsui");
      assert.equal(fbCalls[1].args.at(-1), "com.android.documentsui");
    }

    // External storage fallback: both DocumentsUI packages fail -> Termux RunCommandService
    {
      const fbCalls = [];
      const fbRun = async (command, args) => {
        fbCalls.push({ command, args });
        if (args[0] === "start" && args.includes("vnd.android.document/directory")) throw new Error("no documentsui");
        return { stdout: "", stderr: "" };
      };
      await nc.revealNativePath("/storage/emulated/0/Download/report.pdf", signal, { ...termuxInternals, run: fbRun });
      assert.equal(fbCalls.length, 3, `expected 3 attempts on full fallback, got ${fbCalls.length}`);
      assert.equal(fbCalls[0].args.at(-1), "com.google.android.documentsui");
      assert.equal(fbCalls[1].args.at(-1), "com.android.documentsui");
      assert.deepEqual(fbCalls[2], {
        command: "am",
        args: [
          "startservice",
          "--user",
          "0",
          "-n",
          "com.termux/com.termux.app.RunCommandService",
          "-a",
          "com.termux.RUN_COMMAND",
          "--es",
          "com.termux.RUN_COMMAND_PATH",
          "/data/data/com.termux/files/usr/bin/bash",
          "--es",
          "com.termux.RUN_COMMAND_WORKDIR",
          "/storage/emulated/0/Download",
          "--es",
          "com.termux.RUN_COMMAND_LABEL",
          "Download",
          "--ez",
          "com.termux.RUN_COMMAND_BACKGROUND",
          "false",
          "--es",
          "com.termux.RUN_COMMAND_SESSION_ACTION",
          "0",
        ],
      });
    }

    const realDir = path.join(tmpDir, "termux-dir-probe");
    fs.mkdirSync(realDir, { recursive: true });
    const realDirResolved = fs.realpathSync(realDir);
    const tmpReal = fs.realpathSync(tmpDir);
    await nc.openNativePath(realDir, signal, {
      platform: "linux",
      osRelease: "6.1.0-android",
      env: { TERMUX_VERSION: "0.119.0", HOME: tmpReal, SHELL: "/data/data/com.termux/files/usr/bin/zsh", PATH: "" },
      run: mockRun,
    });
    assert.deepEqual(calls.pop(), {
      command: "am",
      args: [
        "startservice",
        "--user",
        "0",
        "-n",
        "com.termux/com.termux.app.RunCommandService",
        "-a",
        "com.termux.RUN_COMMAND",
        "--es",
        "com.termux.RUN_COMMAND_PATH",
        "/data/data/com.termux/files/usr/bin/zsh",
        "--es",
        "com.termux.RUN_COMMAND_WORKDIR",
        realDirResolved,
        "--es",
        "com.termux.RUN_COMMAND_LABEL",
        "termux-dir-probe",
        "--ez",
        "com.termux.RUN_COMMAND_BACKGROUND",
        "false",
        "--es",
        "com.termux.RUN_COMMAND_SESSION_ACTION",
        "0",
      ],
    });

    // TUI file manager discovery, return-to-browser wrapper, file-selection args, comma escaping, and overrides
    const mockBinDir = path.join(tmpDir, "mock-tui-bin");
    fs.mkdirSync(mockBinDir, { recursive: true });
    const mockYazi = path.join(mockBinDir, "yazi");
    const mockRanger = path.join(mockBinDir, "ranger");
    const mockXplr = path.join(mockBinDir, "xplr");
    const mockJoshuto = path.join(mockBinDir, "joshuto");
    for (const bin of [mockYazi, mockRanger, mockXplr, mockJoshuto]) {
      fs.writeFileSync(bin, "#!/bin/sh\n", { mode: 0o755 });
    }

    const tuiInternals = {
      platform: "linux",
      osRelease: "6.1.0-android",
      env: { TERMUX_VERSION: "0.119.0", HOME: termuxHome, PATH: mockBinDir },
      run: mockRun,
    };
    const esaArgOf = (call) => {
      const idx = call.args.indexOf("com.termux.RUN_COMMAND_ARGUMENTS");
      assert.ok(idx > 0, `missing RUN_COMMAND_ARGUMENTS in ${JSON.stringify(call)}`);
      return call.args[idx + 1];
    };
    const pathArgOf = (call) => {
      const idx = call.args.indexOf("com.termux.RUN_COMMAND_PATH");
      assert.ok(idx > 0, `missing RUN_COMMAND_PATH in ${JSON.stringify(call)}`);
      return call.args[idx + 1];
    };
    const workdirArgOf = (call) => {
      const idx = call.args.indexOf("com.termux.RUN_COMMAND_WORKDIR");
      assert.ok(idx > 0, `missing RUN_COMMAND_WORKDIR in ${JSON.stringify(call)}`);
      return call.args[idx + 1];
    };
    const labelArgOf = (call) => {
      const idx = call.args.indexOf("com.termux.RUN_COMMAND_LABEL");
      assert.ok(idx > 0, `missing RUN_COMMAND_LABEL in ${JSON.stringify(call)}`);
      return call.args[idx + 1];
    };

    // 1. Default yazi reveal wraps in sh -c return-to-browser script and preserves backslash while escaping comma for termux-am
    await nc.revealNativePath(`${termuxHome}/proj/a\\,b.md`, signal, tuiInternals);
    {
      const call = calls.pop();
      assert.equal(call.command, "am");
      assert.equal(pathArgOf(call), "/data/data/com.termux/files/usr/bin/sh");
      assert.equal(workdirArgOf(call), `${termuxHome}/proj`);
      assert.equal(labelArgOf(call), "yazi: proj");
      const parts = esaArgOf(call).split(/(?<!\\),/);
      assert.equal(parts[0], "-c");
      assert.match(parts[1], /android\.intent\.category\.APP_BROWSER/);
      assert.match(parts[1], /--activity-reorder-to-front --activity-single-top/);
      assert.ok(!parts[1].includes(","), "return wrapper script must not contain commas");
      execFileSync("sh", ["-n", "-c", parts[1]], { stdio: "pipe" });
      assert.deepEqual(parts.slice(2), ["_", "0", "-", mockYazi, `${termuxHome}/proj/a\\\\,b.md`]);
      assert.equal(parts.at(-1).replaceAll("\\,", ","), `${termuxHome}/proj/a\\,b.md`);
    }

    // 2. xplr + explicit DSH_TERMUX_RETURN_BROWSER package
    await nc.revealNativePath(`${termuxHome}/proj/a,b.md`, signal, {
      ...tuiInternals,
      env: { ...tuiInternals.env, DSH_TERMUX_FILEMANAGER: "xplr", DSH_TERMUX_RETURN_BROWSER: "com.microsoft.emmx" },
    });
    {
      const call = calls.pop();
      assert.equal(pathArgOf(call), "/data/data/com.termux/files/usr/bin/sh");
      assert.equal(labelArgOf(call), "xplr: proj");
      const parts = esaArgOf(call).split(/(?<!\\),/);
      assert.deepEqual(parts.slice(2), ["_", "0", "com.microsoft.emmx", mockXplr, "--force-focus", `${termuxHome}/proj/a\\,b.md`]);
    }

    // 3. joshuto + DSH_TERMUX_RETURN_BROWSER=none launches directly
    await nc.revealNativePath(`${termuxHome}/proj/a,b.md`, signal, {
      ...tuiInternals,
      env: { ...tuiInternals.env, DSH_TERMUX_FILEMANAGER: "joshuto", DSH_TERMUX_RETURN_BROWSER: "none" },
    });
    {
      const call = calls.pop();
      assert.equal(pathArgOf(call), mockJoshuto);
      assert.equal(labelArgOf(call), "joshuto: proj");
      assert.equal(esaArgOf(call), `${termuxHome}/proj/a\\,b.md`);
    }

    // 4. ranger + DSH_TERMUX_RETURN_BROWSER=none launches directly with --selectfile=
    await nc.revealNativePath(`${termuxHome}/proj/a,b.md`, signal, {
      ...tuiInternals,
      env: { ...tuiInternals.env, DSH_TERMUX_FILEMANAGER: "ranger", DSH_TERMUX_RETURN_BROWSER: "none" },
    });
    {
      const call = calls.pop();
      assert.equal(pathArgOf(call), mockRanger);
      assert.equal(labelArgOf(call), "ranger: proj");
      assert.equal(esaArgOf(call), `--selectfile=${termuxHome}/proj/a\\,b.md`);
    }

    // 5. DSH_TERMUX_FILEMANAGER=none falls back to bash directly (no return-to-browser wrapper)
    await nc.revealNativePath(`${termuxHome}/proj/a,b.md`, signal, {
      ...tuiInternals,
      env: { ...tuiInternals.env, DSH_TERMUX_FILEMANAGER: "none" },
    });
    assert.deepEqual(calls.pop(), {
      command: "am",
      args: [
        "startservice",
        "--user",
        "0",
        "-n",
        "com.termux/com.termux.app.RunCommandService",
        "-a",
        "com.termux.RUN_COMMAND",
        "--es",
        "com.termux.RUN_COMMAND_PATH",
        "/data/data/com.termux/files/usr/bin/bash",
        "--es",
        "com.termux.RUN_COMMAND_WORKDIR",
        `${termuxHome}/proj`,
        "--es",
        "com.termux.RUN_COMMAND_LABEL",
        "proj",
        "--ez",
        "com.termux.RUN_COMMAND_BACKGROUND",
        "false",
        "--es",
        "com.termux.RUN_COMMAND_SESSION_ACTION",
        "0",
      ],
    });

    // 6. openNativePath(realDir) wraps yazi in return-to-browser script with no extra file arg
    await nc.openNativePath(realDir, signal, {
      platform: "linux",
      osRelease: "6.1.0-android",
      env: { TERMUX_VERSION: "0.119.0", HOME: tmpReal, PATH: mockBinDir },
      run: mockRun,
    });
    {
      const call = calls.pop();
      assert.equal(pathArgOf(call), "/data/data/com.termux/files/usr/bin/sh");
      assert.equal(workdirArgOf(call), realDirResolved);
      assert.equal(labelArgOf(call), "yazi: termux-dir-probe");
      const parts = esaArgOf(call).split(/(?<!\\),/);
      assert.deepEqual(parts.slice(2), ["_", "0", "-", mockYazi]);
    }

    const oiaFile = path.join(workDir, "node_modules/@deepseek-ai/dsh-host-open-in-app/lib/index.js");
    if (fs.existsSync(oiaFile)) {
      const oiaSrc = fs.readFileSync(oiaFile, "utf8");
      assert.match(oiaSrc, /dsh-termux-open-in-app-filemanager/, "missing host-open-in-app filemanager marker");
      assert.match(oiaSrc, /--dsh-termux-filemanager/, "missing host-open-in-app filemanager gating marker");
      assert.match(oiaSrc, /--dsh-termux-terminal/, "missing host-open-in-app terminal marker");
      assert.match(oiaSrc, /__dshTermuxDesktop/, "missing host-open-in-app shared helper import");
      execFileSync(process.execPath, ["--check", oiaFile], { stdio: "pipe" });

      // Runtime probe for dsh-host-open-in-app routes using mock ctx + mock `am` binary on PATH.
      const { apply: applyOpenInApp } = await import(pkgUrl("@deepseek-ai/dsh-host-open-in-app/lib/index.js"));
      const { Readable } = await import("node:stream");
      const amBinDir = path.join(tmpDir, "mock-oia-am");
      const amTuiBinDir = path.join(tmpDir, "mock-oia-tui");
      const amLog = path.join(tmpDir, "mock-oia-am.jsonl");
      fs.mkdirSync(amBinDir, { recursive: true });
      fs.mkdirSync(amTuiBinDir, { recursive: true });
      const mockAmPath = path.join(amBinDir, "am");
      const mockOiaYazi = path.join(amTuiBinDir, "yazi");
      fs.writeFileSync(
        mockAmPath,
        `#!${process.execPath}\nconst fs = require("node:fs");\nfs.appendFileSync(${JSON.stringify(amLog)}, JSON.stringify(process.argv.slice(2)) + "\\n");\n`,
        { mode: 0o755 },
      );
      fs.writeFileSync(mockOiaYazi, "#!/bin/sh\n", { mode: 0o755 });

      const createOiaHarness = (searchDirs) => {
        const routes = new Map();
        const ctx = {
          effect: (fn) => fn(),
          get: () => undefined,
          launchEnvironment: undefined,
          subprocess: {
            resolveExecutable: async (name) => {
              for (const dir of searchDirs) {
                const cand = path.join(dir, name);
                try {
                  const st = fs.statSync(cand);
                  if (st.isFile() && (st.mode & 0o111) !== 0) return cand;
                } catch {}
              }
              return null;
            },
          },
          webServer: {
            register: (spec) => {
              routes.set(spec.path, spec.handler);
              return () => routes.delete(spec.path);
            },
          },
        };
        applyOpenInApp(ctx, { probeTimeoutMs: 1000, iconTimeoutMs: 1000, launchWatchMs: 500 });
        const callRoute = async (routePath, method, body) => {
          const handler = routes.get(routePath);
          assert.ok(handler, `missing route handler for ${routePath}`);
          const payload = body === undefined ? "" : JSON.stringify(body);
          const req = Readable.from(payload ? [Buffer.from(payload)] : []);
          req.method = method;
          req.url = routePath;
          req.headers = body === undefined ? {} : { "content-type": "application/json" };
          let status = 200;
          let chunks = "";
          const res = {
            set statusCode(code) { status = code; },
            get statusCode() { return status; },
            setHeader() {},
            end(data = "") { chunks += String(data); },
          };
          await handler(req, res, { principal: { kind: "owner" } });
          return { status, body: chunks ? JSON.parse(chunks) : null };
        };
        const appsPath = [...routes.keys()].find((p) => p.endsWith("/apps"));
        const openPath = [...routes.keys()].find((p) => p.endsWith("/open"));
        assert.ok(appsPath && openPath, `expected /apps and /open routes, got ${[...routes.keys()].join(", ")}`);
        return {
          getApps: () => callRoute(appsPath, "GET"),
          postOpen: (body) => callRoute(openPath, "POST", body),
        };
      };

      const savedPath = process.env.PATH;
      const savedTermuxVer = process.env.TERMUX_VERSION;
      const savedFmOverride = process.env.DSH_TERMUX_FILEMANAGER;
      const savedReturnBrowser = process.env.DSH_TERMUX_RETURN_BROWSER;
      try {
        process.env.TERMUX_VERSION = "0.119.0";
        delete process.env.DSH_TERMUX_FILEMANAGER;
        delete process.env.DSH_TERMUX_RETURN_BROWSER;

        // (a) Only `am` on PATH -> only terminal offered; POST open launches shell directly
        process.env.PATH = amBinDir;
        const hTermOnly = createOiaHarness([amBinDir]);
        const appsTerm = await hTermOnly.getApps();
        assert.equal(appsTerm.status, 200);
        assert.deepEqual(appsTerm.body.apps, ["terminal"]);
        fs.rmSync(amLog, { force: true });
        const openTerm = await hTermOnly.postOpen({ app: "terminal", path: realDir });
        assert.equal(openTerm.status, 200);
        const termCalls = fs.readFileSync(amLog, "utf8").trim().split("\n").map((l) => JSON.parse(l));
        assert.equal(termCalls.length, 1);
        assert.equal(termCalls[0][0], "startservice");
        assert.ok(termCalls[0].includes("com.termux/com.termux.app.RunCommandService"));
        assert.ok(!termCalls[0].includes("com.termux.RUN_COMMAND_ARGUMENTS"), "terminal open must not wrap in return-to-browser script");
        assert.ok(termCalls[0].includes(realDir));

        // (b) `am` + `yazi` on PATH -> both filemanager and terminal offered; POST open filemanager wraps in APP_BROWSER script
        process.env.PATH = `${amTuiBinDir}:${amBinDir}`;
        const hBoth = createOiaHarness([amTuiBinDir, amBinDir]);
        const appsBoth = await hBoth.getApps();
        assert.equal(appsBoth.status, 200);
        assert.ok(appsBoth.body.apps.includes("filemanager"), `expected filemanager in ${JSON.stringify(appsBoth.body.apps)}`);
        assert.ok(appsBoth.body.apps.includes("terminal"), `expected terminal in ${JSON.stringify(appsBoth.body.apps)}`);
        fs.rmSync(amLog, { force: true });
        const openFm = await hBoth.postOpen({ app: "filemanager", path: realDir });
        assert.equal(openFm.status, 200);
        const fmCalls = fs.readFileSync(amLog, "utf8").trim().split("\n").map((l) => JSON.parse(l));
        assert.equal(fmCalls.length, 1);
        assert.equal(fmCalls[0][0], "startservice");
        const esaIdx = fmCalls[0].indexOf("com.termux.RUN_COMMAND_ARGUMENTS");
        assert.ok(esaIdx > 0, "filemanager open missing RUN_COMMAND_ARGUMENTS");
        assert.match(fmCalls[0][esaIdx + 1], /android\.intent\.category\.APP_BROWSER/);
        assert.ok(fmCalls[0][esaIdx + 1].includes(mockOiaYazi));

        // (c) DSH_TERMUX_FILEMANAGER=none -> hides filemanager while keeping terminal
        process.env.DSH_TERMUX_FILEMANAGER = "none";
        const hDisabled = createOiaHarness([amTuiBinDir, amBinDir]);
        const appsDisabled = await hDisabled.getApps();
        assert.equal(appsDisabled.status, 200);
        assert.deepEqual(appsDisabled.body.apps, ["terminal"]);
      } finally {
        if (savedPath === undefined) delete process.env.PATH; else process.env.PATH = savedPath;
        if (savedTermuxVer === undefined) delete process.env.TERMUX_VERSION; else process.env.TERMUX_VERSION = savedTermuxVer;
        if (savedFmOverride === undefined) delete process.env.DSH_TERMUX_FILEMANAGER; else process.env.DSH_TERMUX_FILEMANAGER = savedFmOverride;
        if (savedReturnBrowser === undefined) delete process.env.DSH_TERMUX_RETURN_BROWSER; else process.env.DSH_TERMUX_RETURN_BROWSER = savedReturnBrowser;
      }
      console.log("OK [probe]: dsh-host-open-in-app Termux runtime probe (terminal-only, yazi+APP_BROWSER, override=none)");
    }
    console.log("OK [probe]: dsh-native-command Termux desktop integration (canOpen, apps, termux-open, TUI file managers + browser return, DocumentsUI/RunCommandService)");
  }
}
MJS

# --- 2. dsh web boot smoke + SameSite=Lax cookie assertion ------------------
FAKE_HOME="$TMP/fake-home"
mkdir -p "$FAKE_HOME"
DSH_BIN="$WORK_REAL/node_modules/@deepseek-ai/dsh/lib/bin.js"

VER="$(HOME="$FAKE_HOME" DSH_HOME="$FAKE_HOME/.dsh" run_glibc_node "$NODE_BIN" --expose-internals "$DSH_BIN" --version | tr -d '\r')"
echo "OK [probe]: dsh --version -> $VER"

HOME="$FAKE_HOME" DSH_HOME="$FAKE_HOME/.dsh" \
  run_glibc_node "$NODE_BIN" --expose-internals "$DSH_BIN" web --port 0 --no-open \
  </dev/null >"$FAKE_HOME/web.log" 2>&1 &
PID=$!

URL=""
for _ in $(seq 1 45); do
  if ! kill -0 "$PID" 2>/dev/null; then break; fi
  log="$(cat "$FAKE_HOME/web.log" 2>/dev/null || true)"
  if [[ "$log" =~ (http://127\.0\.0\.1:[0-9]+[^[:space:]]*) ]]; then
    URL="${BASH_REMATCH[1]}"
    break
  fi
  sleep 1
done

cleanup_web() {
  kill "$PID" 2>/dev/null || true
  wait "$PID" 2>/dev/null || true
}

if [ -z "$URL" ]; then
  cleanup_web
  echo "FAIL [probe]: dsh web never reported a listen URL" >&2
  cat "$FAKE_HOME/web.log" >&2
  exit 1
fi

# Simulate Android VIEW intent navigation headers (Chromium marks intent opens
# and reloads as Sec-Fetch-Site: cross-site, Sec-Fetch-Mode: navigate,
# Sec-Fetch-Dest: document). This catches both SameSite=Strict (401) and the
# 0.2.3+ Fetch-Metadata fence blocking top-level GET / (403 forbidden).
CODE="$(curl -sS -L -c "$FAKE_HOME/cookies.txt" -D "$FAKE_HOME/headers.txt" \
  -H 'Sec-Fetch-Site: cross-site' \
  -H 'Sec-Fetch-Mode: navigate' \
  -H 'Sec-Fetch-Dest: document' \
  -o /dev/null -w '%{http_code}' --max-time 20 "$URL" || true)"

# Cross-site non-navigation fetch (cors / empty) MUST still be blocked with 403.
BASE_URL="${URL%%\?*}"
CORS_CODE="$(curl -sS -b "$FAKE_HOME/cookies.txt" \
  -H 'Sec-Fetch-Site: cross-site' \
  -H 'Sec-Fetch-Mode: cors' \
  -H 'Sec-Fetch-Dest: empty' \
  -o /dev/null -w '%{http_code}' --max-time 10 "$BASE_URL" || true)"
cleanup_web

if [ "$CODE" != "200" ]; then
  echo "FAIL [probe]: Android-intent GET $URL (Sec-Fetch-Site: cross-site navigate) returned $CODE, expected 200" >&2
  cat "$FAKE_HOME/web.log" >&2
  exit 1
fi
if ! grep -qi 'set-cookie:.*SameSite=Lax' "$FAKE_HOME/headers.txt"; then
  echo "FAIL [probe]: expected Set-Cookie with SameSite=Lax, got:" >&2
  grep -i 'set-cookie:' "$FAKE_HOME/headers.txt" >&2 || true
  exit 1
fi
if [ "$CORS_CODE" != "403" ] && [ "$CORS_CODE" != "401" ]; then
  echo "FAIL [probe]: cross-site cors fetch should be denied (403/401), got $CORS_CODE" >&2
  exit 1
fi
echo "OK [probe]: dsh web booted ($VER), Android-intent cross-site navigate served 200 (SameSite=Lax), cross-site cors denied ($CORS_CODE)"
