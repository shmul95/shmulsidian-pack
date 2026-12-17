#!/usr/bin/env bash
# no-python.sh DIR: fail (exit 1) if any non-comment line of a *.sh or *.pl
# file under DIR references the forbidden interpreter. The bracket spelling in
# the pattern keeps this source from matching itself.
set -euo pipefail
dir=${1:?usage: no-py.sh DIR}
[ -d "$dir" ] || { echo "no-py: not a directory: $dir" >&2; exit 2; }
# vacuity guard: the scan must see at least one .sh and one .pl file
[ -n "$(find "$dir" -name '*.sh' -print -quit)" ] || { echo "no-py: no .sh files under $dir" >&2; exit 2; }
[ -n "$(find "$dir" -name '*.pl' -print -quit)" ] || { echo "no-py: no .pl files under $dir" >&2; exit 2; }
hits=$({ grep -rIh --include='*.sh' --include='*.pl' '' "$dir" || true; } | { grep -v '^ *#' || true; } | { grep -E 'pyth[o]n' || true; })
if [ -n "$hits" ]; then
  echo "no-py: forbidden reference found:" >&2
  printf '%s\n' "$hits" >&2
  exit 1
fi
