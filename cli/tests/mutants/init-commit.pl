# test: init.sh
# expect: case_git_no_commit
s/(    git init -q "\$dir"\n)/$1    git -C "\$dir" commit --allow-empty -qm x\n/;
