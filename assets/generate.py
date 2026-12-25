#!/usr/bin/env python3
"""Generate dsh-termux README vector logos and real-PTY terminal demo SVGs.

Zero external dependencies (Python 3 stdlib only). Runs the real
`packaging/install.sh` and `scripts/update.sh` inside isolated offline
TrueColor PTYs (in $TMPDIR) and renders their genuine ANSI output into
crisp, compact, CSS-animated SVGs under `assets/`.

Usage:
    python3 assets/generate.py
"""

from __future__ import annotations

import fcntl
import hashlib
import html
import os
import pty
import re
import select
import shutil
import stat
import struct
import subprocess
import sys
import tarfile
import tempfile
import termios
from dataclasses import dataclass
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
ASSETS = REPO / "assets"

# DeepSeek Harness official palette (matches the shared UI block in lib/common.sh)
DS_BLUE_500 = "#3964fe"
DS_BLUE_450 = "#5686fe"
DS_BLUE_300 = "#7aaaff"
DS_ICE = "#b7c8fe"
DS_TEXT = "#f9fafb"
DS_SUB = "#cfd3d6"
DS_MUTED = "#81858c"
DS_DIM = "#61666b"
DS_GREEN = "#41c977"

FONT_STACK = (
    "'JetBrains Mono', 'SFMono-Regular', ui-monospace, Menlo, Consolas, "
    "'Liberation Mono', monospace"
)
UI_FONT_STACK = (
    "-apple-system, BlinkMacSystemFont, 'Segoe UI', Inter, Roboto, "
    "Helvetica, Arial, sans-serif"
)

# Exact 4-row `dsh` pixel-block art from ui_brand_banner in lib/common.sh.
# Each character cell maps to 2 vertical half-blocks (top, bottom):
#   '█' = (solid, solid), '▀' = (solid, empty), '▄' = (empty, solid),
#   '░' = (shade, shade), ' ' = (empty, empty).
DSH_ART_ROWS = [
    "   ▄      ▄   ",
    "█▀▀█ █▀▀▀ █▀▀▄",
    "█░░█ ▀▀▀█ █░░█",
    "▀▀▀▀ ▀▀▀▀ ▀  ▀",
]
DSH_ROW_COLORS = [DS_BLUE_500, DS_BLUE_450, DS_BLUE_300, DS_ICE]

ANSI_CSI_RE = re.compile(r"\x1b\[([0-9;?]*)([A-Za-z])")
OSC8_RE = re.compile(r"\x1b\]8;;[^\x1b\x07]*(?:\x1b\\|\x07)")


@dataclass
class Run:
    col: int
    text: str
    color: str
    bold: bool
    underline: bool = False


def read_repo_versions() -> tuple[str, str, str]:
    proj_ver = (REPO / "VERSION").read_text(encoding="utf-8").strip()
    node_ver = (REPO / "NODE_VERSION").read_text(encoding="utf-8").strip()
    dsh_spec = (REPO / "DSH_VERSION").read_text(encoding="utf-8").strip()
    dsh_ver = dsh_spec.rsplit("@", 1)[-1] if "@" in dsh_spec else dsh_spec
    return proj_ver, node_ver, dsh_ver


def previous_rc(ver: str) -> str:
    m = re.match(r"^(.*-rc\.)(\d+)$", ver)
    if m and int(m.group(2)) > 1:
        return f"{m.group(1)}{int(m.group(2)) - 1}"
    return "0.2.2-rc.5"


def render_dsh_pixel_mark(
    ox: float,
    oy: float,
    cell_w: float,
    half_h: float,
    rx: float = 1.2,
    use_gradient_id: str | None = None,
) -> list[str]:
    """Render the exact `dsh` block mark as crisp vector <rect> primitives."""
    out: list[str] = []
    for r, row in enumerate(DSH_ART_ROWS):
        row_color = f"url(#{use_gradient_id})" if use_gradient_id else DSH_ROW_COLORS[r]
        for c, ch in enumerate(row):
            if ch == " ":
                continue
            x = ox + c * cell_w
            y_top = oy + (r * 2) * half_h
            y_bot = oy + (r * 2 + 1) * half_h
            if ch == "█":
                out.append(
                    f'<rect x="{x:.1f}" y="{y_top:.1f}" width="{cell_w + 0.3:.1f}" '
                    f'height="{half_h * 2 + 0.3:.1f}" rx="{rx:.1f}" fill="{row_color}"/>'
                )
            elif ch == "▀":
                out.append(
                    f'<rect x="{x:.1f}" y="{y_top:.1f}" width="{cell_w + 0.3:.1f}" '
                    f'height="{half_h + 0.3:.1f}" rx="{rx:.1f}" fill="{row_color}"/>'
                )
            elif ch == "▄":
                out.append(
                    f'<rect x="{x:.1f}" y="{y_bot:.1f}" width="{cell_w + 0.3:.1f}" '
                    f'height="{half_h + 0.3:.1f}" rx="{rx:.1f}" fill="{row_color}"/>'
                )
            elif ch == "░":
                out.append(
                    f'<rect x="{x:.1f}" y="{y_top:.1f}" width="{cell_w + 0.2:.1f}" '
                    f'height="{half_h * 2 + 0.2:.1f}" rx="{rx:.1f}" '
                    f'fill="{DS_BLUE_300}" fill-opacity="0.20"/>'
                )
    return out


def generate_logo(theme: str) -> str:
    dark = theme == "dark"
    title_fill = DS_TEXT if dark else "#0f172a"
    sub_fill = "#8b949e" if dark else "#57606a"
    div_stroke = "#30363d" if dark else "#d0d7de"
    badge_bg = "#0d1117"
    badge_border = "#283552" if dark else "#1f2937"
    diamond_fill = DS_BLUE_450 if dark else DS_BLUE_500

    mark_rects = "\n    ".join(
        render_dsh_pixel_mark(ox=26.0, oy=26.0, cell_w=7.6, half_h=7.2, rx=1.4, use_gradient_id="dshBlue")
    )

    return f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 540 104" width="540" height="104" role="img" aria-label="dsh-termux — DeepSeek Harness on Android Termux">
  <defs>
    <linearGradient id="dshBlue" x1="0%" y1="0%" x2="0%" y2="100%">
      <stop offset="0%" stop-color="{DS_BLUE_500}"/>
      <stop offset="38%" stop-color="{DS_BLUE_450}"/>
      <stop offset="72%" stop-color="{DS_BLUE_300}"/>
      <stop offset="100%" stop-color="{DS_ICE}"/>
    </linearGradient>
    <linearGradient id="dshBar" x1="0%" y1="0%" x2="100%" y2="0%">
      <stop offset="0%" stop-color="{DS_BLUE_500}"/>
      <stop offset="45%" stop-color="{DS_BLUE_450}"/>
      <stop offset="80%" stop-color="{DS_BLUE_300}"/>
      <stop offset="100%" stop-color="{DS_ICE}"/>
    </linearGradient>
  </defs>

  <!-- Terminal emblem housing the exact install.sh pixel dsh mark -->
  <rect x="10" y="12" width="138" height="80" rx="14" fill="{badge_bg}" stroke="{badge_border}" stroke-width="1.2"/>
  <g>
    {mark_rects}
  </g>

  <!-- Divider -->
  <line x1="168" y1="22" x2="168" y2="82" stroke="{div_stroke}" stroke-width="1.2"/>

  <!-- Wordmark & subtitle -->
  <g font-family="{UI_FONT_STACK}">
    <text x="188" y="49" font-size="25" font-weight="700" letter-spacing="-0.4" fill="{title_fill}"><tspan fill="{diamond_fill}" font-size="20">◆</tspan><tspan dx="8">dsh-termux</tspan></text>
    <text x="188" y="71" font-size="12" font-weight="500" fill="{sub_fill}" font-family="{FONT_STACK}">Android arm64 · glibc runtime · zero root</text>
  </g>

  <!-- Subtle 4-tone DeepSeek progress accent -->
  <rect x="188" y="81" width="320" height="3" rx="1.5" fill="url(#dshBar)" opacity="0.88"/>
</svg>
"""


def parse_ansi_line(raw_line: str) -> list[Run]:
    """Parse a single ANSI-colored line into column-positioned Runs."""
    raw_line = OSC8_RE.sub("", raw_line)
    runs: list[Run] = []
    color = DS_TEXT
    bold = False
    underline = False
    col = 0
    pos = 0

    for m in ANSI_CSI_RE.finditer(raw_line):
        chunk = raw_line[pos : m.start()]
        if chunk:
            runs.append(Run(col=col, text=chunk, color=color, bold=bold, underline=underline))
            col += len(chunk)
        params, cmd = m.group(1), m.group(2)
        if cmd == "m":
            parts = [p for p in params.split(";") if p != ""] if params else ["0"]
            i = 0
            while i < len(parts):
                p = parts[i]
                if p == "0":
                    color = DS_TEXT
                    bold = False
                    underline = False
                elif p == "1":
                    bold = True
                elif p == "4":
                    underline = True
                elif p == "24":
                    underline = False
                elif p == "38" and i + 4 < len(parts) and parts[i + 1] == "2":
                    r, g, b = int(parts[i + 2]), int(parts[i + 3]), int(parts[i + 4])
                    color = f"#{r:02x}{g:02x}{b:02x}"
                    i += 4
                i += 1
        pos = m.end()

    tail = raw_line[pos:]
    if tail:
        runs.append(Run(col=col, text=tail, color=color, bold=bold, underline=underline))
    return runs


def parse_pty_stream(raw: str) -> tuple[list[list[Run]], dict[int, list[list[Run]]]]:
    """Convert raw PTY output into final lines plus intermediate CR frames per line.

    Returns (final_lines, cr_frames_by_line_idx).
    """
    # Normalize CRLF -> LF first, then split on LF; lone \r inside a line represents
    # in-place progress/spinner overwrites.
    normalized = raw.replace("\r\n", "\n")
    raw_lines = normalized.split("\n")

    final_lines: list[list[Run]] = []
    cr_frames: dict[int, list[list[Run]]] = {}

    for raw_line in raw_lines:
        # Remove cursor visibility / clear-to-EOL sequences before splitting on \r
        cleaned = re.sub(r"\x1b\[\?25[lh]", "", raw_line)
        segments = cleaned.split("\r")
        non_empty_frames: list[list[Run]] = []
        for seg in segments:
            seg = seg.replace("\x1b[K", "")
            if not seg:
                continue
            parsed = parse_ansi_line(seg)
            if parsed:
                non_empty_frames.append(parsed)

        line_idx = len(final_lines)
        if not non_empty_frames:
            final_lines.append([])
        else:
            final_lines.append(non_empty_frames[-1])
            if len(non_empty_frames) > 1:
                # Deduplicate consecutive identical frames
                dedup: list[list[Run]] = []
                prev_txt = None
                for fr in non_empty_frames:
                    txt = "".join(r.text for r in fr)
                    if txt != prev_txt:
                        dedup.append(fr)
                        prev_txt = txt
                if len(dedup) > 1:
                    cr_frames[line_idx] = dedup

    # Trim trailing blank lines
    while final_lines and not final_lines[-1]:
        final_lines.pop()

    return final_lines, cr_frames


def run_pty(
    cmd: list[str],
    env: dict[str, str],
    stdin_devnull: bool = False,
    cols: int = 72,
    rows: int = 44,
) -> tuple[int, str]:
    """Run a command attached to a real TrueColor PTY and capture its full stream."""
    master_fd, slave_fd = pty.openpty()
    fcntl.ioctl(master_fd, termios.TIOCSWINSZ, struct.pack("HHHH", rows, cols, 0, 0))
    stdin_arg = subprocess.DEVNULL if stdin_devnull else slave_fd
    proc = subprocess.Popen(
        cmd,
        stdin=stdin_arg,
        stdout=slave_fd,
        stderr=slave_fd,
        env=env,
        close_fds=True,
    )
    os.close(slave_fd)
    chunks: list[bytes] = []
    try:
        while True:
            rlist, _, _ = select.select([master_fd], [], [], 0.2)
            if master_fd in rlist:
                try:
                    data = os.read(master_fd, 4096)
                    if not data:
                        break
                    chunks.append(data)
                except OSError:
                    break
            elif proc.poll() is not None:
                # Drain any remaining bytes
                while True:
                    try:
                        data = os.read(master_fd, 4096)
                        if not data:
                            break
                        chunks.append(data)
                    except OSError:
                        break
                break
    finally:
        os.close(master_fd)
    rc = proc.wait()
    return rc, b"".join(chunks).decode("utf-8", errors="replace")


def write_exec(path: Path, content: str) -> None:
    path.write_text(content, encoding="utf-8")
    path.chmod(path.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)


def capture_install_demo(
    proj_ver: str, node_ver: str, dsh_ver: str
) -> tuple[list[list[Run]], dict[int, list[list[Run]]]]:
    """Run real packaging/install.sh in an offline TrueColor PTY and capture output."""
    tmp_base = os.environ.get("TMPDIR") or None
    with tempfile.TemporaryDirectory(prefix="dsh-demo-install-", dir=tmp_base) as tmp:
        root = Path(tmp)
        home = root / "home"
        tools = root / "tools"
        glibc = root / "glibc"
        stage = root / "stage"
        (home / ".local" / "bin").mkdir(parents=True)
        tools.mkdir()
        (glibc / "lib").mkdir(parents=True)
        (stage / "lib").mkdir(parents=True)
        (stage / "node" / "bin").mkdir(parents=True)
        (stage / "scripts").mkdir(parents=True)
        (stage / "app" / "node_modules" / "@deepseek-ai" / "dsh" / "lib").mkdir(parents=True)

        shutil.copy(REPO / "lib" / "common.sh", stage / "lib" / "common.sh")
        (stage / "VERSION").write_text(f"{proj_ver}\n", encoding="utf-8")
        (stage / "NODE_VERSION").write_text(f"{node_ver}\n", encoding="utf-8")
        write_exec(stage / "scripts" / "update.sh", "#!/bin/sh\nexit 0\n")
        (stage / "app" / "node_modules" / "@deepseek-ai" / "dsh" / "package.json").write_text(
            f'{{"version":"{dsh_ver}"}}\n', encoding="utf-8"
        )
        (stage / "app" / "node_modules" / "@deepseek-ai" / "dsh" / "lib" / "bin.js").write_text(
            "// mock dsh\n", encoding="utf-8"
        )
        write_exec(
            stage / "node" / "bin" / "node",
            f'#!/bin/sh\nif [ "${{1:-}}" = "--version" ]; then echo "v{node_ver}"; else echo "{dsh_ver}"; fi\n',
        )

        tar_path = root / "dsh-termux-runtime.tar.gz"
        with tarfile.open(tar_path, "w:gz") as tf:
            for name in ("lib", "node", "app", "scripts", "VERSION", "NODE_VERSION"):
                tf.add(stage / name, arcname=name)

        loader = glibc / "lib" / "ld-linux-aarch64.so.1"
        loader.write_text("", encoding="utf-8")
        write_exec(tools / "grun", "#!/bin/sh\nexit 0\n")
        write_exec(
            tools / "patchelf",
            f'#!/bin/sh\nif [ "${{1:-}}" = "--print-interpreter" ]; then printf "%s\\n" "{loader}"; fi\nexit 0\n',
        )
        write_exec(
            tools / "uname",
            '#!/bin/sh\nif [ "${1:-}" = "-m" ]; then echo "aarch64"; else echo "Linux"; fi\n',
        )

        # Simulate realistic 46.2 MB download progression + valid SHA256SUMS
        total_bytes = 48444211  # 46.2 MB
        prog_state = root / "dl-progress.bytes"
        tar_sha = hashlib.sha256(tar_path.read_bytes()).hexdigest()
        sums_path = root / "SHA256SUMS"
        sums_path.write_text(f"{tar_sha}  dsh-termux-runtime.tar.gz\n", encoding="utf-8")
        write_exec(
            tools / "curl",
            f"""#!/bin/sh
headers=""
out=""
write_fmt=""
url=""
while [ $# -gt 0 ]; do
  case "$1" in
    -D) headers="$2"; shift ;;
    -o) out="$2"; shift ;;
    -w) write_fmt="$2"; shift ;;
    http://*|https://*) url="$1" ;;
  esac
  shift
done
case "$url" in
  *SHA256SUMS*)
    if [ -n "$out" ]; then
      cp "{sums_path}" "$out"
    else
      cat "{sums_path}"
    fi
    if [ "$write_fmt" = "%{{http_code}}" ]; then
      printf '200'
    fi
    exit 0
    ;;
esac
if [ -n "$headers" ]; then
  printf 'HTTP/1.1 200 OK\\r\\nContent-Length: {total_bytes}\\r\\n\\r\\n' > "$headers"
fi
for pct in 22 48 76 100; do
  echo $(( {total_bytes} * pct / 100 )) > "{prog_state}"
  sleep 0.16
done
if [ -n "$out" ]; then
  cp "{tar_path}" "$out"
else
  cat "{tar_path}"
fi
""",
        )
        real_stat = shutil.which("stat") or "/usr/bin/stat"
        write_exec(
            tools / "stat",
            f"""#!/bin/sh
case "$*" in
  *dsh-termux-runtime.tar.gz*)
    if [ -f "{prog_state}" ]; then
      cat "{prog_state}"
      exit 0
    fi
    ;;
esac
exec "{real_stat}" "$@"
""",
        )

        env = os.environ.copy()
        env.update(
            {
                "PATH": f"{tools}:{env.get('PATH', '')}",
                "HOME": str(home),
                "TMPDIR": str(root),
                "GLIBC_PREFIX": str(glibc),
                "DSH_SHELL": "/usr/bin/bash",
                "TERM": "xterm-256color",
                "COLORTERM": "truecolor",
                "COLUMNS": "68",
            }
        )
        env.pop("NO_COLOR", None)

        rc, raw = run_pty(
            ["bash", str(REPO / "packaging" / "install.sh")],
            env=env,
            stdin_devnull=True,
        )
        if rc != 0:
            raise RuntimeError(f"packaging/install.sh failed (rc={rc}):\n{raw}")
        return parse_pty_stream(raw)


def capture_update_demo(
    proj_ver: str, node_ver: str, dsh_ver: str, cols: int = 58
) -> tuple[list[list[Run]], dict[int, list[list[Run]]]]:
    """Run real scripts/update.sh -y in an offline narrow TrueColor PTY."""
    old_dsh = "0.3.0-rc.4" if dsh_ver.startswith("0.4.") else previous_rc(dsh_ver)
    host_node = shutil.which("node")
    if not host_node:
        raise RuntimeError("node not found in PATH for v3 patch engine demo")
    tmp_base = os.environ.get("TMPDIR") or None
    with tempfile.TemporaryDirectory(prefix="dsh-demo-update-", dir=tmp_base) as tmp:
        root = Path(tmp)
        home = root / "home"
        rt = home / ".local" / "opt" / "dsh-termux"
        bin_dir = home / ".local" / "bin"
        tools = root / "tools"
        glibc = root / "glibc"
        for d in (
            rt / "lib",
            rt / "scripts",
            rt / "patches",
            rt / "node" / "bin",
            rt / "node" / "lib" / "node_modules" / "npm" / "bin",
            rt / "app" / "node_modules" / "@deepseek-ai" / "dsh" / "lib",
            rt / "app" / "node_modules" / "@deepseek-ai" / "dsh-mock" / "lib",
            bin_dir,
            tools,
            glibc / "lib",
        ):
            d.mkdir(parents=True, exist_ok=True)

        shutil.copy(REPO / "lib" / "common.sh", rt / "lib" / "common.sh")
        shutil.copy(REPO / "lib" / "patches.sh", rt / "lib" / "patches.sh")
        shutil.copy(REPO / "lib" / "changelog.mjs", rt / "lib" / "changelog.mjs")
        shutil.copy(REPO / "scripts" / "update.sh", rt / "scripts" / "update.sh")
        shutil.copy(REPO / "patches" / "apply.mjs", rt / "patches" / "apply.mjs")
        shutil.copy(REPO / "patches" / "compat-v2.patch", rt / "patches" / "compat-v2.patch")
        (rt / "VERSION").write_text(f"{proj_ver}\n", encoding="utf-8")
        (rt / "NODE_VERSION").write_text(f"{node_ver}\n", encoding="utf-8")
        (rt / "UPSTREAM_CHANGELOG.en.md").write_text(
            f"## v{dsh_ver} (2026-12-23)\n\n"
            "### New Features\n\n"
            "- Add per-task auxiliary model configuration.\n"
            "- Support multiple local directories per workspace.\n\n"
            "### Upgrade Notes\n\n"
            "- Back up workspace.json before upgrading from 0.3.x.\n\n"
            "## v0.3.0-rc.5 (2026-12-23)\n\n"
            "### Improvements\n\n"
            "- Allow omitting description in shell tool calls.\n"
            "- Improve background task status display on timeout.\n",
            encoding="utf-8",
        )
        (rt / "app" / "node_modules" / "@deepseek-ai" / "dsh" / "lib" / "bin.js").write_text(
            "// mock dsh\n", encoding="utf-8"
        )
        (rt / "node" / "lib" / "node_modules" / "npm" / "bin" / "npm-cli.js").write_text(
            "", encoding="utf-8"
        )
        mock_target = rt / "app" / "node_modules" / "@deepseek-ai" / "dsh-mock" / "lib" / "index.js"
        mock_target.write_text("const x = 1;\n", encoding="utf-8")
        (rt / "patches" / "rules.mjs").write_text(
            'export const PATCH_RULES = [\n'
            '  {\n'
            '    id: "mock-termux-fix",\n'
            '    required: true,\n'
            '    targets: [{ rel: "dsh-mock/lib/index.js", marker: "dsh-mock-marker" }],\n'
            '    apply(src) { return src.replace("const x = 1;", "const x = 1; // dsh-mock-marker"); },\n'
            '  },\n'
            '];\n'
            'export const GLOBAL_INVARIANTS = [];\n',
            encoding="utf-8",
        )

        ver_state = root / "dsh-ver.txt"
        ver_state.write_text(old_dsh, encoding="utf-8")
        write_exec(
            rt / "node" / "bin" / "node",
            f"""#!/bin/sh
if [ "${{1:-}}" = "--version" ]; then
  echo "v{node_ver}"
elif [ "${{1:-}}" = "--expose-internals" ]; then
  cat "{ver_state}"
elif [ "${{1:-}}" = "-e" ]; then
  if [ "$#" -ge 4 ]; then
    python3 -c 'import json,sys; d=json.loads(sys.argv[1]); v=d.get(sys.argv[2]); print(v) if isinstance(v,str) else None' "$3" "$4"
  else
    python3 -c 'import json,sys; d=json.loads(sys.argv[1]); [print(f"{{k}}\\t{{v}}") for k,v in d.items()]' "$3"
  fi
elif [ "${{2:-}}" = "view" ]; then
  sleep 0.22
  printf '{{"latest":"{dsh_ver}","next":"{dsh_ver}"}}\\n'
elif [ "${{2:-}}" = "install" ]; then
  sleep 0.32
  printf '%s' "{dsh_ver}" > "{ver_state}"
  printf 'const x = 1;\\n' > "{mock_target}"
fi
""",
        )

        loader = glibc / "lib" / "ld-linux-aarch64.so.1"
        loader.write_text("", encoding="utf-8")
        write_exec(
            tools / "patchelf",
            f'#!/bin/sh\nif [ "${{1:-}}" = "--print-interpreter" ]; then printf "%s\\n" "{loader}"; fi\nexit 0\n',
        )
        write_exec(
            tools / "uname",
            '#!/bin/sh\nif [ "${1:-}" = "-m" ]; then echo "aarch64"; else echo "Linux"; fi\n',
        )
        write_exec(
            tools / "curl",
            f"#!/bin/sh\nprintf 'https://github.com/ErEbusE/dsh-termux/releases/tag/v{proj_ver}'\n",
        )

        env = os.environ.copy()
        env.update(
            {
                "PATH": f"{tools}:{env.get('PATH', '')}",
                "HOME": str(home),
                "TMPDIR": str(root),
                "GLIBC_PREFIX": str(glibc),
                "DSH_RUNTIME_DIR": str(rt),
                "DSH_BIN_DIR": str(bin_dir),
                "DSH_CMD_NAME": "dsh",
                "DSH_PATCH_NODE": host_node,
                "DSH_LANG": "en",
                "DSH_UPSTREAM_NOTES_OFFLINE": "1",
                "TERM": "xterm-256color",
                "COLORTERM": "truecolor",
                "COLUMNS": str(cols),
            }
        )
        env.pop("NO_COLOR", None)

        rc, raw = run_pty(
            ["bash", str(rt / "scripts" / "update.sh"), "-y"],
            env=env,
            stdin_devnull=True,
            cols=cols,
        )
        if rc != 0:
            raise RuntimeError(f"scripts/update.sh -y failed (rc={rc}):\n{raw}")
        return parse_pty_stream(raw)


def capture_help_demo(cols: int = 56) -> tuple[list[list[Run]], dict[int, list[list[Run]]]]:
    """Run real scripts/update.sh notes -h in a narrow TrueColor PTY."""
    env = os.environ.copy()
    env.update(
        {
            "DSH_CMD_NAME": "dsh",
            "TERM": "xterm-256color",
            "COLORTERM": "truecolor",
            "COLUMNS": str(cols),
        }
    )
    env.pop("NO_COLOR", None)
    rc, raw = run_pty(
        ["bash", str(REPO / "scripts" / "update.sh"), "notes", "-h"],
        env=env,
        stdin_devnull=True,
        cols=cols,
        rows=50,
    )
    if rc != 0:
        raise RuntimeError(f"scripts/update.sh notes -h failed (rc={rc}):\n{raw}")
    return parse_pty_stream(raw)


def plain_text(runs: list[Run]) -> str:
    return "".join(r.text for r in runs)


def wrap_runs_to_cols(lines: list[list[Run]], wrap_cols: int) -> list[list[Run]]:
    """Soft-wrap any parsed PTY line whose plain text exceeds wrap_cols (like Termux)."""
    out: list[list[Run]] = []
    for runs in lines:
        if not runs or len(plain_text(runs)) <= wrap_cols:
            out.append(runs)
            continue
        cur: list[Run] = []
        col = 0
        for r in runs:
            txt = r.text
            while txt:
                room = wrap_cols - col
                if room <= 0:
                    out.append(cur)
                    cur = []
                    col = 0
                    room = wrap_cols
                piece = txt[:room]
                cur.append(Run(col=col, text=piece, color=r.color, bold=r.bold, underline=r.underline))
                col += len(piece)
                txt = txt[room:]
        if cur:
            out.append(cur)
    return out


def render_terminal_svg(
    title: str,
    prompt_cmd: str,
    lines: list[list[Run]],
    cr_frames: dict[int, list[list[Run]]],
    anim_mode: str,
    min_cols: int = 68,
    min_width: int = 720,
    wrap_cols: int | None = None,
    min_lines: int = 0,
) -> str:
    """Render parsed PTY lines + progress/spinner frames into an animated SVG."""
    cw = 8.3
    rh = 19.5
    pad_x = 22.0
    titlebar_h = 36.0
    pad_top = 18.0
    pad_bot = 16.0

    # Prepend shell prompt line
    prompt_runs = [
        Run(col=0, text="$ ", color=DS_BLUE_450, bold=True),
        Run(col=2, text=prompt_cmd, color=DS_TEXT, bold=False),
    ]
    if wrap_cols is not None:
        lines = wrap_runs_to_cols(lines, wrap_cols)
        cr_frames = {}
    all_lines: list[list[Run]] = [prompt_runs] + lines
    shifted_cr: dict[int, list[list[Run]]] = {k + 1: v for k, v in cr_frames.items()}

    # Compute SVG width/height
    max_cols = max((len(plain_text(ln)) for ln in all_lines), default=min_cols)
    width = max(min_width, int(pad_x * 2 + max(max_cols, min_cols) * cw + 16))
    height = int(titlebar_h + pad_top + max(len(all_lines), min_lines) * rh + pad_bot)

    # Identify 4-row `dsh` completion banner start line (if present)
    banner_start: int | None = None
    for idx, ln in enumerate(all_lines):
        txt = plain_text(ln)
        if "▄" in txt and "│" in txt and "DeepSeek Harness" in txt:
            banner_start = idx
            break

    # Identify progress bar line (for install demo)
    progress_line_idx: int | None = None
    for idx, ln in enumerate(all_lines):
        txt = plain_text(ln)
        if "■" in txt and "%" in txt:
            progress_line_idx = idx
            break

    def render_runs_svg(row_idx: int, runs: list[Run]) -> str:
        y_top = titlebar_h + pad_top + row_idx * rh
        y_base = y_top + 14.0
        txt = plain_text(runs)
        stripped = txt.strip()

        # 1. Pure horizontal rule (`────...`) -> crisp <line>
        if stripped and set(stripped) == {"─"}:
            lead = len(txt) - len(txt.lstrip(" "))
            x1 = pad_x + lead * cw
            x2 = x1 + len(stripped) * cw
            return (
                f'<line x1="{x1:.1f}" y1="{y_top + 9.0:.1f}" x2="{x2:.1f}" '
                f'y2="{y_top + 9.0:.1f}" stroke="{DS_DIM}" stroke-width="1"/>'
            )

        # 2. Progress bar line (`■` / `･`) -> crisp vector <rect> cells + text
        if "■" in txt and "%" in txt:
            elems: list[str] = []
            for r in runs:
                if any(ch in ("■", "･") for ch in r.text):
                    for off, ch in enumerate(r.text):
                        cx = pad_x + (r.col + off) * cw
                        if ch == "■":
                            elems.append(
                                f'<rect x="{cx:.1f}" y="{y_top + 4.0:.1f}" width="{cw - 1.1:.1f}" '
                                f'height="10.5" rx="1.5" fill="{r.color}"/>'
                            )
                        elif ch == "･":
                            elems.append(
                                f'<rect x="{cx + 1.4:.1f}" y="{y_top + 7.5:.1f}" width="3.8" '
                                f'height="3.8" rx="1.2" fill="{DS_DIM}" fill-opacity="0.7"/>'
                            )
                elif r.text.strip():
                    x = pad_x + r.col * cw
                    weight = ' font-weight="700"' if r.bold else ""
                    elems.append(
                        f'<text x="{x:.1f}" y="{y_base:.1f}" fill="{r.color}"{weight} '
                        f'xml:space="preserve">{html.escape(r.text)}</text>'
                    )
            return "\n      ".join(elems)

        # 3. 4-row `dsh` completion banner -> vector pixel mark + crisp │ + right metadata
        if banner_start is not None and banner_start <= row_idx < banner_start + 4:
            elems = []
            if row_idx == banner_start:
                # Draw the entire 4-row pixel art once at banner_start + vertical rail
                elems.extend(
                    render_dsh_pixel_mark(
                        ox=pad_x + 2 * cw,
                        oy=y_top + 1.5,
                        cell_w=cw,
                        half_h=rh / 2.0,
                        rx=1.2,
                    )
                )
                rail_x = pad_x + 18.4 * cw
                elems.append(
                    f'<line x1="{rail_x:.1f}" y1="{y_top + 2.0:.1f}" '
                    f'x2="{rail_x:.1f}" y2="{y_top + rh * 4 - 3.0:.1f}" '
                    f'stroke="{DS_DIM}" stroke-width="1.2"/>'
                )
            # Render only the right-side runs after the `│` column
            pipe_col = txt.find("│")
            for r in runs:
                if r.col <= pipe_col:
                    continue
                if not r.text.strip():
                    continue
                x = pad_x + r.col * cw
                weight = ' font-weight="700"' if r.bold else ""
                elems.append(
                    f'<text x="{x:.1f}" y="{y_base:.1f}" fill="{r.color}"{weight} '
                    f'xml:space="preserve">{html.escape(r.text)}</text>'
                )
            return "\n      ".join(elems)

        # 4. Standard text line -> column-anchored <text> runs
        elems = []
        for r in runs:
            if not r.text or not r.text.strip():
                continue
            x = pad_x + r.col * cw
            weight = ' font-weight="700"' if r.bold else ""
            deco = ' text-decoration="underline"' if r.underline else ""
            elems.append(
                f'<text x="{x:.1f}" y="{y_base:.1f}" fill="{r.color}"{weight}{deco} '
                f'xml:space="preserve">{html.escape(r.text)}</text>'
            )
        return "\n      ".join(elems)

    if anim_mode == "static":
        css_lines = [f".term-text {{ font-family: {FONT_STACK}; font-size: 13px; }}"]
        static_elems = [render_runs_svg(idx, ln) for idx, ln in enumerate(all_lines) if ln]
        joined = "\n      ".join(e for e in static_elems if e)
        body_groups = [f'    <g class="s0">\n      {joined}\n    </g>']
        style_block = "\n    ".join(css_lines)
        groups_block = "\n".join(body_groups)
        return f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {width} {height}" width="{width}" height="{height}" role="img" aria-label="{html.escape(title)}">
  <style>
    {style_block}
  </style>

  <!-- Terminal window frame -->
  <rect x="0.5" y="0.5" width="{width - 1}" height="{height - 1}" rx="12" fill="#0d1117" stroke="#30363d" stroke-width="1"/>
  <path d="M 1 12.5 Q 1 1 12.5 1 L {width - 12.5} 1 Q {width - 1} 1 {width - 1} 12.5 L {width - 1} {titlebar_h} L 1 {titlebar_h} Z" fill="#161b22"/>
  <line x1="1" y1="{titlebar_h}" x2="{width - 1}" y2="{titlebar_h}" stroke="#30363d" stroke-width="1"/>

  <!-- Subtle window dots + title -->
  <circle cx="20" cy="18" r="5" fill="#ff5f56" opacity="0.85"/>
  <circle cx="38" cy="18" r="5" fill="#ffbd2e" opacity="0.85"/>
  <circle cx="56" cy="18" r="5" fill="#27c93f" opacity="0.85"/>
  <text x="{width / 2:.1f}" y="22" text-anchor="middle" fill="#8b949e" font-family="{FONT_STACK}" font-size="12">{html.escape(title)}</text>

  <!-- Real PTY TrueColor output -->
  <g class="term-text">
{groups_block}
  </g>
</svg>
"""

    # Assign logical reveal stages for calm, legible CSS animation
    # Stage 0: prompt + header
    # Stage 1: preflight / installed info
    # Stage 2: download / progress (animated frames!) or updater steps
    # Stage 3: extract / patches / runtime
    # Stage 4: completion banner + next steps (long steady hold)
    stage_of: list[int] = []
    for idx, ln in enumerate(all_lines):
        txt = plain_text(ln)
        if idx == 0 or idx <= 4:
            stage_of.append(0)
        elif banner_start is not None and idx >= banner_start - 2:
            stage_of.append(4)
        elif progress_line_idx is not None and idx == progress_line_idx:
            stage_of.append(2)
        elif progress_line_idx is not None and idx < progress_line_idx:
            stage_of.append(1)
        elif progress_line_idx is not None and idx > progress_line_idx:
            stage_of.append(3)
        else:
            # Update demo: split cleanly into 3 progressive reveals before banner
            if any(k in txt for k in ("Installed   dsh", "Patch set", "Registry")):
                stage_of.append(1)
            elif any(k in txt for k in ("Target", "Auto-yes", "Installed   @deepseek")):
                stage_of.append(2)
            else:
                stage_of.append(3)

    # Build CSS keyframes (10s cycle for install, 9s cycle for update; ~4.5s calm final hold)
    dur = "10s" if anim_mode == "install" else "9s"
    css_lines = [
        f".term-text {{ font-family: {FONT_STACK}; font-size: 13px; }}",
        f".s0 {{ opacity: 1; }}",
        f".s1 {{ animation: show1 {dur} infinite; }}",
        f".s2 {{ animation: show2 {dur} infinite; }}",
        f".s3 {{ animation: show3 {dur} infinite; }}",
        f".s4 {{ animation: show4 {dur} infinite; }}",
        "@keyframes show1 { 0%, 8% { opacity: 0; } 12%, 96% { opacity: 1; } 100% { opacity: 0; } }",
        "@keyframes show2 { 0%, 18% { opacity: 0; } 21%, 96% { opacity: 1; } 100% { opacity: 0; } }",
        "@keyframes show3 { 0%, 46% { opacity: 0; } 50%, 96% { opacity: 1; } 100% { opacity: 0; } }",
        "@keyframes show4 { 0%, 56% { opacity: 0; } 60%, 96% { opacity: 1; } 100% { opacity: 0; } }",
    ]

    body_groups: list[str] = []

    # Render progress bar animated frames if present
    prog_frames = (
        shifted_cr.get(progress_line_idx, []) if progress_line_idx is not None else []
    )
    if progress_line_idx is not None and len(prog_frames) >= 2:
        # Pick up to 4 evenly spaced frames ending at 100%
        if len(prog_frames) > 4:
            picks = [prog_frames[0], prog_frames[len(prog_frames) // 3], prog_frames[(len(prog_frames) * 2) // 3], prog_frames[-1]]
        else:
            picks = prog_frames
        n = len(picks)
        # Span 20% -> 46% across the frames, holding final 100% frame until 96%
        start_pct = 20.0
        end_pct = 46.0
        step = (end_pct - start_pct) / n
        for fi, fr in enumerate(picks):
            a = start_pct + fi * step
            b = start_pct + (fi + 1) * step
            cls = f"pf{fi}"
            if fi < n - 1:
                css_lines.append(
                    f".{cls} {{ animation: {cls} {dur} infinite; }}"
                )
                css_lines.append(
                    f"@keyframes {cls} {{ 0%, {a - 0.5:.1f}% {{ opacity: 0; }} "
                    f"{a:.1f}%, {b - 0.4:.1f}% {{ opacity: 1; }} "
                    f"{b:.1f}%, 100% {{ opacity: 0; }} }}"
                )
            else:
                css_lines.append(
                    f".{cls} {{ animation: {cls} {dur} infinite; }}"
                )
                css_lines.append(
                    f"@keyframes {cls} {{ 0%, {a - 0.5:.1f}% {{ opacity: 0; }} "
                    f"{a:.1f}%, 96% {{ opacity: 1; }} 100% {{ opacity: 0; }} }}"
                )
            rendered = render_runs_svg(progress_line_idx, fr)
            body_groups.append(f'    <g class="{cls}">\n      {rendered}\n    </g>')

        # Reduced-motion rule: hide intermediate frames, show final frame statically
        hide_prev = ", ".join(f".pf{i}" for i in range(n - 1))
        css_lines.append(
            "@media (prefers-reduced-motion: reduce) { "
            f".s1, .s2, .s3, .s4, .pf{n - 1} {{ animation: none; opacity: 1; }} "
            f"{hide_prev} {{ animation: none; opacity: 0; }} }}"
        )
    else:
        css_lines.append(
            "@media (prefers-reduced-motion: reduce) { "
            ".s1, .s2, .s3, .s4 { animation: none; opacity: 1; } }"
        )

    # Render all other lines grouped by stage
    for stage_id in range(5):
        stage_elems: list[str] = []
        for idx, ln in enumerate(all_lines):
            if idx == progress_line_idx and len(prog_frames) >= 2:
                continue
            if stage_of[idx] != stage_id or not ln:
                continue
            rendered = render_runs_svg(idx, ln)
            if rendered:
                stage_elems.append(rendered)
        if stage_elems:
            joined = "\n      ".join(stage_elems)
            body_groups.append(f'    <g class="s{stage_id}">\n      {joined}\n    </g>')

    style_block = "\n    ".join(css_lines)
    groups_block = "\n".join(body_groups)

    return f"""<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {width} {height}" width="{width}" height="{height}" role="img" aria-label="{html.escape(title)}">
  <style>
    {style_block}
  </style>

  <!-- Terminal window frame -->
  <rect x="0.5" y="0.5" width="{width - 1}" height="{height - 1}" rx="12" fill="#0d1117" stroke="#30363d" stroke-width="1"/>
  <path d="M 1 12.5 Q 1 1 12.5 1 L {width - 12.5} 1 Q {width - 1} 1 {width - 1} 12.5 L {width - 1} {titlebar_h} L 1 {titlebar_h} Z" fill="#161b22"/>
  <line x1="1" y1="{titlebar_h}" x2="{width - 1}" y2="{titlebar_h}" stroke="#30363d" stroke-width="1"/>

  <!-- Subtle window dots + title -->
  <circle cx="20" cy="18" r="5" fill="#ff5f56" opacity="0.85"/>
  <circle cx="38" cy="18" r="5" fill="#ffbd2e" opacity="0.85"/>
  <circle cx="56" cy="18" r="5" fill="#27c93f" opacity="0.85"/>
  <text x="{width / 2:.1f}" y="22" text-anchor="middle" fill="#8b949e" font-family="{FONT_STACK}" font-size="12">{html.escape(title)}</text>

  <!-- Real PTY TrueColor output -->
  <g class="term-text">
{groups_block}
  </g>
</svg>
"""


def main() -> int:
    ASSETS.mkdir(parents=True, exist_ok=True)
    proj_ver, node_ver, dsh_ver = read_repo_versions()
    print(f"==> Generating assets (dsh-termux v{proj_ver}, dsh {dsh_ver}, Node v{node_ver})")

    # 1. Dual-theme vector logos
    for theme in ("dark", "light"):
        out = ASSETS / f"logo-{theme}.svg"
        out.write_text(generate_logo(theme), encoding="utf-8")
        print(f"    wrote {out.relative_to(REPO)} ({out.stat().st_size} bytes)")

    # 2. Real-PTY install.sh demo SVG
    inst_lines, inst_cr = capture_install_demo(proj_ver, node_ver, dsh_ver)
    inst_svg = render_terminal_svg(
        title="Termux · install.sh (Android arm64)",
        prompt_cmd="curl -fsSL https://github.com/ErEbusE/dsh-termux/releases/latest/download/install.sh | bash",
        lines=inst_lines,
        cr_frames=inst_cr,
        anim_mode="install",
    )
    inst_out = ASSETS / "demo-install.svg"
    inst_out.write_text(inst_svg, encoding="utf-8")
    print(f"    wrote {inst_out.relative_to(REPO)} ({inst_out.stat().st_size} bytes, {len(inst_lines)} lines)")

    # 3 & 4. Paired narrow-screen SVGs: pixel-exact shared width & height side-by-side
    upd_lines, upd_cr = capture_update_demo(proj_ver, node_ver, dsh_ver, cols=62)
    help_lines, help_cr = capture_help_demo(cols=62)
    pair_lines = max(
        len(wrap_runs_to_cols(upd_lines, 62)),
        len(wrap_runs_to_cols(help_lines, 62)),
    ) + 1  # +1 for the shell prompt line

    upd_svg = render_terminal_svg(
        title="Termux · dsh update -y",
        prompt_cmd="dsh update -y",
        lines=upd_lines,
        cr_frames=upd_cr,
        anim_mode="update",
        min_cols=62,
        min_width=580,
        wrap_cols=62,
        min_lines=pair_lines,
    )
    upd_out = ASSETS / "demo-update.svg"
    upd_out.write_text(upd_svg, encoding="utf-8")
    print(f"    wrote {upd_out.relative_to(REPO)} ({upd_out.stat().st_size} bytes, {len(upd_lines)} lines)")

    help_svg = render_terminal_svg(
        title="Termux · dsh update notes -h",
        prompt_cmd="dsh update notes -h",
        lines=help_lines,
        cr_frames=help_cr,
        anim_mode="static",
        min_cols=62,
        min_width=580,
        wrap_cols=62,
        min_lines=pair_lines,
    )
    help_out = ASSETS / "demo-help.svg"
    help_out.write_text(help_svg, encoding="utf-8")
    print(f"    wrote {help_out.relative_to(REPO)} ({help_out.stat().st_size} bytes, {len(help_lines)} lines)")

    return 0


if __name__ == "__main__":
    sys.exit(main())
