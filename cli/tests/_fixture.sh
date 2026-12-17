# shellcheck shell=bash
# Helpers sourced by case scripts. No `set -e`: callers decide.

# tree_hash DIR: names, types, modes, symlink targets and content (.git skipped).
tree_hash() {
  (
    cd "$1" || exit 1
    {
      find . -path ./.git -prune -o \( -type f -o -type d -o -type l \) -printf '%p %y %m\n' | LC_ALL=C sort
      find . -path ./.git -prune -o -type l -printf '%p %l\n' | LC_ALL=C sort
      find . -path ./.git -prune -o -type f -print0 | LC_ALL=C sort -z | xargs -0 -r sha256sum
    } | sha256sum | cut -d' ' -f1
  )
}

# tree_hash_git DIR: tree_hash plus git dir content, status and HEAD (never
# refreshes the index).
tree_hash_git() {
  local d=$1
  {
    tree_hash "$d"
    if [ -d "$d/.git" ]; then
      (cd "$d/.git" && find . -type f -print0 | LC_ALL=C sort -z | xargs -0 -r sha256sum | sha256sum)
      git -C "$d" --no-optional-locks status --porcelain 2>/dev/null
      git -C "$d" --no-optional-locks rev-parse HEAD 2>/dev/null || echo unborn
    fi
  } | sha256sum | cut -d' ' -f1
}

# mk_vault DIR: a small plain vault.
mk_vault() {
  mkdir -p "$1/00_Inbox" "$1/05_Attachments"
}

# write_note DIR REL CONTENT
write_note() {
  mkdir -p "$(dirname "$1/$2")"
  printf '%s' "$3" >"$1/$2"
}

# file_sha FILE
file_sha() { sha256sum "$1" | cut -d' ' -f1; }

# assert_not_live PATH: non-zero when PATH is at or under the real-home vault.
assert_not_live() {
  local rh live p
  rh=$(getent passwd "$(id -un)" | cut -d: -f6)
  live="$rh/shmul""sidian"
  p=$1
  case "$p" in
    "$live" | "$live"/*) return 1 ;;
  esac
  return 0
}

# run_cases: run every case_* function (defined in the caller) in a subshell
# with errexit off; print `ok: <name>` or `FAIL: <name>`.
run_cases() {
  local c rc=0
  for c in $(declare -F | awk '{print $3}' | grep '^case_' | LC_ALL=C sort); do
    if ( set +e; "$c" ) >/dev/null 2>&1; then
      echo "ok: $c"
    else
      echo "FAIL: $c"
      rc=1
    fi
  done
  return "$rc"
}
