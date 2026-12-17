# test: import_safety.sh
# expect: case_nested_refused
s/  case "\$SRC\/" in "\$DST"\/\*\) die [^\n]*\n//;
s/  case "\$DST\/" in "\$SRC"\/\*\) die [^\n]*\n//;
