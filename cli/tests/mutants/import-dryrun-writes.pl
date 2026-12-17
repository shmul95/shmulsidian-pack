# test: import_core.sh
# expect: case_dryrun_hashes_unchanged
s/if \[ "\$apply" -eq 1 \]; then\n    local i/if true; then\n    local i/;
