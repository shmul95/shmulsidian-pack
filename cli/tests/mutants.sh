# shellcheck shell=bash
# Property-driven mutant runner: mutants.sh <tests-dir>; env SHMULSIDIAN_SH.
# Mutant file: line 1 `# test: <casefile>`, line 2 `# expect: <case_name>`,
# rest is a perl program applied with `perl -0pi`.
set -u
DIR=${1:?tests dir}
: "${SHMULSIDIAN_SH:?SHMULSIDIAN_SH}"

W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
bad=0
declare -A green=()
n=0

shopt -s nullglob
for m in "$DIR"/mutants/*.pl; do
  name=$(basename "$m")
  n=$((n + 1))
  cf=$(sed -n '1s/^# test: //p' "$m")
  ex=$(sed -n '2s/^# expect: //p' "$m")
  if [ -z "$cf" ] || [ -z "$ex" ]; then
    echo "BAD-HEADER: $name"
    bad=1
    continue
  fi
  md=$W/$name.d
  mkdir -p "$md"
  copy=$md/$(basename "$SHMULSIDIAN_SH")
  cp "$SHMULSIDIAN_SH" "$copy"
  prog=$(tail -n +3 "$m")
  if ! perl -0pi -e "$prog" "$copy"; then
    echo "PERL-ERROR: $name"
    bad=1
    continue
  fi
  if cmp -s "$SHMULSIDIAN_SH" "$copy"; then
    echo "VACUOUS: $name"
    bad=1
    continue
  fi
  if ! bash -n "$copy" 2>/dev/null; then
    echo "SYNTAX: $name"
    bad=1
    continue
  fi
  if [ -z "${green[$cf]:-}" ]; then
    if SHMULSIDIAN_SH=$SHMULSIDIAN_SH bash "$DIR/run.sh" "$DIR" "$cf" >"$md/base.out" 2>&1; then
      green[$cf]=1
    else
      echo "UNMUTATED-RED: $cf (for $name)"
      bad=1
      continue
    fi
  fi
  if SHMULSIDIAN_SH=$copy bash "$DIR/run.sh" "$DIR" "$cf" >"$md/mut.out" 2>&1; then
    echo "SURVIVED: $name"
    bad=1
  elif grep -qxF "FAIL: $ex" "$md/mut.out"; then
    echo "killed: $name by $ex"
  else
    echo "WRONG-KILL: $name"
    bad=1
  fi
done
if [ "$n" -eq 0 ]; then
  echo "NO-MUTANTS"
  bad=1
fi
exit "$bad"
