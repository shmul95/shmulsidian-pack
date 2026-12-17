# shellcheck shell=bash
# import link rewriting cases (SHC-05, SHC-07).
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=cli/tests/_fixture.sh
. "$HERE/_fixture.sh"

sh_() { $SHMULSIDIAN_BIN "$@"; }

# mk_lfix: S (src named srcv), D (dst), B (their parent) in a fresh temp dir.
mk_lfix() {
  B=$(mktemp -d "$T/l.XXXXXX")
  S=$B/srcv
  D=$B/dstv
  mk_vault "$S"
  mk_vault "$D"
  cat >"$S/n.md" <<'NOTE'
# Title
wiki [[clash]]
alias [[clash|alias]]
heading [[clash#H]]
embed ![[img.png]]
md [p](assets/pic%20x.png)
ghost [[ghost]]
web [web](https://example.invalid/x)
```
fenced [[clash]]
```
inline `[[clash]]` code
done
NOTE
  write_note "$S" clash.md 'src-clash'
  write_note "$S" img.png 'IMG'
  write_note "$S" 'assets/pic x.png' 'PIC'
  write_note "$D" clash.md 'dst-clash'
}

counts() { printf '%s\n' "$1" | grep -E '^(new|identical|conflict|attachments [a-z]+|links rewritten|unresolved links|skipped):'; }

case_links_rewritten() {
  local out exp
  mk_lfix
  out=$(sh_ import "$S" "$D" --apply) || return 1
  exp=$(
    cat <<'NOTE'
# Title
wiki [[clash (imported-srcv)]]
alias [[clash (imported-srcv)|alias]]
heading [[clash (imported-srcv)#H]]
embed ![[img.png]]
md [p](05_Attachments/pic%20x.png)
ghost [[ghost]]
web [web](https://example.invalid/x)
```
fenced [[clash]]
```
inline `[[clash]]` code
done
NOTE
  )
  [ "$(cat "$D/n.md")" = "$exp" ] || return 1
  [ "$(diff "$S/n.md" "$D/n.md" | grep -c '^<')" = 4 ] || return 1
  line_ "$out" 'links rewritten: 4' || return 1
  [ -f "$D/05_Attachments/pic x.png" ] || return 1
  [ "$(cat "$D/clash.md")" = dst-clash ] || return 1
}

line_() { printf '%s\n' "$1" | grep -qxF -- "$2"; }

case_attach_conflict_link() {
  local h before
  mk_lfix
  write_note "$D" 05_Attachments/img.png 'OTHER'
  before=$(file_sha "$D/05_Attachments/img.png")
  h=$(printf 'IMG' | sha256sum | cut -c1-8)
  sh_ import "$S" "$D" --apply >/dev/null || return 1
  [ "$before" = "$(file_sha "$D/05_Attachments/img.png")" ] || return 1
  [ "$(cat "$D/05_Attachments/img-$h.png")" = IMG ] || return 1
  grep -qxF "embed ![[img-$h.png]]" "$D/n.md" || return 1
}

case_attach_dedup_link() {
  local out
  mk_lfix
  write_note "$S" other/copy.png 'IMG'
  write_note "$S" m.md 'see ![[copy.png]] and ![[img.png]]'
  write_note "$D" 05_Attachments/exist.png 'IMG'
  out=$(sh_ import "$S" "$D" --apply) || return 1
  line_ "$out" 'attachments identical: 2' || return 1
  grep -qxF 'see ![[exist.png]] and ![[exist.png]]' "$D/m.md" || return 1
  [ -z "$(find "$D" -name copy.png -o -name "img*.png")" ] || return 1
}

case_attachments_dir_flag() {
  mk_lfix
  sh_ import "$S" "$D" --apply --attachments media >/dev/null || return 1
  [ -f "$D/media/pic x.png" ] || return 1
  [ -f "$D/media/img.png" ] || return 1
  grep -qxF 'md [p](media/pic%20x.png)' "$D/n.md" || return 1
}

case_nolinks_byte_identical() {
  mk_lfix
  write_note "$S" plain.md $'no links here\nonly text [not a link] (nor this)\n'
  touch -d '2020-01-02 03:04:05' "$S/plain.md"
  sh_ import "$S" "$D" --apply >/dev/null || return 1
  cmp -s "$S/plain.md" "$D/plain.md" || return 1
  [ "$(stat -c %Y "$S/plain.md")" = "$(stat -c %Y "$D/plain.md")" ] || return 1
}

case_dryrun_counts_equal() {
  local o1 o2 h0
  mk_lfix
  h0=$(tree_hash "$D")
  o1=$(sh_ import "$S" "$D") || return 1
  [ "$h0" = "$(tree_hash "$D")" ] || return 1
  line_ "$o1" 'links rewritten: 4' || return 1
  line_ "$o1" 'unresolved links: 1' || return 1
  o2=$(sh_ import "$S" "$D" --apply) || return 1
  [ "$(counts "$o1")" = "$(counts "$o2")" ] || return 1
}

case_unresolved_reported() {
  local out
  mk_lfix
  out=$(sh_ import "$S" "$D") || return 1
  line_ "$out" '  unresolved n.md: ghost' || return 1
}

case_hostile_targets() {
  local out dh
  mk_lfix
  mkdir -p "$B/decoy"
  write_note "$B/decoy" secret.md 'SECRET'
  dh=$(tree_hash "$B/decoy")
  write_note "$S" h.md $'[[../../etc/passwd]]\n[x](/etc/passwd)\n[[../decoy/secret]]\n[y](../decoy/secret.md)\n[z](%2e%2e/decoy/secret.md)\n'
  out=$(sh_ import "$S" "$D" --apply) || return 1
  [ "$(cat "$D/h.md")" = "$(cat "$S/h.md")" ] || return 1
  cmp -s "$S/h.md" "$D/h.md" || return 1
  line_ "$out" '  unresolved h.md: ../../etc/passwd' || return 1
  line_ "$out" '  unresolved h.md: /etc/passwd' || return 1
  line_ "$out" '  unresolved h.md: ../decoy/secret.md' || return 1
  [ "$dh" = "$(tree_hash "$B/decoy")" ] || return 1
  [ -z "$(find "$D" -name 'secret*')" ] || return 1
}

case_long_line_timeout() {
  local rc=0
  mk_lfix
  perl -e 'print "[[" x 50000, "[" x 50000, "\n"; print "[[a#" x 25000, "\n"; print "[x](" x 25000, "\n"; print "`" x 3, "[[" x 40000, "\n"' >"$S/long.md"
  timeout 20 bash -euo pipefail "$SHMULSIDIAN_SH" import "$S" "$D" --apply >/dev/null || rc=$?
  [ "$rc" -eq 0 ] || return 1
  cmp -s "$S/long.md" "$D/long.md" || return 1
}

case_rewrite_single_write_path() {
  local fb
  mk_lfix
  mkdir -p "$B/tmpbase"
  TMPDIR=$B/tmpbase sh_ import "$S" "$D" --apply >/dev/null || return 1
  # CLI temp dir is created outside src/dst and cleaned by the exit trap
  [ -z "$(ls -A "$B/tmpbase")" ] || return 1
  fb=$(cd "$D" && find . -type f | LC_ALL=C sort | tr '\n' ' ')
  [ "$fb" = "./05_Attachments/img.png ./05_Attachments/pic x.png ./clash (imported-srcv).md ./clash.md ./n.md " ] || return 1
  [ "$(cd "$S" && find . -type f | wc -l)" -eq 4 ] || return 1
  grep -q 'imported-srcv' "$D/n.md" || return 1
}

run_cases
