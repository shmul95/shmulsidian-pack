# Composition check (Phase 11, SIDE-03)

Proves that `programs.shmulsidian.{enable,vaultPath}` (and `mcpConfigFile`)
behave identically beside the REAL `shmulcode`, `djinn.nvim` and
`hermes-shmulsidian` Home Manager modules, with no option collision with
`programs.hermes-shmulsidian`, on `x86_64-linux` and `aarch64-linux`.

This is a separate sub-flake so the pack's `flake.lock` and every consumer's
lock graph stay unchanged (the pack flake has no new input).

## Run

```sh
bash tests/compose/run.sh x86_64-linux                 # builds checks.x86_64-linux.compose
bash tests/compose/run.sh aarch64-linux                # evaluates drvPath + prints .failures (must be [])
bash tests/compose/run.sh x86_64-linux --mutant collision       # MUST fail: "already declared"
bash tests/compose/run.sh x86_64-linux --mutant hermes-default  # MUST fail: names "independence"
```

`run.sh` always passes `--override-input shmulsidian git+file://<this repo>`
and `--no-write-lock-file`. The committed `flake.lock` deliberately has no
`shmulsidian` node: the pack under test is always the local checkout,
so the node is computed in memory at use time (a harmless "not writing
modified lock file" warning is printed). nixpkgs is pinned to
`a349d4b3...` (hosts' and hermes-shmulsidian's pin): the older pack pin
cannot instantiate `hermes-agent` (`fetchPnpmDeps fetcherVersion`).

## What the 70 assertions prove

- matrix: {only, +shmulcode, +djinn, +hermes-shmulsidian, all four} x
  {enable true/false} x {default / `/srv/vault`}; the projection
  `{ enable, vaultPath, mcpJson, shmulsidian package names, scaffold text }`
  equals the shmulsidian-only cell (reference cells carry explicit value
  checks so equality cannot be vacuous).
- no foreign module (shmulcode, djinn, hermes-shmulsidian, hermes-agent,
  home-manager) defines `programs.shmulsidian.{enable,vaultPath,package,mcpPackage}`
  (so no `mkForce`), options are declared exactly once, no failed HM assertion.
- independence: with both pack and plugin enabled, `programs.hermes-shmulsidian.vaultPath`
  and `programs.shmulsidian.vaultPath` do not influence each other (also the
  hermes env var and the MCP config vault path).
- negative controls: a planted `options.programs.shmulsidian.enable` makes
  evaluation fail (`tryEval` false); a pack variant whose `vaultPath` default
  reads hermes' option makes the independence assertion fail.
- `enable = false` sweep: no store path named `shmulsidian*`, `vault-mcp*`,
  `pnpm*` in packages/files/activation context; `enable = true` positive
  control hits; `home-files` and `activationPackage` drvPaths equal the
  baseline that never imports the pack module.
- shmulcode wiring: the launcher text contains `--mcp-config <mcpConfigFile>`
  and never `--strict-mcp-config`, for enabled and disabled packs.

## Stubs

Modules: none. All four real modules are evaluated through real
home-manager. Only on aarch64: `programs.shmulsidian.mcpPackage = pkgs.hello`
stand-in in every cell, because `packages.aarch64-linux.vault-mcp` does not
evaluate (python `fastembed` has `badPlatforms = aarch64-linux`; pre-existing,
not part of this phase). The module logic is unchanged by the stand-in.

## Decision: no `programs.shmulcode.shmulsidian.enable`

shmulcode gets NO `programs.shmulcode.shmulsidian.enable` and NO shmulsidian
input, because:

1. the vault repo is private while shmulcode is public (a public flake input
   on a private repo breaks every outside consumer's lock);
2. shmulcode's HM module cannot import the pack without pulling the whole
   vault tree into every shmulcode user's closure;
3. hosts or spine can compose it in one line with the existing instance
   `extraArgs`.

Consumer recipe (checked by the matrix):

```nix
programs.shmulcode.instances.<n>.extraArgs =
  [ "--mcp-config" "${config.programs.shmulsidian.mcpConfigFile}" ];
```

`mcpConfigFile` is defined even when `programs.shmulsidian.enable = false`.

### Combining with `programs.shmulcode.rea` (two MCP configs)

Tested with the real `claude` (2.1.337) in a temp HOME, system init event, the
shmulsidian config plus rea-pack's config:

| form | result |
|------|--------|
| `--mcp-config A B` (variadic) | both connected: shmulsidian 6 tools, rea 285 tools |
| `--mcp-config A --mcp-config B` | both connected, same tool counts |
| `--mcp-config B --mcp-config A` | both connected, same tool counts |

Both forms load both servers. Recommended form: repeated flags, one config per
`--mcp-config`. They avoid the risk of a following positional prompt being consumed (the
variadic form may; not tested), and they compose by plain list concatenation of
`extraArgs`.
