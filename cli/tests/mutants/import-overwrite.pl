# test: import_core.sh
# expect: case_apply_preexisting_hash_unchanged
s/(plan_add note conflict "\$r" )"\$cand"/$1"\$r"/;
s/  if \[ -e "\$d" \] \|\| \[ -L "\$d" \]; then\n    die "import: invariant violated[^\n]*\n  fi\n//;
s/cp --no-clobber --preserve/cp -f --preserve/;
