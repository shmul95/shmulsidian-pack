{
  description = "shmulsidian pack composition check (Phase 11 plan 04). Separate from the pack flake so the pack's lock and every consumer's lock graph stay unchanged.";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/a349d4b3ce421fa2a68b233bf13609665ebf0884";
    home-manager = {
      url = "github:nix-community/home-manager/82ce401aa350502897c3f2e85f384d61cd3b0b6d";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # The pack under test. run.sh always passes
    # `--override-input shmulsidian git+file://<this repo>`, and the committed
    # flake.lock deliberately has no node for it.
    shmulsidian = {
      url = "github:shmul95/shmulsidian-pack";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Public siblings: the REAL modules.
    shmulcode = {
      url = "github:shmul95/shmulcode";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };
    djinn = {
      url = "github:shmul95/djinn.nvim";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    hermes-shmulsidian = {
      url = "github:shmul95/hermes-shmulsidian";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = inputs@{ nixpkgs, ... }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" ];
      forAllSystems = nixpkgs.lib.genAttrs systems;
    in {
      checks = forAllSystems (system:
        let c = import ./default.nix { inherit inputs system; };
        in {
          compose = c.compose;
          compose-mutant-collision = c.mutants.collision;
          compose-mutant-hermes-default = c.mutants.hermes-default;
        });
    };
}
