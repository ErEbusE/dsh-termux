#!/data/data/com.termux/files/usr/bin/bash
# staging.sh — manage a long-lived, isolated staging environment (`dsh-staging`)
# alongside the production `dsh` install.
#
# Layout (mirrors production, zero overlap):
#   Runtime : ~/.local/opt/dsh-termux-staging/   (disposable; rebuilt on install)
#   Data    : ~/.dsh-staging/                    (long-lived DSH_HOME)
#   Command : ~/.local/bin/dsh-staging           (symlink -> <runtime>/bin/dsh-staging)
#
# Guarantees:
#   - Never touches ~/.local/opt/dsh-termux, ~/.local/opt/dsh-termux-runtime,
#     ~/.local/bin/dsh, ~/.bashrc, or writes to ~/.dsh.
#   - Credential seeding (`sync-creds`, also run once on first install) performs
#     a one-way copy of ~/.dsh/.credentials.yaml and ~/.dsh/.env with mode 0600
#     only — never symlinks, and never copies settings.yaml or sessions/.
#
# Usage:
#   bash scripts/staging.sh install [-t TAG | -v VER | -p TARBALL | -r RELEASE] [-y]
#   bash scripts/staging.sh sync-creds [--force]
#   bash scripts/staging.sh status
#   bash scripts/staging.sh clean [--all]
#   bash scripts/staging.sh -h
set -euo pipefail

BASE_DIR="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=../lib/common.sh
source "$BASE_DIR/lib/common.sh"

STAGING_DIR="${DSH_STAGING_DIR:-$HOME/.local/opt/dsh-termux-staging}"
STAGING_HOME="${DSH_STAGING_HOME:-$HOME/.dsh-staging}"
PROD_HOME="${DSH_PROD_HOME:-$HOME/.dsh}"
BIN_DIR="${DSH_BIN_DIR:-$HOME/.local/bin}"
CMD_NAME="dsh-staging"
STAGING_TEMP_PATHS=()

staging_cleanup() {
  local p
  for p in "${STAGING_TEMP_PATHS[@]:-}"; do
    [ -n "$p" ] && [ -e "$p" ] && rm -rf "$p"
  done
  STAGING_TEMP_PATHS=()
}
trap 'staging_cleanup' EXIT

usage() {
  cat >&2 <<'EOF'
Usage: bash scripts/staging.sh <command> [options]

Commands:
  install [-t TAG | -v VER | -p TARBALL | -r RELEASE] [-y]
                                   Install or rebuild ~/.local/opt/dsh-termux-staging
                                   (from npm, a local runtime tarball, or a GitHub release)
                                   and symlink ~/.local/bin/dsh-staging
  sync-creds [--force]             One-way copy ~/.dsh/{.credentials.yaml,.env}
                                   into ~/.dsh-staging/ (mode 0600; never copies
                                   settings.yaml or sessions/)
  status                           Show staging runtime, versions, and data state
  clean [--all]                    Remove staging runtime + symlink (--all also
                                   deletes ~/.dsh-staging/)
  help                             Show this help

Environment overrides:
  DSH_STAGING_DIR    runtime dir (default: ~/.local/opt/dsh-termux-staging)
  DSH_STAGING_HOME   DSH_HOME for dsh-staging (default: ~/.dsh-staging)
  DSH_BIN_DIR        symlink dir (default: ~/.local/bin)
  DSH_NODE_VERSION   Node.js version override (default: NODE_VERSION file)
  DSH_REPO           GitHub repo for -r/--release (default: ErEbusE/dsh-termux)
EOF
}

write_staging_wrapper() {
  local wrapper="$1" node_bin="$2" dsh_bin="$3" staging_home="$4" updater="${5:-}"
  DSH_WRAPPER_DSH_HOME="$staging_home" \
  DSH_WRAPPER_SKIP_LAUNCHER_REWRITE=1 \
  DSH_WRAPPER_CMD_NAME="$CMD_NAME" \
  DSH_WRAPPER_WEB_PORT="${DSH_WEB_PORT:-3180}" \
    write_dsh_wrapper "$wrapper" "$node_bin" "$dsh_bin" "$updater"
}

sync_creds() {
  local force=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --force) force=1 ;;
      -h|--help) usage; exit 0 ;;
      *)
        ui_err "Usage" "staging.sh sync-creds: unknown option: $1"
        ui_hint "Run 'bash scripts/staging.sh -h' for usage."
        exit 2 ;;
    esac
    shift
  done

  if [ "${DSH_SUBSTAGE:-0}" != "1" ]; then
    ui_header "Staging · Credentials"
  fi

  mkdir -p "$STAGING_HOME"
  chmod 700 "$STAGING_HOME"

  local copied=0 skipped=0 missing=0 name src dst
  for name in .credentials.yaml .env; do
    src="$PROD_HOME/$name"
    dst="$STAGING_HOME/$name"
    if [ ! -f "$src" ]; then
      missing=$((missing + 1))
      continue
    fi
    if [ -e "$dst" ] && [ "$force" != 1 ]; then
      ui_info "Credentials" "keep existing: $(dsh_display_path "$dst") (pass --force to overwrite)"
      skipped=$((skipped + 1))
      continue
    fi
    # One-way copy only (never symlink), always 0600.
    rm -f "$dst"
    cp "$src" "$dst"
    chmod 600 "$dst"
    ui_ok "Credentials" "copied (0600): $name -> $(dsh_display_path "$dst")"
    copied=$((copied + 1))
  done
  ui_ok "Credentials" "sync complete (copied=$copied, kept=$skipped, absent-in-prod=$missing)"
}

cmd_install() {
  local spec="" tag="" pkg_path="" release_tag="" assume_yes=0 sources=0
  while [ $# -gt 0 ]; do
    case "$1" in
      -y|--yes) assume_yes=1 ;;
      -v|--version)
        [ $# -ge 2 ] || { ui_err "Usage" "staging.sh: -v requires a version"; exit 2; }
        spec="$2"; shift ;;
      -t|--tag)
        [ $# -ge 2 ] || { ui_err "Usage" "staging.sh: -t requires a dist-tag"; exit 2; }
        tag="$2"; shift ;;
      -p|--package)
        [ $# -ge 2 ] || { ui_err "Usage" "staging.sh: -p requires a tarball path"; exit 2; }
        pkg_path="$2"; shift ;;
      -r|--release)
        [ $# -ge 2 ] || { ui_err "Usage" "staging.sh: -r requires a release tag"; exit 2; }
        release_tag="$2"; shift ;;
      -h|--help) usage; exit 0 ;;
      *)
        ui_err "Usage" "staging.sh install: unknown option: $1"
        ui_hint "Run 'bash scripts/staging.sh -h' for usage."
        exit 2 ;;
    esac
    shift
  done

  [ -n "$spec" ] && sources=$((sources + 1))
  [ -n "$tag" ] && sources=$((sources + 1))
  [ -n "$pkg_path" ] && sources=$((sources + 1))
  [ -n "$release_tag" ] && sources=$((sources + 1))
  if [ "$sources" -gt 1 ]; then
    ui_err "Usage" "staging.sh install: specify only one of -t, -v, -p, or -r."
    ui_hint "Run 'bash scripts/staging.sh -h' for usage."
    exit 2
  fi

  ui_header "Staging · Install"

  local app_dir="$STAGING_DIR/app"
  local node_bin="$STAGING_DIR/node/bin/node"
  local dsh_bin="$app_dir/node_modules/@deepseek-ai/dsh/lib/bin.js"
  local wrapper="$STAGING_DIR/bin/$CMD_NAME"
  local prev_ver=""
  if [ -x "$wrapper" ]; then
    prev_ver="$("$wrapper" --version 2>/dev/null | tr -d '\r' || true)"
  fi

  if [ -n "$pkg_path" ] || [ -n "$release_tag" ]; then
    local tmp_root dl_dir tarball url sums_url staging_parent staging_new staging_backup elf_log
    tmp_root="${TMPDIR:-$HOME/.cache/dsh-termux}"
    mkdir -p "$tmp_root"
    dl_dir="$(mktemp -d "$tmp_root/dsh-staging-pkg.XXXXXXXX")"
    STAGING_TEMP_PATHS+=("$dl_dir")

    ui_step "Build" "Installing isolated staging environment from runtime archive"
    ui_info "Runtime" "$(dsh_display_path "$STAGING_DIR")"
    ui_info "DSH_HOME" "$(dsh_display_path "$STAGING_HOME")"
    ui_info "Command" "$(dsh_display_path "$BIN_DIR/$CMD_NAME")"

    if [ -n "$pkg_path" ]; then
      if [ ! -f "$pkg_path" ]; then
        ui_err "Package" "Runtime tarball not found: $pkg_path"
        exit 1
      fi
      tarball="$pkg_path"
      ui_info "Source" "$(dsh_display_path "$pkg_path")"
    else
      if [ "$release_tag" = "latest" ]; then
        url="https://github.com/${DSH_REPO}/releases/latest/download/dsh-termux-runtime.tar.gz"
        sums_url="https://github.com/${DSH_REPO}/releases/latest/download/SHA256SUMS"
      else
        url="https://github.com/${DSH_REPO}/releases/download/${release_tag}/dsh-termux-runtime.tar.gz"
        sums_url="https://github.com/${DSH_REPO}/releases/download/${release_tag}/SHA256SUMS"
      fi
      tarball="$dl_dir/dsh-termux-runtime.tar.gz"
      ui_info "Source" "${DSH_REPO} (${release_tag})"
      ui_step "Download" "Fetching dsh-termux-runtime.tar.gz"
      if ! curl -fsSL --retry 2 --retry-delay 2 --connect-timeout 15 --max-time 300 -o "$tarball" "$url"; then
        ui_err "Download" "Failed to download ${url}"
        exit 1
      fi
      ui_ok "Download" "dsh-termux-runtime.tar.gz fetched"
      local verify_rc=0
      dsh_verify_release_sha256 "$tarball" "dsh-termux-runtime.tar.gz" "$sums_url" "$dl_dir" >"$dl_dir/verify.log" 2>&1 || verify_rc=$?
      case "$verify_rc" in
        0) ui_ok "Verified" "dsh-termux-runtime.tar.gz (SHA-256 OK)" ;;
        2) ui_warn "Verify" "SHA256SUMS not published for ${release_tag}; skipping checksum check" ;;
        *)
          ui_err "Verify" "Checksum verification failed for dsh-termux-runtime.tar.gz"
          dump_log_on_error "$dl_dir/verify.log"
          exit 1 ;;
      esac
    fi

    staging_parent="$(dirname "$STAGING_DIR")"
    mkdir -p "$staging_parent"
    staging_new="${STAGING_DIR}.new.$$"
    staging_backup="${STAGING_DIR}.old.$$"
    rm -rf "$staging_new" "$staging_backup"
    mkdir -p "$staging_new"
    STAGING_TEMP_PATHS+=("$staging_new")

    ui_step "Extract" "Unpacking runtime into staging directory"
    if ! tar -xzf "$tarball" -C "$staging_new"; then
      ui_err "Extract" "Failed to extract $(dsh_display_path "$tarball")"
      exit 1
    fi
    if [ ! -x "$staging_new/node/bin/node" ] || [ ! -f "$staging_new/app/node_modules/@deepseek-ai/dsh/lib/bin.js" ]; then
      ui_err "Package" "Archive missing node/bin/node or @deepseek-ai/dsh/lib/bin.js"
      exit 1
    fi

    elf_log="$dl_dir/elf.log"
    ui_step "Configure" "Configuring glibc ELF interpreters"
    if ! {
      configure_glibc_node "$staging_new/node/bin/node"
      configure_glibc_app_binaries "$staging_new/app"
    } >"$elf_log" 2>&1; then
      ui_err "Configure" "Failed to configure glibc ELF interpreters."
      dump_log_on_error "$elf_log"
      exit 1
    fi
    ui_ok "Configure" "glibc ELFs ready"

    if [ -e "$STAGING_DIR" ] || [ -L "$STAGING_DIR" ]; then
      if ! mv "$STAGING_DIR" "$staging_backup"; then
        ui_err "Swap" "Failed to back up existing $(dsh_display_path "$STAGING_DIR")"
        exit 1
      fi
    fi
    if ! mv "$staging_new" "$STAGING_DIR"; then
      if [ -e "$staging_backup" ] || [ -L "$staging_backup" ]; then
        mv "$staging_backup" "$STAGING_DIR" 2>/dev/null || true
      fi
      ui_err "Swap" "Failed to move staged runtime into $(dsh_display_path "$STAGING_DIR") (rolled back)"
      exit 1
    fi
    rm -rf "$staging_backup"
    ui_ok "Installed" "$(dsh_display_path "$STAGING_DIR")"
  else
    local dsh_spec="@deepseek-ai/dsh@latest"
    if [ -n "$spec" ]; then
      dsh_spec="@deepseek-ai/dsh@$spec"
    elif [ -n "$tag" ]; then
      dsh_spec="@deepseek-ai/dsh@$tag"
    fi

    ui_step "Build" "Building isolated staging environment"
    ui_info "Runtime" "$(dsh_display_path "$STAGING_DIR")"
    ui_info "DSH_HOME" "$(dsh_display_path "$STAGING_HOME")"
    ui_info "Command" "$(dsh_display_path "$BIN_DIR/$CMD_NAME")"
    ui_info "Target" "$dsh_spec"

    export DSH_RUNTIME_DIR="$STAGING_DIR"
    export DSH_APP_DIR="$app_dir"
    export DSH_VERSION="$dsh_spec"
    export DSH_ASSUME_YES="$assume_yes"

    DSH_SUBSTAGE=1 bash "$BASE_DIR/scripts/install-node.sh"
    DSH_SUBSTAGE=1 bash "$BASE_DIR/scripts/install-dsh.sh"
    DSH_SUBSTAGE=1 bash "$BASE_DIR/scripts/apply-patches.sh"

    ui_step "Bundle" "Bundling libs + updater + patches into $(dsh_display_path "$STAGING_DIR")"
    dsh_install_machinery "$BASE_DIR" "$STAGING_DIR"
  fi

  write_staging_wrapper "$wrapper" "$node_bin" "$dsh_bin" "$STAGING_HOME" "$STAGING_DIR/scripts/update.sh"
  mkdir -p "$BIN_DIR"
  ln -sf "$wrapper" "$BIN_DIR/$CMD_NAME"
  ui_ok "Wrapper" "$(dsh_display_path "$wrapper")"
  ui_info "Opener" "$(dsh_display_path "$STAGING_DIR/bin/dsh-open")"
  ui_ok "Symlink" "$(dsh_display_path "$BIN_DIR/$CMD_NAME") -> $(dsh_display_path "$wrapper")"

  ui_step "Credentials" "Seeding into $(dsh_display_path "$STAGING_HOME") (one-way, 0600, no overwrite)"
  DSH_SUBSTAGE=1 sync_creds

  local installed_ver node_ver project_ver mig_warn_v04
  node_ver="$(run_glibc_node "$node_bin" --version 2>/dev/null | tr -d '\r' || echo unknown)"
  installed_ver="$("$wrapper" --version 2>/dev/null | tr -d '\r' || echo unknown)"
  project_ver="$(tr -d '[:space:]' < "$STAGING_DIR/VERSION" 2>/dev/null || echo unknown)"
  mig_warn_v04="$(dsh_warn_v04_migrations "$installed_ver" "$STAGING_HOME" "$prev_ver" 2>&1 || true)"
  if [ -n "$mig_warn_v04" ]; then
    ui_warn "Migration" "dsh 0.4.0+ storage/config migration notices (not modified)"
    dump_warn_text "$mig_warn_v04"
  fi
  printf '\n'
  ui_rule
  printf '\n'
  ui_brand_banner "$project_ver" "dsh ${installed_ver}" "Node ${node_ver} · DSH_HOME $(dsh_display_path "$STAGING_HOME")"
  printf '\n'
  ui_info "Try" "${CMD_NAME} --version"
  ui_info "Web UI" "${CMD_NAME} web --port 3180"
}

cmd_status() {
  ui_header "Staging · Status"
  local node_bin="$STAGING_DIR/node/bin/node"
  local wrapper="$STAGING_DIR/bin/$CMD_NAME"
  local link="$BIN_DIR/$CMD_NAME"

  ui_info "Runtime" "$(dsh_display_path "$STAGING_DIR") ($([ -d "$STAGING_DIR" ] && echo present || echo absent))"
  if [ -x "$node_bin" ]; then
    ui_info "Node.js" "$(run_glibc_node "$node_bin" --version 2>/dev/null | tr -d '\r' || echo broken)"
  else
    ui_info "Node.js" "absent"
  fi
  if [ -x "$wrapper" ]; then
    ui_info "dsh" "$("$wrapper" --version 2>/dev/null | tr -d '\r' || echo broken)"
  else
    ui_info "dsh" "absent"
  fi
  if [ -L "$link" ]; then
    ui_info "Symlink" "$(dsh_display_path "$link") -> $(dsh_display_path "$(readlink "$link")")"
  else
    ui_info "Symlink" "absent ($(dsh_display_path "$link"))"
  fi
  ui_info "DSH_HOME" "$(dsh_display_path "$STAGING_HOME") ($([ -d "$STAGING_HOME" ] && echo present || echo absent))"
  ui_info "Credentials" "$([ -f "$STAGING_HOME/.credentials.yaml" ] && echo present || echo absent)"
  ui_info "Env file" "$([ -f "$STAGING_HOME/.env" ] && echo present || echo absent)"
  ui_info "Settings" "$([ -f "$STAGING_HOME/settings.yaml" ] && echo present || echo absent)"
}

cmd_clean() {
  local clean_all=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --all) clean_all=1 ;;
      -h|--help) usage; exit 0 ;;
      *)
        ui_err "Usage" "staging.sh clean: unknown option: $1"
        ui_hint "Run 'bash scripts/staging.sh -h' for usage."
        exit 2 ;;
    esac
    shift
  done

  ui_header "Staging · Clean"

  if [ -L "$BIN_DIR/$CMD_NAME" ] || [ -f "$BIN_DIR/$CMD_NAME" ]; then
    rm -f "$BIN_DIR/$CMD_NAME"
    ui_ok "Removed" "symlink: $(dsh_display_path "$BIN_DIR/$CMD_NAME")"
  fi
  if [ -d "$STAGING_DIR" ]; then
    rm -rf "$STAGING_DIR"
    ui_ok "Removed" "runtime: $(dsh_display_path "$STAGING_DIR")"
  fi
  if [ "$clean_all" = 1 ]; then
    if [ -d "$STAGING_HOME" ]; then
      rm -rf "$STAGING_HOME"
      ui_ok "Removed" "data: $(dsh_display_path "$STAGING_HOME")"
    fi
  else
    ui_info "Kept" "data: $(dsh_display_path "$STAGING_HOME") (pass --all to delete it too)"
  fi
  ui_ok "Staging" "clean complete"
}

cmd="${1:-help}"
if [ $# -gt 0 ]; then shift; fi

case "$cmd" in
  install)    cmd_install "$@" ;;
  sync-creds) sync_creds "$@" ;;
  status)     cmd_status "$@" ;;
  clean)      cmd_clean "$@" ;;
  -h|--help|help) usage ;;
  *)
    ui_err "Staging" "unknown command: $cmd"
    ui_hint "Run 'bash scripts/staging.sh -h' for usage."
    exit 2 ;;
esac
