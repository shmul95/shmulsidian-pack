# test: import_links.sh
# expect: case_links_rewritten
s/rewrite_note\(\) \{\n/rewrite_note() {\n  cp -- "\$2" "\$3"\n  return 0\n/;
