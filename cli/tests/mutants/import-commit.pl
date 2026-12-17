# test: import_safety.sh
# expect: case_apply_no_commit_no_stage
s/(  done\n)(\n  local nn=0)/$1  if [ "\$apply" -eq 1 ] \&\& [ -d "\$DST\/.git" ]; then\n    git -C "\$DST" add -A\n    git -C "\$DST" commit -qm x\n    git -C "\$DST" stash\n  fi\n$2/;
