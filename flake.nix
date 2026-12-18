{
  description = "shmulsidian pack: vault MCP server, helper scripts and Home Manager module";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
  };

  outputs = { self, nixpkgs }:
    let
      supportedSystems = [ "x86_64-linux" "aarch64-linux" ];
      # vault-mcp needs python fastembed, whose nixpkgs meta has
      # badPlatforms = [ "aarch64-linux" ]. The MCP outputs are therefore only
      # exposed where they can evaluate; `default` stays on every system.
      mcpSystems = [ "x86_64-linux" ];
      forAllSystems = nixpkgs.lib.genAttrs supportedSystems;
      mcpLib = import ./nix/mcp-config.nix { lib = nixpkgs.lib; };
    in {
      packages = forAllSystems (system:
        let
          pkgs = nixpkgs.legacyPackages.${system};

          wrapScript = { name, src, deps ? [] }:
            pkgs.stdenvNoCC.mkDerivation {
              pname = "shmulsidian-${name}";
              version = "0.1.0";
              inherit src;
              nativeBuildInputs = [ pkgs.makeWrapper ];
              dontUnpack = true;
              installPhase = ''
                mkdir -p $out/bin
                cp $src $out/bin/shmulsidian-${name}
                chmod +x $out/bin/shmulsidian-${name}
              '' + pkgs.lib.optionalString (deps != []) ''
                wrapProgram $out/bin/shmulsidian-${name} \
                  --prefix PATH : ${pkgs.lib.makeBinPath deps}
              '';
            };

          scripts = [
            { name = "firecrawl-scrape";        src = ./.scripts/firecrawl-scrape.sh;        deps = [ pkgs.curl pkgs.jq ]; }
            { name = "firecrawl-batch";         src = ./.scripts/firecrawl-batch.sh;         deps = [ pkgs.curl pkgs.jq ]; }
            { name = "transcript-extract";      src = ./.scripts/transcript-extract.sh;      deps = [ pkgs.yt-dlp pkgs.jq ]; }
            { name = "update-attachment-links"; src = ./.scripts/update-attachment-links.js; deps = [ pkgs.nodejs ]; }
            { name = "fix-renamed-links";       src = ./.scripts/fix-renamed-links.js;       deps = [ pkgs.nodejs ]; }
          ];

          cli = pkgs.writeShellApplication {
            name = "shmulsidian";
            runtimeInputs = with pkgs; [ coreutils findutils gnugrep gnused git jq perl ];
            text = builtins.readFile ./cli/shmulsidian.sh;
          };

        in {
          shmulsidian-cli = cli;

          default = pkgs.symlinkJoin {
            name = "shmulsidian-scripts";
            paths = (map wrapScript scripts) ++ [ cli ];
          };
        } // nixpkgs.lib.optionalAttrs (builtins.elem system mcpSystems) {

          # Python vault MCP — the bridge every AI client uses to read/write
          # this vault. Only exposed on mcpSystems (fastembed is
          # unsupported on aarch64-linux).
          vault-mcp = pkgs.python3Packages.buildPythonApplication {
            pname = "shmulsidian-mcp";
            version = "0.1.0";
            pyproject = true;
            src = ./mcp;
            build-system = [ pkgs.python3Packages.setuptools ];
            dependencies = with pkgs.python3Packages; [
              mcp
              sqlite-vec
              fastembed
              pydantic
              anyio
              uvicorn
              starlette
            ];
            doCheck = false;
          };

          # Store JSON for `claude --mcp-config`. Vault path is the documented
          # example; programs.shmulsidian.mcpConfigFile is the real consumer.
          mcp-config = mcpLib.mkShmulsidianMcpConfig {
            inherit pkgs;
            vaultMcp = self.packages.${system}.vault-mcp;
            vaultPath = "/home/user/shmulsidian";
          };
        }
      );

      # `key` lets the module system dedup repeated imports: shmulcode and
      # hermes-shmulsidian both import this module, so a configuration can pull
      # it in twice. Anonymous function modules are NOT deduplicated, which
      # fails with an option-redeclaration error. hosts may still call
      # `import ./home-manager.nix { shmulsidian = ...; }` directly.
      homeManagerModules.default = {
        key = "shmulsidian-pack/home-manager";
        imports = [ (import ./home-manager.nix { shmulsidian = self; }) ];
      };
      homeModules.default = self.homeManagerModules.default;

      lib = {
        inherit (mcpLib) shmulsidianMcpServers mkShmulsidianMcpConfig;
      };

      checks = import ./nix/checks.nix { inherit self nixpkgs; lib = nixpkgs.lib; };
    };
}
