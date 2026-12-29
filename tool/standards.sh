#!/usr/bin/env bash
# LOCKED by flutter-standards. Do not edit: preflight compares every byte.
# Runs the tools of the version pinned in .standards-version, from a cached
# checkout, so they also start when this project's own packages do not install.
#   tool/standards.sh help
set -euo pipefail
# In a hook these point at the repository that is being committed or pushed.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_OBJECT_DIRECTORY GIT_PREFIX
cd "$(dirname "${BASH_SOURCE[0]}")/.."

url=https://github.com/Hamza-Shewa/flutter-standards.git
sha=$(tr -d '[:space:]' <.standards-version)
[[ $sha =~ ^[0-9a-f]{40}$ ]] || { echo ".standards-version must hold a full commit SHA." >&2; exit 2; }

cache=${XDG_CACHE_HOME:-$HOME/.cache}/flutter-standards/$sha
ready() {
  [ "$(git -C "$cache" rev-parse HEAD 2>/dev/null)" = "$sha" ] &&
    [ -z "$(git -C "$cache" status --porcelain 2>/dev/null)" ]
}
if ! ready; then
  tmp=$cache.$$
  mkdir -p "$(dirname "$cache")"
  rm -rf "$tmp"
  git clone --quiet "$url" "$tmp"
  git -C "$tmp" -c advice.detachedHead=false checkout --quiet "$sha"
  # Another first run may have finished in the meantime. Keep its copy.
  if ! ready; then
    rm -rf "$cache"
    mv "$tmp" "$cache"
  fi
  rm -rf "$tmp" "$cache/${tmp##*/}"
fi
exec dart "$cache/packages/preflight/bin/standards.dart" "$@"
