# Changelog

Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Phase 11: pack alignment

- Added: initial pack repository (fresh history) with `packages.default`, `packages.vault-mcp`, `packages.mcp-config`, `homeManagerModules.default`, `homeModules.default` alias, `lib.mkShmulsidianMcpConfig`.
- Added: `programs.shmulsidian.{package,mcpPackage,mcpConfigFile}`; the module no longer references `pkgs.pnpm_9`.
- Changed: `vault-mcp` and `mcp-config` are only exposed on x86_64-linux (python fastembed is `badPlatforms` on aarch64-linux); there `mcpPackage` and `mcpConfigFile` are `null`. `nix flake check --all-systems` passes.
- Added: flake checks `shmulsidian-contract`, `-module`, `-mcp-config`, `-mcp-handshake` (x86_64 only), `-readme-contract`; `tests/compose` sub-flake (shmulcode, djinn.nvim, hermes-shmulsidian); `tests/privacy-scan.sh`.
- Finding: Claude Code does not read `~/.claude/mcp-servers/*.json`; register with `--mcp-config` (see `docs/mcp-registration.md`).
