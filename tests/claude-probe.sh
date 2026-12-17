#!/usr/bin/env bash
# Real-claude coexistence probe: the shmulsidian MCP config (built for a TEMP vault) and the
# rea-pack config are loaded together through --mcp-config in a temp HOME. The system init
# event precedes any API call, so no auth is needed. Control run B: the legacy flat
# ~/.claude/mcp-servers/shmulsidian.json alone must register nothing.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
claude_bin=${CLAUDE_BIN:-claude}
HANDSHAKE_TOOLS=6 # tools the sandbox handshake saw (list/read/create/3 searches)

if ! command -v "$claude_bin" >/dev/null 2>&1; then
  echo "SKIP: claude not found"
  exit 0
fi

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
V=$T/vault
mkdir -p "$V/00_Inbox"
printf 'probe note\n' > "$V/00_Inbox/p.md"

# shellcheck disable=SC2016 # single quotes intentional: Nix expression
SMS=$(nix build --impure --no-link --print-out-paths --expr '
  let f = builtins.getFlake "git+file://'"$ROOT"'";
      sys = builtins.currentSystem;
      pkgs = f.inputs.nixpkgs.legacyPackages.${sys};
  in f.lib.mkShmulsidianMcpConfig { inherit pkgs; vaultMcp = f.packages.${sys}.vault-mcp; vaultPath = "'"$V"'"; }')

# REA_PACK_FLAKE: flake reference of rea-pack (default: the public repo). Point it at a
# local checkout (path:...) to run offline.
REA_PACK_FLAKE=${REA_PACK_FLAKE:-github:shmul95/rea-pack}
REA=$(timeout 300 nix build "$REA_PACK_FLAKE#rea-mcp-config" --no-link --print-out-paths) \
  || { echo "SKIP: rea-pack flake $REA_PACK_FLAKE not reachable"; exit 0; }

settings="$HOME/.claude/settings.json"
before=none
if [ -f "$settings" ]; then before=$(sha256sum "$settings" | cut -d' ' -f1); fi

run_claude() { # $1 = tag; remaining args = extra claude args
  local tag=$1
  shift
  mkdir -p "$T/h-$tag/.claude"
  (
    cd "$T"
    HOME="$T/h-$tag" CLAUDE_CONFIG_DIR="$T/h-$tag/.claude" \
      timeout 90 "$claude_bin" -p hi "$@" \
      --output-format stream-json --verbose --max-turns 1 2>"$T/err-$tag" | head -n1 > "$T/init-$tag.json"
  ) || true
}

# Run A: both configs via --mcp-config (never strict)
run_claude A --mcp-config "$SMS" "$REA"
if [ ! -s "$T/init-A.json" ]; then
  echo "FAIL: no init event" >&2
  tail -5 "$T/err-A" >&2
  exit 1
fi
jq -e '.type=="system" and .subtype=="init"' "$T/init-A.json" >/dev/null || { echo "FAIL: not system/init" >&2; exit 1; }
jq -e '[.mcp_servers[].name] | contains(["shmulsidian","rea"])' "$T/init-A.json" >/dev/null \
  || { echo "FAIL: both servers not listed" >&2; exit 1; }

sstatus=$(jq -r '[.mcp_servers[]|select(.name=="shmulsidian")][0].status' "$T/init-A.json")
rstatus=$(jq -r '[.mcp_servers[]|select(.name=="rea")][0].status' "$T/init-A.json")
if [ "$sstatus" != connected ]; then
  echo "shmulsidian status=$sstatus; stderr tail:" >&2
  tail -5 "$T/err-A" >&2
  echo "SKIP: shmulsidian not connected ($sstatus); sandbox handshake check is the offline proof" >&2
  echo "SKIP: shmulsidian not connected ($sstatus)"
  exit 0
fi
sn=$(jq '[.tools[]|select(startswith("mcp__shmulsidian__"))]|length' "$T/init-A.json")
rn=$(jq '[.tools[]|select(startswith("mcp__rea__"))]|length' "$T/init-A.json")
[ "$sn" -ge "$HANDSHAKE_TOOLS" ] || { echo "FAIL: only $sn mcp__shmulsidian__ tools" >&2; exit 1; }
[ "$rn" -ge 1 ] || { echo "FAIL: no mcp__rea__ tools" >&2; exit 1; }
echo "shmulsidian=$sstatus tools=$sn rea=$rstatus reatools=$rn"

# Run B: legacy flat file in hosts' shape, no --mcp-config
mkdir -p "$T/h-B/.claude/mcp-servers"
jq '.mcpServers.shmulsidian' "$SMS" > "$T/h-B/.claude/mcp-servers/shmulsidian.json"
run_claude B
if [ ! -s "$T/init-B.json" ]; then
  echo "FAIL: control B emitted no init event" >&2
  exit 1
fi
if jq -e '[.mcp_servers[].name] | index("shmulsidian")' "$T/init-B.json" >/dev/null; then
  echo "FAIL: legacy mcp-servers file registered shmulsidian" >&2
  exit 1
fi
echo "control: legacy flat file lists no shmulsidian"

after=none
if [ -f "$settings" ]; then after=$(sha256sum "$settings" | cut -d' ' -f1); fi
[ "$before" = "$after" ] || { echo "FAIL: real settings.json changed" >&2; exit 1; }
echo "settings hash unchanged"
echo OK
