# shmulsidian-pack

Nix pack for working with an Obsidian vault from AI clients: a Python MCP
server over the vault, a handful of vault helper scripts, and a Home Manager
module that wires them up. The pack contains no vault content; the vault is a
separate directory that you point the module at.

License: MIT (see `LICENSE`).

## Outputs

| Output | What |
|--------|------|
| `packages.<system>.default` | wrapped helper scripts (`shmulsidian-firecrawl-scrape`, `-firecrawl-batch`, `-transcript-extract`, `-update-attachment-links`, `-fix-renamed-links`); x86_64-linux and aarch64-linux |
| `packages.<system>.vault-mcp` | the vault MCP server (`bin/shmulsidian-mcp`); x86_64-linux only, see aarch64 below |
| `packages.<system>.mcp-config` | store JSON `{ "mcpServers": { "shmulsidian": ... } }` for `claude --mcp-config`; x86_64-linux only |
| `homeManagerModules.default` | Home Manager module `programs.shmulsidian` |
| `homeModules.default` | alias of the above |
| `lib.shmulsidianMcpServers`, `lib.mkShmulsidianMcpConfig` | pure builders for the MCP config |

## Module options

```nix
programs.shmulsidian = {
  enable = true;
  vaultPath = "${config.home.homeDirectory}/shmulsidian"; # default
  # package      : the scripts package (default: packages.<system>.default)
  # mcpPackage   : the pinned MCP server, or null where unavailable (aarch64-linux)
  # mcpConfigFile: read-only store JSON for `claude --mcp-config`, null when mcpPackage is null
};
```

`enable = true` installs the scripts, the MCP server and `pnpm`, and creates
the PARA folder scaffold inside `vaultPath` at activation. It writes nothing
under `~/.claude` and never touches `~/.claude.json`.

Flake input:

```nix
inputs.shmulsidian-pack = {
  url = "github:shmul95/shmulsidian-pack";
  inputs.nixpkgs.follows = "nixpkgs";
};
# in your Home Manager modules:
#   imports = [ inputs.shmulsidian-pack.homeManagerModules.default ];
```

## Nix pack: vault clone vs flake-pinned MCP

Two different things carry the name "shmulsidian": the vault (your notes, a
directory such as an example `~/shmulsidian`, often a git clone) and this pack (code,
pinned in your flake lock). They update independently.

Pulling the vault does not update the MCP server: the server binary comes from this pack's flake
input, and only a lock update changes it:

```sh
nix flake update shmulsidian-pack
```

then rebuild your Home Manager / NixOS configuration. Conversely, updating the
pack never changes your notes.

### Registering the MCP server

Pass the generated config to Claude Code per run:

```sh
claude --mcp-config "${config.programs.shmulsidian.mcpConfigFile}"
```

Do not add `--strict-mcp-config`: it drops every MCP server registered
elsewhere (project `.mcp.json`, user scope). Repeat the flag to load several
configs.

Claude Code does not read `~/.claude/mcp-servers/*.json`: a file there is
inert, the server never registers (measured, see `docs/mcp-registration.md`
and `tests/claude-paths-probe.sh`). The module therefore does not write it,
and does not write `~/.claude.json` either, which holds unrelated state.

### With shmulcode

Add the config through the launcher's extra arguments, for example:

```nix
programs.shmulcode.extraArgs = [
  "--mcp-config" "${config.programs.shmulsidian.mcpConfigFile}"
];
```

There is deliberately no `programs.shmulcode.shmulsidian` option: shmulcode
stays independent of this pack, and the config file is just a store path.
`tests/compose` proves that `programs.shmulsidian.{enable,vaultPath}` behave
identically beside the shmulcode, djinn.nvim and hermes-shmulsidian modules.

### hermes-shmulsidian

`hermes-shmulsidian` is a different pack (the Hermes memory plugin) with its
own `programs.hermes-shmulsidian` options. It shares no option with this
module and neither changes the other's defaults; it is not part of this repo.

### aarch64-linux

The MCP server depends on python `fastembed`, which nixpkgs marks
`badPlatforms = [ "aarch64-linux" ]`. So on aarch64-linux the pack exposes
only `packages.default`; `vault-mcp` and `mcp-config` are absent, and in the
module `mcpPackage` and `mcpConfigFile` are `null`. `enable = true` still
evaluates there (scripts and scaffold). To re-enable the MCP server on
aarch64, set `programs.shmulsidian.mcpPackage` to an aarch64-capable build of
your own (the config file is then derived from it), or extend `mcpSystems` in
`flake.nix` once fastembed builds there.

## Checks

```sh
nix flake check --all-systems     # aarch64 checks are pure evaluation
bash tests/claude-paths-probe.sh  # registration-path probe (temp HOME), prints OK
bash tests/claude-probe.sh        # real claude coexistence probe, prints OK
bash tests/compose/run.sh x86_64-linux   # composition sub-flake
bash tests/privacy-scan.sh        # no personal data in tracked files
```

## shmulsidian CLI

The pack ships a `shmulsidian` command (included in `packages.<system>.default`
and installed by `programs.shmulsidian.enable`). Full reference: `docs/cli.md`.

```sh
shmulsidian init <dir> --purpose personal|group|test [--git]
shmulsidian import <src-vault> <dst-vault> [--apply] [--report FILE]
```

`shmulsidian init` scaffolds a vault with a README stating its purpose.
`shmulsidian import` (alias `merge`) is a dry-run by default: it never
overwrites or deletes, keeps conflicting notes as `name (imported-<src>).md`,
imports every attachment, rewrites links, and refuses a dirty git destination
unless `--allow-dirty`. See `docs/cli.md` for a dry-run recipe to try on your
own vault.
