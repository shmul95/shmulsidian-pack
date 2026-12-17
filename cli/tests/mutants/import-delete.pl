# test: import_core.sh
# expect: case_apply_no_deletion
s/(  done\n)(\n  local nn=0)/$1  if [ "\$apply" -eq 1 ]; then rm -f -- "\$DST\/00_Inbox\/keep.md"; fi\n$2/;
