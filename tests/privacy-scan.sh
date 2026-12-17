#!/usr/bin/env bash
# Read-only privacy scan over tracked file names and content.
# Usage: privacy-scan.sh [DIR]   (default: the repo containing this script;
#        DIR may be a plain directory such as a `git archive` extraction)
# PRIVACY_SCAN_SELFTEST=1: copy the tree, plant four bad files, require exit 1
# naming each.
set -euo pipefail

SELF=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ROOT=${1:-$(cd "$SELF/.." && pwd)}

list_files() {
  if git -C "$1" rev-parse --git-dir >/dev/null 2>&1 && [ -z "${PRIVACY_SCAN_ALLFILES:-}" ]; then
    git -C "$1" ls-files -z --cached --others --exclude-standard
  else
    (cd "$1" && find . -path ./.git -prune -o -type f -print0 | sed -z 's#^\./##')
  fi
}

scan() {
  local root=$1 bad=0 f
  while IFS= read -r -d '' f; do
    case "$f" in
      .claude/*|.planning|.planning/*|.obsidian|.obsidian/*|0[0-6]_*|*.png|*.jpg|*.pdf)
        echo "PRIVACY: forbidden tracked path: $f"; bad=1 ;;
    esac
    # self-test script contains the patterns as data; skip content of this file
    [ "$f" = "tests/privacy-scan.sh" ] && continue
    [ -f "$root/$f" ] || continue
    # email-shaped strings, minus noreply-style and git@github.com
    if grep -nIE '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' "$root/$f" \
         | grep -vE 'noreply|git@github\.com' | grep -q .; then
      echo "PRIVACY: email-shaped string in $f"; bad=1
    fi
    if grep -nIE '/home/shmul95|/Users/' "$root/$f" | grep -q .; then
      echo "PRIVACY: personal home path in $f"; bad=1
    fi
    if grep -nIoE '/home/[A-Za-z0-9._-]+' "$root/$f" | grep -vE '/home/(user|u)$' | grep -q .; then
      echo "PRIVACY: non-example /home/<user> path in $f"; bad=1
    fi
    if grep -nIE 'sk-[A-Za-z0-9_-]{8,}|AKIA[0-9A-Z]{8,}|ghp_[A-Za-z0-9]{8,}|github_pat_[A-Za-z0-9_]{8,}|AIza[0-9A-Za-z_-]{8,}|xox[bp]-[A-Za-z0-9-]{8,}|-----BEGIN' "$root/$f" | grep -q .; then
      echo "PRIVACY: API-key shape in $f"; bad=1
    fi
  done < <(list_files "$root")
  return $bad
}

if [ "${PRIVACY_SCAN_SELFTEST:-}" = 1 ]; then
  T=$(mktemp -d)
  trap 'rm -rf "$T"' EXIT
  mkdir "$T/tree"
  (cd "$ROOT" && git ls-files -z) | (cd "$ROOT" && xargs -0 tar -cf -) | tar -xf - -C "$T/tree"
  mkdir -p "$T/tree/.claude"
  printf 'contact: someone@example.org\n' > "$T/tree/planted-email.txt"
  printf 'path: /home/%s/x\n' shmul95 > "$T/tree/planted-home.txt"
  printf 'key: %s%s\n' 'sk-' 'abcdefghijklmnop123' > "$T/tree/planted-key.txt"
  printf 'x\n' > "$T/tree/.claude/x"
  set +e
  out=$(PRIVACY_SCAN_SELFTEST=0 PRIVACY_SCAN_ALLFILES=1 "$SELF/privacy-scan.sh" "$T/tree" 2>&1)
  rc=$?
  set -e
  [ "$rc" -eq 1 ] || { echo "SELFTEST FAIL: expected exit 1, got $rc"; exit 1; }
  for n in planted-email.txt planted-home.txt planted-key.txt .claude/x; do
    grep -qF "$n" <<<"$out" || { echo "SELFTEST FAIL: scan did not name $n"; echo "$out"; exit 1; }
  done
  echo "SELFTEST OK: scan failed on all four planted files"
  exit 0
fi

if scan "$ROOT"; then
  echo "PRIVACY SCAN OK"
else
  exit 1
fi
