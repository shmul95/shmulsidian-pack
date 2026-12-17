{ shmulsidian }:

{ config, lib, pkgs, ... }:

let
  cfg = config.programs.shmulsidian;
  system = pkgs.stdenv.hostPlatform.system;

  # pnpm_9 reached EOL and was removed from nixpkgs 2026-04-30; `pkgs.pnpm`
  # resolves on current pins; guard anyway.
  pnpmPkgs = lib.optional (pkgs ? pnpm) pkgs.pnpm;

  # vault-mcp is only exposed on systems where it can evaluate (not aarch64:
  # python fastembed is badPlatforms there). Elsewhere mcpPackage defaults to
  # null and mcpConfigFile to null.
  pinnedMcp = shmulsidian.packages.${system}.vault-mcp or null;
in {
  options.programs.shmulsidian = {
    enable = lib.mkEnableOption "shmulsidian vault utilities";

    vaultPath = lib.mkOption {
      type = lib.types.str;
      default = "${config.home.homeDirectory}/shmulsidian";
      description = "Path to the shmulsidian Obsidian vault.";
    };

    package = lib.mkOption {
      type = lib.types.package;
      default = shmulsidian.packages.${system}.default;
      defaultText = lib.literalExpression "shmulsidian.packages.\${system}.default";
      description = "The shmulsidian package: vault utility scripts (bin/shmulsidian-*) plus the shmulsidian CLI (bin/shmulsidian).";
    };

    mcpPackage = lib.mkOption {
      type = lib.types.nullOr lib.types.package;
      default = pinnedMcp;
      defaultText = lib.literalExpression "shmulsidian.packages.\${system}.vault-mcp or null";
      description = "The pinned vault MCP server package (bin/shmulsidian-mcp). null where the pack does not build it (aarch64-linux); override it there with a build of your own.";
    };

    # Defined even when enable = false (like programs.rea.mcpConfigFile) so
    # launchers can always reference it.
    mcpConfigFile = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      readOnly = true;
      default =
        if cfg.mcpPackage == null then null
        else shmulsidian.lib.mkShmulsidianMcpConfig {
          inherit pkgs;
          vaultMcp = cfg.mcpPackage;
          vaultPath = cfg.vaultPath;
        };
      defaultText = lib.literalExpression "shmulsidian.lib.mkShmulsidianMcpConfig { ... }";
      description = ''
        Store JSON `{ mcpServers.shmulsidian = ... }` for
        `claude --mcp-config`. Registration is the consumer's job; this module
        deliberately writes nothing under ~/.claude (see docs/mcp-registration.md).
      '';
    };
  };

  # Registration: launch with
  #   claude --mcp-config ${config.programs.shmulsidian.mcpConfigFile}
  # Nothing is written under ~/.claude on purpose.
  config = lib.mkIf cfg.enable {
    home.packages = [ cfg.package ] ++ lib.optional (cfg.mcpPackage != null) cfg.mcpPackage ++ pnpmPkgs;

    home.activation.shmulsidian-scaffold = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      for dir in \
        "${cfg.vaultPath}/00_Inbox" \
        "${cfg.vaultPath}/01_Zettelkasten" \
        "${cfg.vaultPath}/02_Projects" \
        "${cfg.vaultPath}/03_References" \
        "${cfg.vaultPath}/04_Archive" \
        "${cfg.vaultPath}/05_Attachments/Organized" \
        "${cfg.vaultPath}/06_Metadata/Templates" \
        "${cfg.vaultPath}/06_Metadata/Reference" \
        "${cfg.vaultPath}/06_Metadata/Plans"; do
        $DRY_RUN_CMD mkdir -p "$dir"
      done
    '';
  };
}
