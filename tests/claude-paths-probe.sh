#!/usr/bin/env bash
# Probe which Claude Code MCP registration paths are ACTIVE vs INERT.
# Everything runs in a temp HOME; the real home is only read (hash before/after).
# PROBE_NEGATIVE=1 flips the case-A expectation so the script must exit 1.
set -euo pipefail

CLAUDE_BIN=${CLAUDE_BIN:-claude}
if ! command -v "$CLAUDE_BIN" >/dev/null 2>&1; then
  echo "SKIP: claude not found"
  exit 0
fi
command -v jq >/dev/null 2>&1 || { echo "SKIP: jq not found"; exit 0; }

real_fingerprint() {
  {
    sha256sum "$HOME/.claude/settings.json" 2>/dev/null || echo "no-settings"
    find "$HOME/.claude/mcp-servers" -maxdepth 1 -printf "%f\n" 2>/dev/null | sort | sha256sum
  }
}
before=$(real_fingerprint)

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/h/.claude/mcp-servers" "$T/proj"

env_run() {
  HOME="$T/h" CLAUDE_CONFIG_DIR="$T/h/.claude" "$@"
}

# Prints the JSON array of server names from the init event.
run() {
  local out
  out=$( (cd "$T/proj" && env_run timeout 60 "$CLAUDE_BIN" -p hi \
    --output-format stream-json --verbose --max-turns 1 "$@" 2>/dev/null \
    | head -n1 | jq -c '[.mcp_servers[].name]') || true)
  if [ -z "$out" ]; then
    echo "FAIL: no init event captured for args: $*" >&2
    exit 1
  fi
  echo "$out"
}

fail=0
row() { # case names name : ACTIVE iff name is listed
  local c=$1 names=$2 name=$3 verdict
  if jq -e --arg n "$name" 'index($n) != null' <<<"$names" >/dev/null; then verdict=ACTIVE; else verdict=INERT; fi
  printf '%s\t%s\t%s\n' "$c" "$names" "$verdict"
  printf '%s' "$verdict" >"$T/last"
}

expect() { # expected verdict
  if [ "$(cat "$T/last")" != "$1" ]; then
    echo "MISMATCH: expected $1" >&2
    fail=1
  fi
}

srv='{"command":"/bin/true","args":[],"env":{"PERSONAL_VAULT_PATH":"/x"}}'

# A: flat, as hosts writes it
printf '{"name":"flat","command":"/bin/true","args":[],"env":{"PERSONAL_VAULT_PATH":"/x"}}' >"$T/h/.claude/mcp-servers/flat.json"
row A "$(run)" flat
if [ "${PROBE_NEGATIVE:-0}" = 1 ]; then expect ACTIVE; else expect INERT; fi

# B: wrapped shape
printf '{"mcpServers":{"wrapped":%s}}' "$srv" >"$T/h/.claude/mcp-servers/wrapped.json"
row B "$(run)" wrapped
expect INERT
rm -f "$T/h/.claude/mcp-servers/"*.json

# C: --mcp-config
printf '{"mcpServers":{"viaflag":%s}}' "$srv" >"$T/c.json"
row C "$(run --mcp-config "$T/c.json")" viaflag
expect ACTIVE

# D: project .mcp.json
printf '{"mcpServers":{"viaproj":%s}}' "$srv" >"$T/proj/.mcp.json"
row D "$(run)" viaproj
expect ACTIVE

# E: strict drops project .mcp.json
names=$(run --strict-mcp-config --mcp-config "$T/c.json")
row E "$names" viaproj
expect INERT
jq -e 'index("viaflag") != null' <<<"$names" >/dev/null || { echo "MISMATCH: E lacks viaflag" >&2; fail=1; }
rm -f "$T/proj/.mcp.json"

# F: claude mcp add --scope user
(cd "$T/proj" && env_run timeout 60 "$CLAUDE_BIN" mcp add --scope user viauser /bin/true >/dev/null 2>&1) || true
[ -f "$T/h/.claude/.claude.json" ] || { echo "MISMATCH: F did not write CLAUDE_CONFIG_DIR/.claude.json" >&2; fail=1; }
[ ! -e "$T/h/.claude.json" ] || { echo "MISMATCH: F wrote HOME/.claude.json" >&2; fail=1; }
row F "$(run)" viauser
expect ACTIVE

after=$(real_fingerprint)
if [ "$before" != "$after" ]; then
  echo "FAIL: real ~/.claude changed" >&2
  exit 1
fi

if [ "$fail" -ne 0 ]; then
  echo "FAIL"
  exit 1
fi
echo OK
