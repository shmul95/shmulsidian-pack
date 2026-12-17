# shellcheck shell=bash
# import cases: classification, dry-run, apply, idempotency, never-overwrite.
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=cli/tests/_fixture.sh
. "$HERE/_fixture.sh"

sh_() { $SHMULSIDIAN_BIN "$@"; }

# mk_fix: sets S (src named srcv) and D (dst) in a fresh temp dir.
mk_fix() {
  local b
  b=$(mktemp -d "$T/i.XXXXXX")
  S=$b/srcv
  D=$b/dstv
  mk_vault "$S"
  mk_vault "$D"
  write_note "$S" a.md 'A'
  write_note "$S" sub/b.md 'B'
  write_note "$S" same.md 'same'
  write_note "$S" clash.md 'src-clash'
  write_note "$S" files/doc.pdf 'PDFBYTES'
  write_note "$S" page/x.html '<html>'
  write_note "$S" img/pic.png 'PNGBYTES'
  write_note "$S" .obsidian/app.json '{}'
  write_note "$S" .git/HEAD 'ref'
  write_note "$S" .trash/x.md 'trash'
  write_note "$S" $'bad\nname.md' 'nl'
  ln -s a.md "$S/link.md"
  write_note "$D" same.md 'same'
  write_note "$D" clash.md 'dst-clash'
  write_note "$D" 00_Inbox/keep.md 'keep'
}

# manifest DIR: "sha  relpath" per regular file, NUL-safe enough for fixtures.
manifest() { (cd "$1" && find . -type f -print0 | LC_ALL=C sort -z | xargs -0 -r sha256sum); }

line() { printf '%s\n' "$1" | grep -qxF -- "$2"; }

case_dryrun_report_counts() {
  local out
  mk_fix
  out=$(sh_ import "$S" "$D") || return 1
  line "$out" 'mode: dry-run' || return 1
  line "$out" 'new: 2' || return 1
  line "$out" 'identical: 1' || return 1
  line "$out" 'conflict: 1' || return 1
  line "$out" 'attachments new: 3' || return 1
  line "$out" 'attachments identical: 0' || return 1
  line "$out" 'attachments conflict: 0' || return 1
  line "$out" 'links rewritten: 0' || return 1
  line "$out" 'unresolved links: 0' || return 1
  line "$out" 'skipped: 2' || return 1
  line "$out" '  new a.md' || return 1
  line "$out" '  new sub/b.md' || return 1
  line "$out" '  conflict clash.md -> clash (imported-srcv).md' || return 1
  line "$out" '  attachment new files/doc.pdf -> 05_Attachments/doc.pdf' || return 1
  line "$out" '  skipped link.md: symlink' || return 1
  printf '%s\n' "$out" | grep -q '^  skipped bad.name.md: unsupported character$' || return 1
}

case_dryrun_hashes_unchanged() {
  local s0 d0
  mk_fix
  s0=$(tree_hash "$S")
  d0=$(tree_hash "$D")
  sh_ import "$S" "$D" >/dev/null || return 1
  [ "$s0" = "$(tree_hash "$S")" ] || return 1
  [ "$d0" = "$(tree_hash "$D")" ] || return 1
}

case_merge_alias() {
  local a b
  mk_fix
  a=$(sh_ import "$S" "$D") || return 1
  b=$(sh_ merge "$S" "$D") || return 1
  [ "$a" = "$b" ] || return 1
}

case_attach_classification() {
  local out
  mk_fix
  write_note "$D" 05_Attachments/Organized/doc.pdf 'PDFBYTES'
  write_note "$D" 05_Attachments/pic.png 'DIFFERENT'
  out=$(sh_ import "$S" "$D") || return 1
  line "$out" 'attachments identical: 1' || return 1
  line "$out" 'attachments conflict: 1' || return 1
  line "$out" 'attachments new: 1' || return 1
  line "$out" '  attachment identical files/doc.pdf -> 05_Attachments/Organized/doc.pdf' || return 1
  printf '%s\n' "$out" | grep -qE '^  attachment conflict img/pic.png -> 05_Attachments/pic-[0-9a-f]{8}\.png$' || return 1
  out=$(sh_ import "$S" "$D" --attachments media) || return 1
  line "$out" '  attachment new files/doc.pdf -> media/doc.pdf' || return 1
}

case_report_file() {
  local out d0 o
  mk_fix
  o=$(mktemp -d "$T/o.XXXXXX")
  out=$(sh_ import "$S" "$D" --report "$o/r.txt") || return 1
  [ "$out" = "$(cat "$o/r.txt")" ] || return 1
  d0=$(tree_hash "$D")
  if sh_ import "$S" "$D" --report "$D/r.txt" >/dev/null 2>&1; then return 1; fi
  if sh_ import "$S" "$D" --report "$S/r.txt" >/dev/null 2>&1; then return 1; fi
  if sh_ import "$S" "$D" --report "$o/r.txt" >/dev/null 2>&1; then return 1; fi
  [ "$d0" = "$(tree_hash "$D")" ] || return 1
}

case_usage_errors() {
  local rc
  mk_fix
  sh_ import --bogus "$S" "$D" >/dev/null 2>&1 && return 1
  sh_ import --bogus "$S" "$D" >/dev/null 2>&1 || rc=$?
  [ "$rc" -eq 2 ] || return 1
  rc=0
  sh_ import "$S/nope" "$D" >/dev/null 2>&1 || rc=$?
  [ "$rc" -eq 1 ] || return 1
  rc=0
  sh_ import "$S" "$D/nope" >/dev/null 2>&1 || rc=$?
  [ "$rc" -eq 1 ] || return 1
  rc=0
  sh_ import "$S" "$S/files" >/dev/null 2>&1 || rc=$?
  [ "$rc" -eq 1 ] || return 1
}

case_apply_new_and_conflict() {
  local m
  mk_fix
  m=$(stat -c %Y "$D/same.md")
  sh_ import "$S" "$D" --apply >/dev/null || return 1
  cmp -s "$S/a.md" "$D/a.md" || return 1
  cmp -s "$S/sub/b.md" "$D/sub/b.md" || return 1
  [ "$(cat "$D/clash.md")" = dst-clash ] || return 1
  [ "$(cat "$D/clash (imported-srcv).md")" = src-clash ] || return 1
  [ "$(stat -c %Y "$D/same.md")" = "$m" ] || return 1
  [ ! -e "$D/.obsidian" ] && [ ! -e "$D/.git" ] && [ ! -e "$D/.trash" ] || return 1
}

case_apply_attachments_all() {
  local f
  mk_fix
  write_note "$D" 05_Attachments/Organized/doc.pdf 'PDFBYTES'
  write_note "$D" 05_Attachments/pic.png 'DIFFERENT'
  sh_ import "$S" "$D" --apply >/dev/null || return 1
  [ ! -e "$D/05_Attachments/doc.pdf" ] || return 1
  cmp -s "$S/page/x.html" "$D/05_Attachments/x.html" || return 1
  f=$(find "$D/05_Attachments" -maxdepth 1 -name 'pic-????????.png')
  [ -n "$f" ] && cmp -s "$S/img/pic.png" "$f" || return 1
  [ "$(cat "$D/05_Attachments/pic.png")" = DIFFERENT ] || return 1
  [ ! -e "$D/05_Attachments/files" ] || return 1
}

case_apply_preexisting_hash_unchanged() {
  local before
  mk_fix
  write_note "$D" 05_Attachments/pic.png 'DIFFERENT'
  before=$(manifest "$D")
  sh_ import "$S" "$D" --apply >/dev/null || return 1
  # every before line must still be present verbatim
  while IFS= read -r l; do
    manifest "$D" | grep -qxF -- "$l" || return 1
  done <<<"$before"
}

case_apply_no_deletion() {
  local p
  mk_fix
  write_note "$D" 05_Attachments/pic.png 'DIFFERENT'
  manifest "$D" | cut -d' ' -f3- >"$T/before.$$"
  sh_ import "$S" "$D" --apply >/dev/null || return 1
  while IFS= read -r p; do
    [ -f "$D/$p" ] || return 1
  done <"$T/before.$$"
}

case_src_unchanged() {
  local s0
  mk_fix
  s0=$(tree_hash "$S")
  sh_ import "$S" "$D" --apply >/dev/null || return 1
  [ "$s0" = "$(tree_hash "$S")" ] || return 1
}

case_apply_idempotent() {
  local d1 out
  mk_fix
  sh_ import "$S" "$D" --apply >/dev/null || return 1
  d1=$(tree_hash "$D")
  out=$(sh_ import "$S" "$D" --apply) || return 1
  line "$out" 'new: 0' || return 1
  line "$out" 'conflict: 0' || return 1
  line "$out" 'attachments new: 0' || return 1
  line "$out" 'attachments conflict: 0' || return 1
  [ "$d1" = "$(tree_hash "$D")" ] || return 1
}

case_candidate_collision() {
  local out
  mk_fix
  write_note "$D" "clash (imported-srcv).md" 'other'
  sh_ import "$S" "$D" --apply >/dev/null || return 1
  [ "$(cat "$D/clash (imported-srcv).md")" = other ] || return 1
  [ "$(cat "$D/clash (imported-srcv 2).md")" = src-clash ] || return 1
  out=$(sh_ import "$S" "$D" --apply) || return 1
  line "$out" 'conflict: 0' || return 1
}

case_symlink_dst_untouched() {
  local d0
  mk_fix
  write_note "$D" real.md 'real'
  write_note "$S" a.md 'A'
  ln -s real.md "$D/a.md"
  d0=$(tree_hash "$D")
  sh_ import "$S" "$D" --apply >/dev/null || return 1
  [ -L "$D/a.md" ] && [ "$(readlink "$D/a.md")" = real.md ] || return 1
  [ "$(cat "$D/real.md")" = real ] || return 1
  [ -n "$d0" ] || return 1
  # symlinked directory in dst must not be followed
  mk_fix
  mkdir -p "$T/outside.$$"
  ln -s "$T/outside.$$" "$D/sub"
  sh_ import "$S" "$D" --apply >/dev/null 2>&1 && return 1
  [ -z "$(find "$T/outside.$$" -mindepth 1 -print -quit)" ] || return 1
}

case_creates_subdirs() {
  mk_fix
  [ ! -e "$D/sub" ] || return 1
  sh_ import "$S" "$D" --apply >/dev/null || return 1
  [ -f "$D/sub/b.md" ] || return 1
}

# shellcheck disable=SC2016
case_special_names() {
  local out
  mk_fix
  write_note "$S" 'we ird/$x "q" it'"'"'s.md' 'w1'
  write_note "$S" '-dash.md' 'w2'
  write_note "$S" 'docs/my file $1.pdf' 'w3'
  sh_ import "$S" "$D" --apply >/dev/null || return 1
  [ "$(cat "$D"/'we ird/$x "q" it'"'"'s.md')" = w1 ] || return 1
  [ "$(cat "$D/-dash.md")" = w2 ] || return 1
  [ "$(cat "$D/05_Attachments/my file \$1.pdf")" = w3 ] || return 1
  out=$(sh_ import "$S" "$D") || return 1
  line "$out" 'skipped: 2' || return 1
  [ ! -e "$D/05_Attachments/name.md" ] || return 1
  [ ! -e "$T/dstv" ] || return 1
}

run_cases
