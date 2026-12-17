# test: import_core.sh
# expect: case_dryrun_hashes_unchanged
s/if \[ "\$apply" -eq 1 \]; then (safe_copy|\n          if \[ "\$n")/if true; then $1/g;
