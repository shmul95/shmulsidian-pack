# evalModules harness with a minimal home-manager stub. It declares only what
# home-manager.nix touches (home.packages, home.file, home.activation,
# home.homeDirectory, lib.hm.dag.entryAfter). Real home-manager is deliberately
# NOT a flake input (it would add a lock node to every consumer); it is
# exercised for real in plan 04.
{ lib, pkgs, self, modulePath ? ../home-manager.nix }:
let
  hmLib = lib // {
    hm.dag.entryAfter = after: data: { inherit after data; };
  };

  stubHm = { lib, ... }: {
    options.home = {
      packages = lib.mkOption { type = lib.types.listOf lib.types.package; default = [ ]; };
      file = lib.mkOption { type = lib.types.attrsOf lib.types.anything; default = { }; };
      activation = lib.mkOption { type = lib.types.attrsOf lib.types.anything; default = { }; };
      homeDirectory = lib.mkOption { type = lib.types.str; };
    };
  };
in {
  # pkgs emulating current nixpkgs, where pnpm_9 was removed (throws on use).
  throwingPnpm9Pkgs = pkgs // {
    pnpm_9 = throw "'pnpm_9' was removed because it reached EOL on 2026-04-30";
  };

  # Hosts call form: import <module> { shmulsidian = <flake>; }
  moduleFn = import modulePath { shmulsidian = self; };

  evalHome = extraConfig:
    lib.evalModules {
      modules = [
        stubHm
        (import modulePath { shmulsidian = self; })
        { home.homeDirectory = lib.mkDefault "/h"; }
        extraConfig
      ];
      specialArgs = { inherit pkgs; lib = hmLib; };
    };

  inherit stubHm hmLib;
}
