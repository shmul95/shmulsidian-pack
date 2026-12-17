# test: init.sh
# expect: case_force_nonempty_refused
s/(if \[ -n "\$\(find "\$dir" -mindepth 1 -print -quit\)" \])(; then)/$1 && [ "\$force" -ne 1 ]$2/;
