# MCP registration paths (Claude Code)

Measured 2026-12-17 on claude 2.1.337 with `tests/claude-paths-probe.sh`
(temp HOME + `CLAUDE_CONFIG_DIR`, init event `mcp_servers`; the real
`~/.claude` is only hashed before/after, never written).

## Documented locations

Source: https://code.claude.com/docs/en/mcp (re-fetched 2026-12-17; no change
relevant to this list).

| Scope | Location |
|-------|----------|
| local | `~/.claude.json`, `projects[<path>].mcpServers` |
| project | `.mcp.json` at the project root (needs per-project approval) |
| user | `~/.claude.json`, top-level `mcpServers` |
| managed | `managed-mcp.json` / `managedMcpServers` |
| plugin | `.mcp.json` at the plugin root or inline in `plugin.json` |
| per-run | `--mcp-config <file>` (optionally `--strict-mcp-config`) |

`~/.claude/mcp-servers/` is NOT documented anywhere.

## Probe results

| Case | Setup | Listed in init `mcp_servers` | Verdict |
|------|-------|------------------------------|---------|
| A | `~/.claude/mcp-servers/flat.json`, flat `{name,command,args,env}` (hosts shape) | no | INERT |
| B | `~/.claude/mcp-servers/wrapped.json`, `{mcpServers:{...}}` | no | INERT |
| C | `--mcp-config c.json` | yes | ACTIVE |
| D | project `.mcp.json` | yes | ACTIVE |
| E | project `.mcp.json` plus `--strict-mcp-config --mcp-config c.json` | only the `--mcp-config` server; `.mcp.json` server dropped | strict drops project scope |
| F | `claude mcp add --scope user` | yes; written to `$CLAUDE_CONFIG_DIR/.claude.json`, not `$HOME/.claude.json` | ACTIVE |

Servers pointing at `/bin/true` report `failed`; that is enough, only the
name appearing proves the file was loaded.

## Finding

the hosts Home Manager module for shmulsidian writes `~/.claude/mcp-servers/shmulsidian.json`
in the flat shape. On claude 2.1.337 that path is inert (cases A and B): the
server never registers. Consumers must pass
`--mcp-config <programs.shmulsidian.mcpConfigFile>` (added in plan 02) or run
`claude mcp add --scope user`. Launchers must not pass `--strict-mcp-config`
(case E), or other registered servers disappear.

The pack never writes `~/.claude.json`: it holds unrelated state (per-project
toggles, history). It does not use `.mcp.json` either: that is project-scoped,
per repo, and needs per-project approval.

Re-run: `bash tests/claude-paths-probe.sh` (prints `OK`; `PROBE_NEGATIVE=1`
must exit 1, proving the inert assertion bites).
