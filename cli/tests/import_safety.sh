# shellcheck shell=bash
# import apply safety cases (SHC-06): refusals leave hashes unchanged, git
# state is never altered.
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=cli/tests/_fixture.sh
. "$HERE/_fixture.sh"

sh_() { $SHMULSIDIAN_BIN "$@"; }

mk_sfix() {
  B=$(mktemp -d "$T/s.XXXXXX")
  S=$B/srcv
  D=$B/dstv
  mk_vault "$S"
  mk_vault "$D"
  write_note "$S" a.md 'A [[b]]'
  write_note "$S" b.md 'B'
  write_note "$D" keep.md 'keep'
}

# git_dst: make D a git repo with one commit.
git_dst() {
  git -C "$D" init -q
  git -C "$D" add -A
  git -C "$D" commit -qm init
}

gitdir_hash() { (cd "$1/.git" && find . -type f -print0 | LC_ALL=C sort -z | xargs -0 -r sha256sum | sha256sum); }

case_dirty_refused() {
  local h0 s0 err
  mk_sfix
  git_dst
  write_note "$D" untracked.md 'u'
  h0=$(tree_hash_git "$D")
  s0=$(tree_hash "$S")
  err=$(sh_ import "$S" "$D" --apply 2>&1) && return 1
  printf '%s' "$err" | grep -q -- '--allow-dirty' || return 1
  [ "$h0" = "$(tree_hash_git "$D")" ] || return 1
  [ "$s0" = "$(tree_hash "$S")" ] || return 1
  # modified tracked file is dirty too
  rm -f "$D/untracked.md"
  printf 'changed' >"$D/keep.md"
  h0=$(tree_hash_git "$D")
  sh_ import "$S" "$D" --apply >/dev/null 2>&1 && return 1
  [ "$h0" = "$(tree_hash_git "$D")" ] || return 1
  # dry-run is fine on a dirty dst and changes nothing
  sh_ import "$S" "$D" >/dev/null || return 1
  [ "$h0" = "$(tree_hash_git "$D")" ] || return 1
}

case_allow_dirty_ok() {
  local head0
  mk_sfix
  git_dst
  write_note "$D" untracked.md 'u'
  head0=$(git -C "$D" rev-parse HEAD)
  sh_ import "$S" "$D" --apply --allow-dirty >/dev/null || return 1
  [ "$head0" = "$(git -C "$D" rev-parse HEAD)" ] || return 1
  [ -f "$D/a.md" ] || return 1
  git -C "$D" status --porcelain | grep -qxF '?? a.md' || return 1
  git -C "$D" diff --cached --quiet || return 1
}

case_apply_no_commit_no_stage() {
  local head0 count0 g0
  mk_sfix
  git_dst
  head0=$(git -C "$D" rev-parse HEAD)
  count0=$(git -C "$D" rev-list --all --count)
  g0=$(gitdir_hash "$D")
  sh_ import "$S" "$D" --apply >/dev/null || return 1
  [ -f "$D/a.md" ] || return 1
  [ "$head0" = "$(git -C "$D" rev-parse HEAD)" ] || return 1
  git -C "$D" diff --cached --quiet || return 1
  [ -z "$(git -C "$D" stash list)" ] || return 1
  [ "$count0" = "$(git -C "$D" rev-list --all --count)" ] || return 1
  [ "$g0" = "$(gitdir_hash "$D")" ] || return 1
}

case_nongit_dst_ok() {
  mk_sfix
  sh_ import "$S" "$D" --apply >/dev/null || return 1
  [ -f "$D/a.md" ] || return 1
}

case_nested_refused() {
  local h0 s0 hs
  mk_sfix
  mkdir -p "$S/inner" "$D/inner"
  write_note "$S/inner" i.md 'I'
  ln -s "$D" "$B/dlink"
  ln -s "$S" "$B/slink"
  h0=$(tree_hash "$D")
  s0=$(tree_hash "$S")
  # src == dst
  sh_ import "$S" "$S" --apply >/dev/null 2>&1 && return 1
  sh_ import "$S" "$B/slink" --apply >/dev/null 2>&1 && return 1
  # src inside dst (also through a symlinked path)
  sh_ import "$D/inner" "$D" --apply >/dev/null 2>&1 && return 1
  sh_ import "$B/dlink/inner" "$D" --apply >/dev/null 2>&1 && return 1
  # dst inside src
  sh_ import "$S" "$S/inner" --apply >/dev/null 2>&1 && return 1
  sh_ import "$S" "$B/slink/inner" --apply >/dev/null 2>&1 && return 1
  # missing dirs
  sh_ import "$B/nope" "$D" --apply >/dev/null 2>&1 && return 1
  sh_ import "$S" "$B/nope" --apply >/dev/null 2>&1 && return 1
  hs=$(tree_hash "$S")
  [ "$h0" = "$(tree_hash "$D")" ] || return 1
  [ "$s0" = "$hs" ] || return 1
  [ ! -e "$B/nope" ] || return 1
}

case_protected_paths_untouched() {
  local ob g0 s0
  mk_sfix
  write_note "$S" .obsidian/xobs.json '{}'
  write_note "$S" .git/yproto 'y'
  write_note "$S" .trash/ztrash.md 'z'
  write_note "$S" sub/.obsidian/nested.json '{}'
  write_note "$D" .obsidian/workspace.json 'WS'
  git_dst
  ob=$(file_sha "$D/.obsidian/workspace.json")
  g0=$(gitdir_hash "$D")
  s0=$(tree_hash "$S")
  sh_ import "$S" "$D" --apply --allow-dirty >/dev/null || return 1
  [ -z "$(find "$D" -path "$D/.git" -prune -o \( -name xobs.json -o -name yproto -o -name 'ztrash*' -o -name nested.json \) -print)" ] || return 1
  [ "$ob" = "$(file_sha "$D/.obsidian/workspace.json")" ] || return 1
  [ "$g0" = "$(gitdir_hash "$D")" ] || return 1
  [ "$s0" = "$(tree_hash "$S")" ] || return 1
  [ ! -e "$D/.trash" ] || return 1
  # attachments may not be pointed into a protected dir
  sh_ import "$S" "$D" --apply --allow-dirty --attachments .git/att >/dev/null 2>&1 && return 1
  [ "$g0" = "$(gitdir_hash "$D")" ] || return 1
}

case_escape_paths_skipped() {
  local dh out
  mk_sfix
  mkdir -p "$B/decoy"
  write_note "$B/decoy" secret.md 'SECRET'
  dh=$(tree_hash "$B/decoy")
  ln -s ../decoy/secret.md "$S/evil.md"
  ln -s ../decoy "$S/lnk"
  ln -s /etc/hostname "$S/abs.txt"
  out=$(sh_ import "$S" "$D" --apply) || return 1
  [ "$dh" = "$(tree_hash "$B/decoy")" ] || return 1
  printf '%s\n' "$out" | grep -qxF '  skipped evil.md: symlink' || return 1
  printf '%s\n' "$out" | grep -qxF '  skipped lnk: symlink' || return 1
  [ -z "$(find "$D" -name 'secret*' -o -name evil.md -o -name lnk -o -name 'hostname*' -o -name abs.txt)" ] || return 1
}

# gate_git_write and its planted controls live in static_gates.sh; run it
# against the same source under test.
case_static_git_gate() {
  local out
  out=$(bash "$HERE/static_gates.sh" 2>&1) || true
  printf '%s\n' "$out" | grep -qxF 'ok: case_git_write_real' || return 1
  printf '%s\n' "$out" | grep -qxF 'ok: case_git_write_control' || return 1
}

run_cases
