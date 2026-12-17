# Pre-Phase-11 module (byte copy of origin/main home-manager.nix below).
# Kept ONLY as a negative control for the harness (it still references pnpm_9);
# never imported by the flake outputs.
{ shmulsidian }:

{ config, lib, pkgs, ... }:

let
  cfg = config.programs.shmulsidian;
in {
  options.programs.shmulsidian = {
    enable = lib.mkEnableOption "shmulsidian vault utilities";

    vaultPath = lib.mkOption {
      type = lib.types.str;
      default = "${config.home.homeDirectory}/shmulsidian";
      description = "Path to the shmulsidian Obsidian vault.";
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [
      shmulsidian.packages.${pkgs.stdenv.hostPlatform.system}.default
      pkgs.pnpm_9
    ];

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
