#!/data/data/com.termux/files/usr/bin/bash
# update.sh — update dsh or refresh the dsh-termux patch set.
# help-begin
#
# Usage:
#   dsh update [-t TAG | -v VER] [-y]            Update dsh from npm (interactive if no -t/-v)
#   dsh update patches [--from PATH] [--force]   Refresh and re-apply patches only (no npm)
#   dsh update check                             Check local vs remote versions (read-only)
#   dsh update -h                                Show this help
#
# Subcommands:
#   (default)       Refresh the patch set if a newer dsh-termux release exists,
#                   then install the chosen @deepseek-ai/dsh version (>= floor),
#                   re-apply Android patches, configure glibc ELFs, and rewrite
#                   the `dsh` launcher.
#   patches         Refresh lib/ + scripts/update.sh + patches/ + VERSION from
#                   the latest GitHub release (or local --from dir/tar.gz) and
#                   re-apply patches to the installed dsh without touching npm.
#   check           Print installed vs available versions of dsh-termux, Node,
#                   and dsh without modifying anything.
#
# Flags:
#   -t, --tag TAG       npm dist-tag to install (e.g. latest, next, alpha)
#   -v, --version VER   exact @deepseek-ai/dsh version (e.g. 0.2.2-rc.5)
#   -y, --yes           auto-accept prompts (defaults to `latest` if no -t/-v)
#   --from PATH         with `patches`: local directory or .tar.gz patch set
#   --force             with `patches`: re-apply even when already current
#   -h, --help          show this help
# help-end
set -euo pipefail

BASE_DIR="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=../lib/common.sh
source "$BASE_DIR/lib/common.sh"
# shellcheck source=../lib/patches.sh
source "$BASE_DIR/lib/patches.sh"

RUNTIME_DIR="${DSH_RUNTIME_DIR:-$HOME/.local/opt/dsh-termux}"
NODE_BIN="$RUNTIME_DIR/node/bin/node"
NPM_CLI="$RUNTIME_DIR/node/lib/node_modules/npm/bin/npm-cli.js"
APP_DIR="${DSH_APP_DIR:-$RUNTIME_DIR/app}"
PATCHES_DIR="$BASE_DIR/patches"
BIN_DIR="${DSH_BIN_DIR:-$HOME/.local/bin}"
REPO="${DSH_REPO:-ErEbusE/dsh-termux}"

# npm's arborist can OOM at the ~2GB default V8 heap on arm64.
export NODE_OPTIONS="${NODE_OPTIONS:+$NODE_OPTIONS }--max-old-space-size=4096"

ORIG_ARGV=("$@")
SUBCMD="dsh"
DSH_ASSUME_YES=0
SPEC=""
TAG=""
FROM_PATH=""
FORCE=0

usage() { sed -n '/^# help-begin/,/^# help-end/{//!p;}' "$0" >&2; exit 0; }

if [ $# -gt 0 ]; then
  case "$1" in
    patches|check) SUBCMD="$1"; shift ;;
    help) usage ;;
  esac
fi

while [ $# -gt 0 ]; do
  case "$1" in
    -y|--yes) DSH_ASSUME_YES=1 ;;
    -v|--version)
      [ $# -ge 2 ] || { echo "update.sh: -v/--version needs a version" >&2; exit 2; }
      SPEC="$2"; shift ;;
    -t|--tag)
      [ $# -ge 2 ] || { echo "update.sh: -t/--tag needs a dist-tag" >&2; exit 2; }
      TAG="$2"; shift ;;
    --from)
      [ $# -ge 2 ] || { echo "update.sh: --from needs a path" >&2; exit 2; }
      FROM_PATH="$2"; shift ;;
    --force) FORCE=1 ;;
    -h|--help) usage ;;
    *) echo "update.sh: unknown option: $1" >&2; usage ;;
  esac
  shift
done

# --- Helpers -----------------------------------------------------------------

require_runtime() {
  if [ ! -x "$NODE_BIN" ]; then
    echo "!! glibc Node not found at $NODE_BIN. Run: bash scripts/setup.sh" >&2
    exit 1
  fi
  if [ ! -d "$APP_DIR/node_modules/@deepseek-ai/dsh" ]; then
    echo "!! dsh not installed in $APP_DIR. Run: bash scripts/setup.sh" >&2
    exit 1
  fi
}

local_project_version() {
  tr -d '[:space:]' < "$RUNTIME_DIR/VERSION" 2>/dev/null || echo "unknown"
}

local_dsh_version() {
  run_glibc_node "$NODE_BIN" --expose-internals \
    "$APP_DIR/node_modules/@deepseek-ai/dsh/lib/bin.js" --version 2>/dev/null \
    | tr -d '\r' || echo "unknown"
}

local_node_version() {
  run_glibc_node "$NODE_BIN" --version 2>/dev/null | tr -d 'v\r' || echo "unknown"
}

latest_release_tag() {
  local loc tag
  loc="$(curl -sIo /dev/null -w '%{redirect_url}' \
    "https://github.com/$REPO/releases/latest" 2>/dev/null || true)"
  tag="${loc##*/}"
  case "$tag" in
    v*|dsh-*) printf '%s\n' "$tag" ;;
    *) return 1 ;;
  esac
}

# Fetch `@deepseek-ai/dsh` dist-tags as clean JSON `{ "latest": "...", ... }`.
fetch_dist_tags_json() {
  run_glibc_node "$NODE_BIN" "$NPM_CLI" view @deepseek-ai/dsh dist-tags --json 2>/dev/null || true
}

machinery_signature() {
  local dir="$1"
  {
    cat "$dir/VERSION" 2>/dev/null
    cat "$dir/lib/common.sh" "$dir/lib/patches.sh" "$dir/scripts/update.sh" 2>/dev/null
    cat "$dir"/patches/*.patch 2>/dev/null
  } | cksum
}

validate_patch_set() {
  local dir="$1" f missing=0 entries entry patch
  for f in lib/common.sh lib/patches.sh scripts/update.sh VERSION; do
    [ -f "$dir/$f" ] || { echo "!! patch set missing $f: $dir" >&2; missing=1; }
  done
  if [ ! -d "$dir/patches" ] || ! compgen -G "$dir/patches/*.patch" >/dev/null; then
    echo "!! patch set has no patches/*.patch: $dir" >&2
    missing=1
  fi
  [ "$missing" = 0 ] || return 1

  entries="$(bash -c 'source "$1"; printf "%s\n" "${DSH_PATCH_SET[@]}"' _ "$dir/lib/patches.sh" 2>/dev/null)" || {
    echo "!! cannot source $dir/lib/patches.sh" >&2
    return 1
  }
  [ -n "$entries" ] || { echo "!! empty DSH_PATCH_SET in $dir/lib/patches.sh" >&2; return 1; }
  while IFS= read -r entry; do
    [ -n "$entry" ] || continue
    patch="${entry%%:*}"
    [ -f "$dir/patches/$patch" ] || { echo "!! missing registered patch: $patch" >&2; missing=1; }
  done <<< "$entries"
  [ "$missing" = 0 ]
}

stage_patch_set() {
  local dest="$1" work="$2" pkg
  mkdir -p "$dest"
  if [ -n "$FROM_PATH" ]; then
    if [ -d "$FROM_PATH" ]; then
      cp -r "$FROM_PATH/lib" "$FROM_PATH/scripts" "$FROM_PATH/patches" "$dest/" 2>/dev/null || true
      cp "$FROM_PATH/VERSION" "$dest/" 2>/dev/null || true
    elif [ -f "$FROM_PATH" ]; then
      tar -xzf "$FROM_PATH" -C "$dest" lib scripts patches VERSION 2>/dev/null || {
        echo "!! --from: $FROM_PATH is not a valid patch-set tarball" >&2
        return 1
      }
    else
      echo "!! --from: path not found: $FROM_PATH" >&2
      return 1
    fi
    return 0
  fi

  pkg="$work/dsh-termux-patches.tar.gz"
  curl -fsSL --retry 2 --retry-delay 2 -o "$pkg" \
    "https://github.com/$REPO/releases/latest/download/dsh-termux-patches.tar.gz" || {
    echo "!! failed to download dsh-termux-patches.tar.gz from $REPO" >&2
    return 1
  }
  tar -xzf "$pkg" -C "$dest" lib scripts patches VERSION || {
    echo "!! downloaded patch-set archive has unexpected layout" >&2
    return 1
  }
}

install_machinery_from_stage() {
  local stage="$1"
  mkdir -p "$RUNTIME_DIR/lib" "$RUNTIME_DIR/scripts"
  cp "$stage/lib/common.sh" "$stage/lib/patches.sh" "$RUNTIME_DIR/lib/"
  cp "$stage/scripts/update.sh" "$RUNTIME_DIR/scripts/"
  rm -rf "$RUNTIME_DIR/patches"
  cp -r "$stage/patches" "$RUNTIME_DIR/patches"
  cp "$stage/VERSION" "$RUNTIME_DIR/VERSION"
}

rewrite_launcher() {
  local dsh_bin="$APP_DIR/node_modules/@deepseek-ai/dsh/lib/bin.js"
  local wrapper="$RUNTIME_DIR/bin/dsh"
  local updater="$RUNTIME_DIR/scripts/update.sh"
  [ -f "$updater" ] || updater="$BASE_DIR/scripts/update.sh"
  write_dsh_wrapper "$wrapper" "$NODE_BIN" "$dsh_bin" "$updater"
  mkdir -p "$BIN_DIR"
  ln -sf "$wrapper" "$BIN_DIR/dsh"
  echo "==> Launcher updated: $BIN_DIR/dsh -> $wrapper"
}

# --- Subcommand: check -------------------------------------------------------

cmd_check() {
  require_runtime
  configure_glibc_node "$NODE_BIN" >/dev/null 2>&1 || true

  local proj_ver node_ver dsh_ver latest_tag tags_json
  proj_ver="$(local_project_version)"
  node_ver="$(local_node_version)"
  dsh_ver="$(local_dsh_version)"
  latest_tag="$(latest_release_tag 2>/dev/null || echo unavailable)"
  tags_json="$(fetch_dist_tags_json)"

  echo "dsh-termux : v${proj_ver}  (latest release: ${latest_tag})"
  echo "Node.js    : v${node_ver}  (required: ^24.22.3 || >=26.13.1)"
  echo "dsh        : ${dsh_ver}  (support floor: ${DSH_NPM_SUPPORT_FLOOR})"
  if [ -n "$tags_json" ]; then
    echo "npm tags   :"
    run_glibc_node "$NODE_BIN" -e '
      const tags = JSON.parse(process.argv[1]);
      for (const [k, v] of Object.entries(tags)) console.log(`  ${k.padEnd(8)} -> ${v}`);
    ' "$tags_json" 2>/dev/null || echo "  (unparsable)"
  else
    echo "npm tags   : unavailable"
  fi
}

# --- Subcommand: patches -----------------------------------------------------

cmd_patches() {
  require_runtime
  configure_glibc_node "$NODE_BIN"

  local tmp_root stage old_set old_sig new_sig old_ver new_ver src_desc
  tmp_root="${TMPDIR:-$HOME/.cache}/dsh-termux-update"
  mkdir -p "$tmp_root"
  PATCHES_WORK="$(mktemp -d "$tmp_root/patches.XXXXXXXX")"
  trap 'rm -rf "${PATCHES_WORK:-}"' EXIT
  stage="$PATCHES_WORK/stage"

  if [ -n "$FROM_PATH" ]; then
    src_desc="$FROM_PATH"
  else
    src_desc="$(latest_release_tag 2>/dev/null || echo latest)"
  fi
  echo "==> [patches] Staging patch set ($src_desc) ..."
  stage_patch_set "$stage" "$PATCHES_WORK"
  validate_patch_set "$stage"

  old_ver="$(local_project_version)"
  new_ver="$(tr -d '[:space:]' < "$stage/VERSION")"
  old_sig="$(machinery_signature "$RUNTIME_DIR")"
  new_sig="$(machinery_signature "$stage")"

  if [ "$old_sig" = "$new_sig" ] && [ "$FORCE" != 1 ]; then
    echo "==> [patches] Already current (v${old_ver}; $src_desc). Pass --force to re-apply."
    return 0
  fi

  # Snapshot the previous patch set so removed/edited patches reverse cleanly.
  old_set=""
  if [ -f "$RUNTIME_DIR/lib/patches.sh" ] && [ -d "$RUNTIME_DIR/patches" ]; then
    old_set="$PATCHES_WORK/old"
    mkdir -p "$old_set/patches"
    sed -n '/^DSH_PATCH_SET=(/,/^)/p' "$RUNTIME_DIR/lib/patches.sh" > "$old_set/registry.sh"
    cp "$RUNTIME_DIR"/patches/*.patch "$old_set/patches/" 2>/dev/null || true
  fi

  install_machinery_from_stage "$stage"
  echo "==> [patches] Machinery updated: v${old_ver} -> v${new_ver}"

  if [ -n "$old_set" ] && [ -f "$old_set/registry.sh" ]; then
    echo "==> [patches] Reversing previous patch set ..."
    (
      # shellcheck disable=SC1091
      source "$old_set/registry.sh"
      dsh_reverse_patch_set "$APP_DIR" "$old_set/patches"
    )
  fi

  echo "==> [patches] Applying refreshed patch set ..."
  (
    # shellcheck disable=SC1091
    source "$RUNTIME_DIR/lib/common.sh"
    # shellcheck disable=SC1091
    source "$RUNTIME_DIR/lib/patches.sh"
    dsh_apply_patch_set "$APP_DIR" "$RUNTIME_DIR/patches"
    configure_glibc_app_binaries "$APP_DIR"
  )
  rewrite_launcher
  echo "==> [patches] Done. dsh version unchanged ($(local_dsh_version))."
}

# --- Subcommand: dsh (default) -----------------------------------------------

auto_refresh_machinery() {
  [ "${DSH_UPDATER_REFRESHED:-0}" = "1" ] && return 0

  local latest_tag local_ver
  latest_tag="$(latest_release_tag 2>/dev/null || true)"
  [ -n "$latest_tag" ] || return 0
  local_ver="$(local_project_version)"

  if [ "$latest_tag" = "v${local_ver}" ]; then
    echo "    patch set  : current (${latest_tag})"
    return 0
  fi

  echo "==> Newer dsh-termux release detected (local v${local_ver} -> ${latest_tag}); refreshing patch set ..."
  local tmp_root work stage old_sig new_sig
  tmp_root="${TMPDIR:-$HOME/.cache}/dsh-termux-update"
  mkdir -p "$tmp_root"
  work="$(mktemp -d "$tmp_root/auto.XXXXXXXX")"
  stage="$work/stage"
  if ! stage_patch_set "$stage" "$work" || ! validate_patch_set "$stage"; then
    rm -rf "$work"
    echo "    (warning: patch-set refresh failed; continuing with local v${local_ver})" >&2
    return 0
  fi
  old_sig="$(machinery_signature "$RUNTIME_DIR")"
  new_sig="$(machinery_signature "$stage")"
  if [ "$old_sig" = "$new_sig" ]; then
    rm -rf "$work"
    return 0
  fi
  install_machinery_from_stage "$stage"
  rm -rf "$work"
  echo "==> Patch set refreshed; continuing dsh update with new updater ..."
  export DSH_UPDATER_REFRESHED=1
  exec bash "$RUNTIME_DIR/scripts/update.sh" "${ORIG_ARGV[@]}"
}

pick_target_spec() {
  local tags_json="$1"
  if [ -n "$SPEC" ]; then
    printf '@deepseek-ai/dsh@%s\n' "$SPEC"
    return
  fi
  if [ -n "$TAG" ]; then
    printf '@deepseek-ai/dsh@%s\n' "$TAG"
    return
  fi
  if [ "$DSH_ASSUME_YES" = "1" ]; then
    printf '@deepseek-ai/dsh@latest\n'
    return
  fi

  local -a keys=() vals=()
  local k v i=1 choice
  if [ -n "$tags_json" ]; then
    while IFS=$'\t' read -r k v; do
      [ -n "$k" ] || continue
      keys+=("$k"); vals+=("$v")
      printf '      [%d] %-8s -> %s\n' "$i" "$k" "$v" >&2
      i=$((i + 1))
    done < <(run_glibc_node "$NODE_BIN" -e '
      const tags = JSON.parse(process.argv[1]);
      for (const [k, v] of Object.entries(tags)) console.log(`${k}\t${v}`);
    ' "$tags_json" 2>/dev/null || true)
  fi
  echo "      [0] exact version" >&2
  read -r -p "    Select target [1-$((i - 1)), 0=version, Enter=latest]: " choice
  if [ -z "$choice" ]; then
    printf '@deepseek-ai/dsh@latest\n'
    return
  fi
  if [ "$choice" = "0" ]; then
    read -r -p "    Exact version (e.g. 0.2.2-rc.5): " SPEC
    printf '@deepseek-ai/dsh@%s\n' "$SPEC"
    return
  fi
  if [[ "$choice" =~ ^[0-9]+$ ]] && [ "$choice" -ge 1 ] && [ "$choice" -le "${#keys[@]}" ]; then
    printf '@deepseek-ai/dsh@%s\n' "${keys[$((choice - 1))]}"
    return
  fi
  printf '@deepseek-ai/dsh@latest\n'
}

cmd_dsh() {
  require_runtime
  configure_glibc_node "$NODE_BIN"

  local node_ver current_ver tags_json target_spec target_ver floor_rc new_ver
  node_ver="$(local_node_version)"
  if ! validate_node_version "$node_ver" >/dev/null 2>&1; then
    echo "!! Installed Node.js v${node_ver} is below dsh's requirement (^24.22.3 || >=26.13.1)." >&2
    echo "   Reinstall with the latest release or run: bash scripts/install-node.sh" >&2
    exit 1
  fi

  current_ver="$(local_dsh_version)"
  echo "==> [update] dsh updater (dsh-termux v$(local_project_version), Node v${node_ver})"
  echo "    installed  : $current_ver"

  auto_refresh_machinery

  echo "==> Querying npm registry for @deepseek-ai/dsh ..."
  tags_json="$(fetch_dist_tags_json)"

  local prompted_menu=0
  if [ -z "$SPEC" ] && [ -z "$TAG" ] && [ "$DSH_ASSUME_YES" != "1" ]; then
    prompted_menu=1
  fi
  target_spec="$(pick_target_spec "$tags_json")"

  # Resolve to ONE exact version (using JSON dist-tags first, registry fallback).
  local want
  want="$(dsh_spec_version "$target_spec")" || {
    echo "!! Invalid target spec: $target_spec" >&2; exit 1
  }
  [ -n "$want" ] || want="latest"
  if _dsh_semver_parts "$want" >/dev/null 2>&1; then
    target_ver="$want"
  else
    target_ver=""
    if [ -n "$tags_json" ]; then
      target_ver="$(run_glibc_node "$NODE_BIN" -e '
        const tags = JSON.parse(process.argv[1]);
        if (typeof tags[process.argv[2]] === "string") console.log(tags[process.argv[2]]);
      ' "$tags_json" "$want" 2>/dev/null || true)"
    fi
    if [ -z "$target_ver" ]; then
      target_ver="$(dsh_registry_version "$NODE_BIN" "$NPM_CLI" "$want" || true)"
    fi
  fi
  [ -n "$target_ver" ] || {
    echo "!! Cannot resolve '$target_spec' to a single @deepseek-ai/dsh version." >&2
    exit 1
  }

  floor_rc=0; dsh_version_below_floor "$target_ver" || floor_rc=$?
  case "$floor_rc" in
    0) dsh_floor_refusal "$target_ver" "update to"; exit 1 ;;
    1) ;;
    *) echo "!! Uncomparable version: $target_ver" >&2; exit 1 ;;
  esac

  echo "==> Target: @deepseek-ai/dsh@${target_ver}"
  if [ "$prompted_menu" = "0" ] && ! ask_yes_no "Install @deepseek-ai/dsh@${target_ver}?"; then
    echo "Aborted."
    exit 1
  fi

  cd "$APP_DIR"
  echo "==> Installing @deepseek-ai/dsh@${target_ver} (--ignore-scripts) ..."
  run_glibc_node "$NODE_BIN" "$NPM_CLI" install "@deepseek-ai/dsh@${target_ver}" --ignore-scripts

  echo "==> Applying Android patches ..."
  if ! dsh_apply_patch_set "$APP_DIR" "$PATCHES_DIR"; then
    echo "!! Patches do not apply to @deepseek-ai/dsh@${target_ver}." >&2
    echo "   See PATCHES.md to update the failing patch." >&2
    exit 1
  fi
  configure_glibc_app_binaries "$APP_DIR"
  rewrite_launcher

  new_ver="$(local_dsh_version)"
  echo "==> Done: dsh ${current_ver} -> ${new_ver}"
  dsh_warn_removed_agent_loop_agents "$target_ver" "${DSH_HOME:-$HOME/.dsh}" || true
  echo "    Start web UI:  dsh web --port ${DSH_WEB_PORT:-3080}"
}

case "$SUBCMD" in
  check)   cmd_check ;;
  patches) cmd_patches ;;
  dsh)     cmd_dsh ;;
esac
