# Eval-level checks for the pack contract. Each check is a runCommand whose
# script text is `throw`n naming every failure, so a red check lists all
# problems; the aarch64 variants are only evaluated (`nix eval ...drvPath`),
# which runs the same assertions.
#
# NOTE: reading `self` forces the whole vault tree into the store, so every
# check stays eval-only: no check string-interpolates `${self}` into a builder.
{ self, nixpkgs, lib }:
let
  systems = [ "x86_64-linux" "aarch64-linux" ];
  forAllSystems = lib.genAttrs systems;
  vaultPaths = [ null "/srv/vault" ];
  scaffoldDirs = [
    "00_Inbox" "01_Zettelkasten" "02_Projects" "03_References" "04_Archive"
    "05_Attachments/Organized" "06_Metadata/Templates" "06_Metadata/Reference"
    "06_Metadata/Plans"
  ];

  opt = cond: msg: lib.optional cond msg;

  # Shape assertions on an MCP config attrset; returns a list of failures.
  shapeFailures = label: data: vaultPath:
    let
      servers = data.mcpServers or { };
      srv = servers.shmulsidian or { };
      cmd = srv.command or "";
      text = builtins.toJSON data;
    in
    opt (lib.attrNames servers != [ "shmulsidian" ]) "${label}: server key must be exactly shmulsidian"
    ++ opt (!(lib.hasPrefix "/nix/store/" cmd)) "${label}: command is not an absolute store path (${cmd})"
    ++ opt (!(lib.hasSuffix "/bin/shmulsidian-mcp" cmd)) "${label}: command is not bin/shmulsidian-mcp"
    ++ opt (lib.hasInfix "npx" text) "${label}: contains npx"
    ++ opt ((srv.args or null) != [ ]) "${label}: args must be []"
    ++ opt ((srv.env or null) != { PERSONAL_VAULT_PATH = vaultPath; }) "${label}: env.PERSONAL_VAULT_PATH != ${vaultPath}"
    ++ opt (lib.hasInfix "/home" (lib.replaceStrings [ vaultPath ] [ "" ] text)) "${label}: stray /home path";

  mkCheck = pkgs: name: failures:
    pkgs.runCommand name { } (
      if failures == [ ] then "touch $out"
      else throw "${name} FAILED: ${lib.concatStringsSep "; " failures}"
    );

  perSystem = system:
    let
      pkgs = nixpkgs.legacyPackages.${system};
      harness = import ../tests/hm-eval.nix { inherit lib pkgs self; };
      # vault-mcp is only exposed on mcpSystems (x86_64-linux): fastembed has
      # badPlatforms = [ "aarch64-linux" ]. Elsewhere the module defaults
      # mcpPackage and mcpConfigFile to null, and that is what is asserted.
      hasMcp = system == "x86_64-linux";
      mcpPkg = if hasMcp then self.packages.${system}.vault-mcp else null;
      mcpPkgOverride = lib.optionalAttrs hasMcp { programs.shmulsidian.mcpPackage = lib.mkForce mcpPkg; };
      scriptsPkg = self.packages.${system}.default;

      home = enable: vaultPath: harness.evalHome {
        imports = [ mcpPkgOverride ];
        programs.shmulsidian = { inherit enable; } // lib.optionalAttrs (vaultPath != null) { inherit vaultPath; };
      };
      mcpData = cfg: builtins.fromJSON (builtins.unsafeDiscardStringContext cfg.programs.shmulsidian.mcpConfigFile.text);
      # aarch64 has no config file; its shape reference comes from the pure lib builder
      mcpDataOf = vp: cfg:
        if hasMcp then mcpData cfg
        else self.lib.shmulsidianMcpServers { vaultMcp = pkgs.hello; vaultPath = vp; };

      cellFailures = enable: vaultPath:
        let
          r = home enable vaultPath;
          cfg = r.config;
          vp = if vaultPath == null then "/h/shmulsidian" else vaultPath;
          label = "${system} enable=${lib.boolToString enable} vp=${vp}";
          pkgNames = map (p: p.name) cfg.home.packages;
          act = cfg.home.activation.shmulsidian-scaffold.data or "";
        in
        (if hasMcp then shapeFailures label (mcpData cfg) vp else [ ])
        ++ opt (!hasMcp && cfg.programs.shmulsidian.mcpConfigFile != null) "${label}: mcpConfigFile not null without an mcp package"
        ++ opt (!hasMcp && cfg.programs.shmulsidian.mcpPackage != null) "${label}: mcpPackage not null on a system without vault-mcp"
        ++ opt (!hasMcp && lib.any (n: lib.hasInfix "shmulsidian-mcp" n) pkgNames) "${label}: mcp package in home.packages"
        ++ opt (cfg.programs.shmulsidian.vaultPath != vp) "${label}: vaultPath option not ${vp}"
        ++ opt (enable && !(builtins.elem scriptsPkg cfg.home.packages)) "${label}: scripts package missing from home.packages"
        ++ opt (enable && hasMcp && !(builtins.elem mcpPkg cfg.home.packages)) "${label}: mcpPackage missing from home.packages"
        ++ opt (!enable && cfg.home.packages != [ ]) "${label}: packages present while disabled"
        ++ opt (lib.any (n: lib.hasPrefix "pnpm-9" n) pkgNames) "${label}: pnpm 9 in home.packages"
        ++ opt (enable && !(lib.any (n: lib.hasPrefix "pnpm" n) pkgNames)) "${label}: no pnpm in home.packages"
        ++ opt (cfg.home.${"file"} != { }) "${label}: module writes managed files (MCP registration forbidden)"
        ++ opt (lib.attrNames cfg.home.activation != (if enable then [ "shmulsidian-scaffold" ] else [ ])) "${label}: unexpected activation entries"
        ++ lib.optionals enable (map
          (d: "${label}: scaffold lacks ${vp}/${d}")
          (lib.filter (d: !(lib.hasInfix "\"${vp}/${d}\"" act)) scaffoldDirs));

      matrix = lib.concatMap (e: lib.concatMap (v: cellFailures e v) vaultPaths) [ true false ];

      # ---- negative controls (each must be REJECTED; reported by name) ----
      throwing = harness.throwingPnpm9Pkgs;
      forcePkgs = h: (builtins.tryEval (lib.deepSeq
        (map (p: p.drvPath) (h.evalHome {
          imports = [ mcpPkgOverride ];
          programs.shmulsidian.enable = true;
        }).config.home.packages) true)).success;
      origHarness = import ../tests/hm-eval.nix {
        inherit lib self;
        pkgs = throwing;
        modulePath = ../tests/fixtures/home-manager.orig.nix;
      };
      newHarnessThrowing = import ../tests/hm-eval.nix { inherit lib self; pkgs = throwing; };
      # mutant: current module plus a pnpm_9 reference
      mutantPnpm9Harness =
        let h = import ../tests/hm-eval.nix { inherit lib self; pkgs = throwing; };
        in h // {
          evalHome = extra: h.evalHome {
            imports = [ extra ({ pkgs, ... }: { home.packages = [ pkgs.pnpm_9 ]; }) ];
          };
        };
      okData = mcpDataOf "/srv/vault" (home true "/srv/vault").config;
      mutantNpx = okData // { mcpServers.shmulsidian = okData.mcpServers.shmulsidian // { command = "npx"; args = [ "shmulsidian-mcp" ]; }; };
      mutantIgnoreVault = okData // { mcpServers.shmulsidian = okData.mcpServers.shmulsidian // { env.PERSONAL_VAULT_PATH = "/home/user/shmulsidian"; }; };
      mutantWrongKey = { mcpServers.rea = okData.mcpServers.shmulsidian; };

      controls =
        opt (forcePkgs origHarness) "CONTROL original module did not fail on pnpm_9-removed nixpkgs"
        ++ opt (!(forcePkgs newHarnessThrowing)) "CONTROL new module fails on pnpm_9-removed nixpkgs"
        ++ opt (forcePkgs mutantPnpm9Harness) "CONTROL mutant adding pkgs.pnpm_9 was not rejected"
        ++ opt (shapeFailures "mutant-npx" mutantNpx "/srv/vault" == [ ]) "CONTROL npx mutant passed shape assertions"
        ++ opt (shapeFailures "mutant-vault" mutantIgnoreVault "/srv/vault" == [ ]) "CONTROL vaultPath-ignoring mutant passed"
        ++ opt (shapeFailures "mutant-key" mutantWrongKey "/srv/vault" == [ ]) "CONTROL wrong-key mutant passed shape assertions";

      optNamesOf = mod:
        lib.attrNames (lib.evalModules {
          modules = [ harness.stubHm mod { home.homeDirectory = "/h"; } ];
          specialArgs = { inherit pkgs; lib = harness.hmLib; };
        }).options.programs.shmulsidian;

      pkgsOf = self.packages.${system};

      # Runtime handshake: run the config file's own command in the sandbox
      # (no network, empty HOME) against a temp vault. aarch64 only evaluates,
      # and uses a hello-based config because vault-mcp does not evaluate there.
      handshakeCfg = pkgsOf.mcp-config;
      # packages.default must exist everywhere; vault-mcp and mcp-config exist
      # exactly on mcpSystems (hasMcp) and are ABSENT elsewhere.
      contractPkgFailures = attrs:
        opt (!(attrs ? default)) "packages.${system}.default missing"
        ++ lib.concatMap (a:
          opt (hasMcp && !(attrs ? ${a})) "packages.${system}.${a} missing"
          ++ opt (!hasMcp && attrs ? ${a}) "packages.${system}.${a} must be absent (fastembed badPlatforms)")
          [ "vault-mcp" "mcp-config" ];
    in
    import ./cli-checks.nix { inherit lib pkgs self system; } //
    (lib.optionalAttrs hasMcp {
      shmulsidian-mcp-handshake = pkgs.runCommand "shmulsidian-mcp-handshake"
        { nativeBuildInputs = [ pkgs.jq pkgs.python3 ]; } ''
        set -eu
        cfg=${handshakeCfg}
        jq -e '(.mcpServers|keys)==["shmulsidian"] and (.mcpServers.shmulsidian.env|keys)==["PERSONAL_VAULT_PATH"]' "$cfg" >/dev/null
        cmd=$(jq -r .mcpServers.shmulsidian.command "$cfg")
        args=$(jq -c .mcpServers.shmulsidian.args "$cfg")
        # temp vault (the config's own path does not exist in the sandbox)
        root=$PWD
        mkdir -p v/00_Inbox v/01_Zettelkasten home cache
        printf 'hello inbox\n' > v/00_Inbox/x.md
        printf 'hello zettel\n' > v/01_Zettelkasten/y.md
        export HOME=$root/home
        envjson=$(jq -c --arg v "$root/v" --arg c "$root/cache" \
          '.mcpServers.shmulsidian.env | .PERSONAL_VAULT_PATH=$v | .XDG_CACHE_HOME=$c | .FASTEMBED_CACHE_PATH=$c' "$cfg")

        py=${pkgs.python3}/bin/python3
        res=$($py ${../tests/mcp-handshake.py} "$cmd" "$envjson" "$args")
        echo "$res"
        echo "$res" | jq -e '.found==true and (.tools|length)>0 and (.server.name|length)>0 and (.tools|index("list_notes")!=null) and (.tools|index("read_note")!=null)' >/dev/null

        # negative 1: PERSONAL_VAULT_PATH unset -> no reply, client exit 2
        set +e
        $py ${../tests/mcp-handshake.py} "$cmd" '{}' "$args" >neg1.out
        rc=$?
        set -e
        [ "$rc" -eq 2 ] || { echo "CONTROL unset-env: expected exit 2, got $rc"; exit 1; }
        # and the CLI itself explains why
        set +e
        env -i HOME="$HOME" "$cmd" </dev/null 2>neg1.err
        set -e
        grep -F -- '--vault-path or $PERSONAL_VAULT_PATH required' neg1.err

        # negative 2: mutant config whose command is false
        set +e
        $py ${../tests/mcp-handshake.py} ${pkgs.coreutils}/bin/false "$envjson" '[]' >neg2.out
        rc=$?
        set -e
        [ "$rc" -eq 2 ] || { echo "CONTROL false-command: expected exit 2, got $rc"; exit 1; }

        # no stray state in HOME
        [ -z "$(find "$HOME" -mindepth 1 -name '.claude*' -print -quit)" ]
        echo ok > $out
      '';
    }) // {
      shmulsidian-contract = mkCheck pkgs "shmulsidian-contract" (
        contractPkgFailures pkgsOf
        # mutant: the opposite packages shape must be rejected
        ++ opt (contractPkgFailures (if hasMcp then removeAttrs pkgsOf [ "vault-mcp" ] else pkgsOf // { vault-mcp = pkgs.hello; mcp-config = pkgs.hello; }) == [ ]) "CONTROL packages-shape mutant passed the contract"
        ++ opt (!(self ? homeManagerModules.default)) "homeManagerModules.default missing"
        ++ opt (!(self ? homeModules.default)) "homeModules.default missing"
        ++ opt (optNamesOf self.homeModules.default != optNamesOf self.homeManagerModules.default) "homeModules.default options differ from homeManagerModules.default"
        ++ opt (!(self.lib ? mkShmulsidianMcpConfig && self.lib ? shmulsidianMcpServers)) "lib.mkShmulsidianMcpConfig/shmulsidianMcpServers missing"
        ++ opt (!(lib.all (o: lib.elem o (optNamesOf self.homeModules.default)) [ "enable" "vaultPath" "package" "mcpPackage" "mcpConfigFile" ])) "module options incomplete"
        # hosts call forms
        ++ opt (!(builtins.isFunction (import ../home-manager.nix { shmulsidian = self; }))) "relative hosts call form failed"
        ++ opt (!(builtins.isFunction (import "${self}/home-manager.nix" { shmulsidian = self; }))) "store hosts call form failed"
        ++ opt (optNamesOf (import "${self}/home-manager.nix" { shmulsidian = self; }) != optNamesOf self.homeModules.default) "store-path hosts form options differ"
        # drvPath baselines (plan 01); default includes the CLI since plan 13-04, so these move whenever cli/shmulsidian.sh changes
        ++ lib.optionals (system == "x86_64-linux") (
          opt (pkgsOf.default.drvPath != "/nix/store/pgpp47kmzsiskrq44md50lqhhwl77gyg-shmulsidian-scripts.drv") "x86_64 default drvPath drifted from baseline"
          ++ opt (pkgsOf.vault-mcp.drvPath != "/nix/store/n2b4m3y592913dbs0szmdv0am7dw3mkv-shmulsidian-mcp-0.1.0.drv") "x86_64 vault-mcp drvPath drifted from baseline")
        ++ lib.optionals (system == "aarch64-linux")
          (opt (pkgsOf.default.drvPath != "/nix/store/21kw25mwar77qqsv6rzvhy4hrvzhmkca-shmulsidian-scripts.drv") "aarch64 default drvPath drifted from baseline")
        # flake.lock must keep exactly the nixpkgs input and no more
        ++ (let lock = builtins.fromJSON (builtins.readFile ../flake.lock); in
          opt (lib.attrNames lock.nodes != [ "nixpkgs" "root" ]) "flake.lock gained nodes: ${toString (lib.attrNames lock.nodes)}")
      );

      double-import = mkCheck pkgs "double-import" (import ../tests/compose/double-import.nix { inherit lib pkgs self system; });

      shmulsidian-module = mkCheck pkgs "shmulsidian-module" (matrix ++ controls);

      shmulsidian-mcp-config = mkCheck pkgs "shmulsidian-mcp-config" (
        shapeFailures "${system} lib" (self.lib.shmulsidianMcpServers { vaultMcp = if hasMcp then mcpPkg else pkgs.hello; vaultPath = "/v"; }) "/v"
        ++ shapeFailures "${system} module" okData "/srv/vault"
        # packages.aarch64-linux.mcp-config depends on vault-mcp, which does not evaluate there (fastembed badPlatforms)
        ++ lib.optionals (system == "x86_64-linux") (shapeFailures "${system} package" (builtins.fromJSON (builtins.unsafeDiscardStringContext pkgsOf.mcp-config.text)) "/home/user/shmulsidian")
        ++ opt (shapeFailures "mutant-npx" mutantNpx "/srv/vault" == [ ]) "CONTROL npx mutant passed"
        ++ opt (shapeFailures "mutant-vault" mutantIgnoreVault "/srv/vault" == [ ]) "CONTROL ignore-vaultPath mutant passed"
      );

      shmulsidian-readme-contract =
        let
          heading = "## Nix pack: vault clone vs flake-pinned MCP";
          phrases = [
            heading
            "pulling the vault does not update"
            "nix flake update shmulsidian"
            "--mcp-config"
            "mcp-servers"
            "homeModules.default"
            "mcpConfigFile"
            "hermes-shmulsidian"
          ];
          readme = builtins.readFile ../README.md;
          # same README with the new section cut off at its heading
          stripped = builtins.head (lib.splitString heading readme);
          # case-insensitive: the prose capitalizes sentence starts
          norm = lib.toLower;
          missingCI = str: builtins.filter (p: !(lib.hasInfix (norm p) (norm str))) phrases;
        in
        mkCheck pkgs "shmulsidian-readme-contract" (
          map (p: "README.md is missing required phrase: ${p}") (missingCI readme)
          ++ opt (missingCI stripped == [ ]) "CONTROL: README with the section removed still passed"
          ++ opt (!(lib.hasInfix heading readme)) "README.md lacks the section heading"
          ++ opt (lib.hasInfix "/home/" readme) "README.md contains a home-directory path"
        );
    };
in
forAllSystems perSystem
