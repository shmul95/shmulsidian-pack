# test: import_core.sh
# expect: case_apply_no_deletion
s/(new \| conflict\) safe_copy [^\n]*\n      esac\n    done\n)/$1    rm -f -- "\$DST\/00_Inbox\/keep.md"\n/;
