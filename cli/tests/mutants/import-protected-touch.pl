# test: import_safety.sh
# expect: case_protected_paths_untouched
s/\\\( -name \.obsidian -o -name \.git -o -name \.trash \\\) -prune -o //;
