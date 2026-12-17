# shellcheck shell=bash
# init cases. Sourced helpers; run via run.sh.
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=cli/tests/_fixture.sh
. "$HERE/_fixture.sh"

sh_() { $SHMULSIDIAN_BIN "$@"; }
new_t() { mktemp -d "$T/c.XXXXXX"; }

SCAFFOLD="00_Inbox 01_Zettelkasten 02_Projects 03_References 04_Archive 05_Attachments/Organized 06_Metadata/Templates 06_Metadata/Reference 06_Metadata/Plans"

case_personal_scaffold() {
  local t d
  t=$(new_t)
  sh_ init "$t/v" --purpose personal || return 1
  for d in $SCAFFOLD; do [ -d "$t/v/$d" ] || return 1; done
  grep -qx 'Purpose: personal' "$t/v/README.md" || return 1
  grep -qxF '.obsidian/workspace*.json' "$t/v/.gitignore" || return 1
  grep -qxF '.trash/' "$t/v/.gitignore" || return 1
}

case_group_scaffold() {
  local t d
  t=$(new_t)
  sh_ init "$t/v" --purpose group || return 1
  for d in $SCAFFOLD; do [ -d "$t/v/$d" ] || return 1; done
  [ -f "$t/v/CONTRIBUTING.md" ] || return 1
  grep -qx 'Purpose: group' "$t/v/README.md" || return 1
}

case_test_scaffold() {
  local t
  t=$(new_t)
  sh_ init "$t/v" --purpose test || return 1
  [ -d "$t/v/00_Inbox" ] && [ -d "$t/v/01_Zettelkasten" ] && [ -d "$t/v/05_Attachments" ] || return 1
  [ ! -e "$t/v/02_Projects" ] || return 1
  [ -f "$t/v/.shmulsidian-test-vault" ] || return 1
  grep -qx 'Purpose: test' "$t/v/README.md" || return 1
}

case_purpose_required() {
  local t rc
  t=$(new_t)
  sh_ init "$t/v"
  rc=$?
  [ "$rc" -eq 2 ] && [ ! -e "$t/v" ] || return 1
  sh_ init "$t/v" --purpose bogus
  rc=$?
  [ "$rc" -eq 2 ] && [ ! -e "$t/v" ] || return 1
  mkdir "$t/e"
  local h
  h=$(tree_hash "$t/e")
  sh_ init "$t/e" --force-into-empty
  rc=$?
  [ "$rc" -eq 2 ] && [ "$(tree_hash "$t/e")" = "$h" ] || return 1
}

case_nonempty_refused() {
  local t h rc
  t=$(new_t)
  mkdir "$t/v"
  write_note "$t/v" "a.md" "x"
  h=$(tree_hash "$t/v")
  sh_ init "$t/v" --purpose personal
  rc=$?
  [ "$rc" -eq 1 ] && [ "$(tree_hash "$t/v")" = "$h" ] || return 1
}

case_force_nonempty_refused() {
  local t h rc
  t=$(new_t)
  mkdir "$t/v"
  write_note "$t/v" "a.md" "x"
  h=$(tree_hash "$t/v")
  sh_ init "$t/v" --purpose personal --force-into-empty
  rc=$?
  [ "$rc" -eq 1 ] && [ "$(tree_hash "$t/v")" = "$h" ] || return 1
}

case_empty_dir_rules() {
  local t rc
  t=$(new_t)
  mkdir "$t/v"
  sh_ init "$t/v" --purpose personal
  rc=$?
  [ "$rc" -eq 1 ] && [ -z "$(ls -A "$t/v")" ] || return 1
  sh_ init "$t/v" --purpose personal --force-into-empty || return 1
  [ -f "$t/v/README.md" ] || return 1
  sh_ init "$t/new/deep" --purpose personal || return 1
  [ -f "$t/new/deep/README.md" ] || return 1
}

case_git_flag() {
  local t
  t=$(new_t)
  sh_ init "$t/g" --purpose personal --git || return 1
  [ -d "$t/g/.git" ] || return 1
  ! git -C "$t/g" rev-parse --verify HEAD || return 1
  sh_ init "$t/n" --purpose personal || return 1
  [ ! -e "$t/n/.git" ] || return 1
}

case_git_no_commit() {
  local t
  t=$(new_t)
  sh_ init "$t/g" --purpose group --git || return 1
  [ "$(git -C "$t/g" rev-list --all --count)" = 0 ] || return 1
  [ -z "$(git -C "$t/g" --no-optional-locks ls-files)" ] || return 1
}

case_deterministic() {
  local t
  t=$(new_t)
  sh_ init "$t/a" --purpose personal || return 1
  sh_ init "$t/b" --purpose personal || return 1
  [ "$(tree_hash "$t/a")" = "$(tree_hash "$t/b")" ] || return 1
}

case_no_escape() {
  local t h
  t=$(new_t)
  mkdir -p "$t/decoy" "$t/w"
  write_note "$t/decoy" "x.md" "decoy"
  h=$(tree_hash "$t/decoy")
  sh_ init "$t/w/../w/v" --purpose personal --git || return 1
  [ "$(tree_hash "$t/decoy")" = "$h" ] || return 1
  [ "$(ls -A "$t/w")" = v ] || return 1
  [ "$(find "$t" -mindepth 1 -maxdepth 1 -printf "%f\n" | LC_ALL=C sort | tr "\n" " ")" = "decoy w " ] || return 1
}

case_guard_helper() {
  local rh
  rh=$(getent passwd "$(id -un)" | cut -d: -f6)
  ! assert_not_live "$rh/shmul""sidian" || return 1
  ! assert_not_live "$rh/shmul""sidian/02_Projects" || return 1
  assert_not_live "$(mktemp -d "$T/g.XXXXXX")" || return 1
}

run_cases
