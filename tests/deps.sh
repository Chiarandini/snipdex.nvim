#!/usr/bin/env bash
# Fetch the pinned test dependencies into tests/.deps (gitignored).
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
dir="$here/.deps/friendly-snippets"
sha="7a1c9f7897a4eb078b157a04c7af81e5869215b1"   # friendly-snippets 7a1c9f7, the corpus the design was verified against
if [ "$(git -C "$dir" rev-parse HEAD 2>/dev/null || true)" = "$sha" ]; then
  echo "friendly-snippets already at ${sha:0:7}"; exit 0
fi
rm -rf "$dir"; mkdir -p "$dir"
git -C "$dir" init -q
git -C "$dir" remote add origin https://github.com/rafamadriz/friendly-snippets
git -C "$dir" fetch -q --depth 1 origin "$sha"
git -C "$dir" checkout -q FETCH_HEAD
echo "friendly-snippets at ${sha:0:7}"
