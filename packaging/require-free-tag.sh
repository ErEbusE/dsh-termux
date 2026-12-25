#!/usr/bin/env bash
# require-free-tag.sh <tag> — refuse an invalid or already-existing release tag.
#
# The single home of the release tag's syntax rule and its collision guard.
# release.yml calls it before building the runtime to fail fast on malformed
# or already-used tags.
#
# Exit 0: the tag is valid and free. Non-zero: it is malformed or taken.
set -euo pipefail

tag="${1:?用法: require-free-tag.sh <tag>}"

if ! [[ "$tag" =~ ^[A-Za-z0-9._-]+$ ]]; then
  echo "::error::Invalid tag '$tag': only letters, digits, '.', '_' and '-' are" >&2
  echo "   allowed (it becomes both a git ref and an asset path)." >&2
  exit 1
fi

existing="$(git ls-remote --tags origin "refs/tags/${tag}" 2>/dev/null || true)"
if [ -n "$existing" ]; then
  echo "::error::Tag $tag already exists. Bump VERSION (or pick another tag) instead of reusing it." >&2
  exit 1
fi
