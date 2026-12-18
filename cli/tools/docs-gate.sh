#!/usr/bin/env bash
# docs-gate.sh FILE | --selftest
# Fails when a required phrase is missing from the file. --selftest removes each
# required phrase from a COPY and requires the gate to fail on it.
set -euo pipefail

gate() {
  local file=$1 p rc=0
  shift
  for p in "$@"; do
    if ! grep -qF -- "$p" "$file"; then
      echo "docs-gate: $file lacks required phrase: $p" >&2
      rc=1
    fi
  done
  return "$rc"
}

CLI_PHRASES=(dry-run --apply --allow-dirty imported- 05_Attachments --attachments attachments unresolved)
README_PHRASES=(docs/cli.md "shmulsidian init" "shmulsidian import" dry-run)

phrases_for() {
  case "$1" in
    docs/cli.md) printf '%s\n' "${CLI_PHRASES[@]}" ;;
    README.md) printf '%s\n' "${README_PHRASES[@]}" ;;
    *) return 1 ;;
  esac
}

run_file() {
  local root=$1 rel=$2 arr=()
  mapfile -t arr < <(phrases_for "$rel")
  gate "$root/$rel" "${arr[@]}"
}

selftest() {
  local root=$1 rel p d arr=() n=0
  for rel in docs/cli.md README.md; do
    run_file "$root" "$rel" || {
      echo "selftest: unmodified $rel fails the gate" >&2
      return 1
    }
    mapfile -t arr < <(phrases_for "$rel")
    for p in "${arr[@]}"; do
      d=$(mktemp -d)
      # strip every occurrence of the phrase from the copy only
      PHRASE=$p perl -pe 's/\Q$ENV{PHRASE}\E//g' "$root/$rel" >"$d/copy"
      if gate "$d/copy" "${arr[@]}" 2>/dev/null; then
        echo "selftest: gate still passes without '$p' in $rel" >&2
        rm -rf -- "$d"
        return 1
      fi
      rm -rf -- "$d"
      n=$((n + 1))
    done
  done
  echo "docs-gate selftest ok ($n negative controls)"
}

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
case "${1:-}" in
  --selftest) selftest "$root" ;;
  docs/cli.md | README.md) run_file "$root" "$1" ;;
  *)
    echo "usage: docs-gate.sh docs/cli.md|README.md|--selftest" >&2
    exit 2
    ;;
esac
