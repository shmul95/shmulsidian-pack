# Eval-only check: the pack module imported twice into one configuration
# (shmulcode and hermes-shmulsidian both import it) must not redeclare options.
{ lib, pkgs, self, system }:
let
  h = import ../hm-eval.nix { inherit lib pkgs self; };
  hasMcp = system == "x86_64-linux";
  mcpOverride = lib.optionalAttrs hasMcp {
    programs.shmulsidian.mcpPackage = lib.mkForce self.packages.${system}.vault-mcp;
  };
  mkEval = modules: lib.evalModules {
    modules = [ h.stubHm { home.homeDirectory = "/h"; } mcpOverride ] ++ modules;
    specialArgs = { inherit pkgs; lib = h.hmLib; };
  };
  ok = x: (builtins.tryEval (builtins.deepSeq x true)).success;
  set = { programs.shmulsidian = { enable = true; vaultPath = "/tmp/v"; }; };
  m = self.homeManagerModules.default;
  mcpOf = e: if hasMcp then builtins.unsafeDiscardStringContext e.config.programs.shmulsidian.mcpConfigFile.outPath else "null";
  single = mkEval [ m set ];
  double = mkEval [ m { imports = [ m ]; } set ];
  alias = mkEval [ m self.homeModules.default set ];
  # negative control: the same module WITHOUT a key must be rejected when imported twice
  unkeyed = import ../../home-manager.nix { shmulsidian = self; };
  mutant = mkEval [ unkeyed { imports = [ unkeyed ]; } set ];
  opt = c: msg: lib.optional c msg;
in
opt (!(ok double.config.programs.shmulsidian.vaultPath)) "double import fails to evaluate"
++ opt (mcpOf double != mcpOf single) "double import changes mcpConfigFile"
++ opt (!(ok alias.config.programs.shmulsidian.vaultPath)) "homeModules.default does not dedup against homeManagerModules.default"
++ opt (ok mutant.config.programs.shmulsidian.vaultPath) "CONTROL unkeyed double import was not rejected"
