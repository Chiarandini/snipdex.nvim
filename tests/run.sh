#!/usr/bin/env bash
# Run every spec under tests/ (or the ones named), each in its own headless
# Neovim with throwaway XDG directories, so nothing of yours is read or
# written. Non-zero exit if any spec fails.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [ $# -gt 0 ]; then
  specs=("$@")
else
  specs=()
  while IFS= read -r f; do specs+=("$f"); done \
    < <(find "$here/tests" -name '*_spec.lua' -not -path '*/.deps/*' -not -path '*/fixtures/*' | sort)
fi
status=0
for spec in "${specs[@]}"; do
  [ -f "$spec" ] || spec="$here/tests/$spec"
  xdg="$(mktemp -d "${TMPDIR:-/tmp}/snipdex-test.XXXXXX")"
  echo "== ${spec#"$here"/tests/}"
  if ! XDG_STATE_HOME="$xdg/state" XDG_DATA_HOME="$xdg/data" XDG_CACHE_HOME="$xdg/cache" \
       XDG_CONFIG_HOME="$xdg/config" SNIPDEX_TMP="$xdg" \
       nvim --headless --clean -u "$here/tests/minimal_init.lua" -l "$spec"; then
    status=1
  fi
  rm -rf "$xdg"
done
exit $status
