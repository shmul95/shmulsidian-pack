# shellcheck shell=bash
# Harness: run.sh <tests-dir> [CASEFILE]; env SHMULSIDIAN_SH = script under test.
# Offline; HOME and all fixtures live in a mktemp -d directory.
set -u
DIR=${1:?tests dir}
ONLY=${2:-}
: "${SHMULSIDIAN_SH:?SHMULSIDIAN_SH}"

# shellcheck source=cli/tests/_fixture.sh
. "$DIR/_fixture.sh"

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
assert_not_live "$T" || {
  echo "run.sh: temp dir is inside the live vault" >&2
  exit 1
}
export T
export HOME=$T/home
mkdir -p "$HOME"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t.example.invalid
export GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t.example.invalid
export SHMULSIDIAN_BIN="bash -euo pipefail $SHMULSIDIAN_SH"
export SHMULSIDIAN_SH

fail=0 oks=0
for f in "$DIR"/[a-z]*.sh; do
  [ -e "$f" ] || continue
  b=$(basename "$f")
  case "$b" in run.sh | mutants.sh) continue ;; esac
  if [ -n "$ONLY" ] && [ "$b" != "$ONLY" ]; then continue; fi
  out=$(bash "$f" 2>&1) && rc=0 || rc=$?
  printf '%s\n' "$out"
  n=$(printf '%s\n' "$out" | grep -c '^ok: ' || true)
  oks=$((oks + n))
  if printf '%s\n' "$out" | grep -q '^FAIL: '; then fail=1; fi
  if [ "$rc" -ne 0 ]; then
    echo "FAIL: script $b exited $rc"
    fail=1
  fi
done
if [ "$oks" -eq 0 ] && [ "${SHMULSIDIAN_ALLOW_EMPTY:-}" != 1 ]; then
  echo "FAIL: zero cases ran"
  fail=1
fi
echo "cases ok: $oks"
exit "$fail"
