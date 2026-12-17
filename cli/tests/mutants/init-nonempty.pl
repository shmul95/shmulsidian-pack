# test: init.sh
# expect: case_nonempty_refused
s/die "init: refusing non-empty directory: \$dir"/force=1/;
