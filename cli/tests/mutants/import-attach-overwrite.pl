# test: import_core.sh
# expect: case_apply_preexisting_hash_unchanged
s/land=\$ATTDIR\/\$\{stem\}-\$\{h:0:8\}\$\{ext\}/land=\$ATTDIR\/\$base/;
s/  \[ -z "\$cur" \] \|\| die "import: attachment name invariant[^\n]*\n//;
s/  if \[ -e "\$d" \] \|\| \[ -L "\$d" \]; then\n    die "import: invariant violated[^\n]*\n  fi\n//;
s/cp --no-clobber --preserve/cp -f --preserve/;
