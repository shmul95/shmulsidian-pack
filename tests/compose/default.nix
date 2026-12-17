# Composition check for the shmulsidian pack (Phase 11 plan 04, SIDE-03).
#
# Pure evaluation over the sub-flake inputs. Every assertion is a
# `{ name; ok; }` entry; `compose` is a trivial derivation that only exists
# when every assertion holds, otherwise evaluation throws listing each failed
# assertion by name. Nothing heavy is built.
{ inputs, system }:
let
  inherit (inputs) nixpkgs home-manager shmulsidian shmulcode djinn hermes-shmulsidian;
  pkgs = nixpkgs.legacyPackages.${system};
  lib = nixpkgs.lib;
  isX86 = system == "x86_64-linux";

  packModule = shmulsidian.homeManagerModules.default;
  modOf = {
    code = shmulcode.homeManagerModules.default;
    djinn = djinn.homeManagerModules.default;
    hermes = hermes-shmulsidian.homeManagerModules.default;
  };

  hmBase = {
    home.username = "u";
    home.homeDirectory = "/home/u";
    home.stateVersion = "24.11";
    home.enableNixpkgsReleaseCheck = false;
    programs.man.enable = false;
    xdg.mime.enable = false;
    manual.manpages.enable = false;
  };

  # aarch64: the pack exposes no vault-mcp there (python fastembed is
  # badPlatforms), so mcpPackage defaults to null. The shared matrix cells use
  # a stand-in package, which exercises the documented re-enable path
  # (override mcpPackage); a dedicated cell below asserts the null default.
  standIn = lib.optional (!isX86) { programs.shmulsidian.mcpPackage = pkgs.hello; };

  defaultVault = "/home/u/shmulsidian";

  # Per-composition configuration. `wired` adds the consumer-side recipe:
  # the shmulcode instance receives the pack's mcpConfigFile via extraArgs.
  compCfg = wired: name:
    {
      code = { config, ... }: {
        programs.shmulcode = {
          enable = true;
          instances.t = {
            enable = true;
            extraArgs = lib.optionals wired [
              "--mcp-config"
              "${config.programs.shmulsidian.mcpConfigFile}"
            ];
          };
        };
      };
      djinn = { programs.djinn.enable = true; };
      hermes = { programs.hermes-shmulsidian.enable = true; };
    }.${name};

  mkHome =
    { comps ? [ ]
    , wired ? false
    , enable ? false
    , vaultPath ? null
    , pack ? true
    , extra ? [ ]
    }:
    home-manager.lib.homeManagerConfiguration {
      inherit pkgs;
      modules =
        [ hmBase ]
        ++ lib.optional pack packModule
        ++ lib.optionals pack standIn
        ++ map (n: modOf.${n}) comps
        ++ map (compCfg wired) comps
        ++ lib.optional pack { programs.shmulsidian.enable = enable; }
        ++ lib.optional (pack && vaultPath != null) { programs.shmulsidian.vaultPath = vaultPath; }
        ++ extra;
    };

  # ---- projection -----------------------------------------------------
  sp = c: c.config.programs.shmulsidian;
  packPaths = c: map toString ([ (sp c).package (sp c).mcpPackage ] ++ lib.optional (pkgs ? pnpm) pkgs.pnpm);
  packNames = c:
    lib.sort (a: b: a < b)
      (map (p: p.name) (builtins.filter (p: builtins.elem (toString p) (packPaths c)) c.config.home.packages));
  mcpJson = c:
    builtins.toJSON (builtins.fromJSON
      (builtins.unsafeDiscardStringContext (sp c).mcpConfigFile.text));
  scaffold = c:
    let a = c.config.home.activation.shmulsidian-scaffold or null;
    in if a == null then null else builtins.unsafeDiscardStringContext a.data;
  proj = c: {
    enable = (sp c).enable;
    vaultPath = (sp c).vaultPath;
    mcpJson = mcpJson c;
    names = packNames c;
    scaffold = scaffold c;
  };

  compositions = {
    only = [ ];
    code = [ "code" ];
    djinn = [ "djinn" ];
    hermes = [ "hermes" ];
    all = [ "code" "djinn" "hermes" ];
  };
  vaultCases = [ null "/srv/vault" ];
  enables = [ true false ];

  cell = comp: en: vp: mkHome {
    comps = compositions.${comp};
    wired = true;
    enable = en;
    vaultPath = vp;
  };
  vpName = vp: if vp == null then "default" else vp;
  expectedVault = vp: if vp == null then defaultVault else vp;

  matrixTests = lib.concatMap
    (comp: lib.concatMap
      (en: map
        (vp:
          let
            c = cell comp en vp;
            ref = cell "only" en vp;
            tag = "matrix ${comp} enable=${lib.boolToString en} vault=${vpName vp}";
            p = proj c;
          in {
            name = "${tag}: projection equals shmulsidian-only";
            ok = p == proj ref;
          })
        vaultCases)
      enables)
    (builtins.attrNames compositions);

  # Reference-cell sanity so the equality above cannot be vacuous.
  refTests = lib.concatMap
    (en: map
      (vp:
        let
          p = proj (cell "only" en vp);
          tag = "reference enable=${lib.boolToString en} vault=${vpName vp}";
        in {
          name = "${tag}: values";
          ok =
            p.enable == en
            && p.vaultPath == expectedVault vp
            && (if en
                then (builtins.length p.names == (if pkgs ? pnpm then 3 else 2)) && p.scaffold != null
                  && lib.hasInfix "${expectedVault vp}/00_Inbox" p.scaffold
                else p.names == [ ] && p.scaffold == null)
            && (builtins.fromJSON p.mcpJson).mcpServers.shmulsidian.env.PERSONAL_VAULT_PATH == expectedVault vp;
        })
      vaultCases)
    enables;

  # ---- assertions never fail, nothing else defines the pack options -----
  foreignRoots = map toString [
    shmulcode
    djinn
    hermes-shmulsidian
    hermes-shmulsidian.inputs.hermes-agent
    home-manager
  ];
  fromForeign = file: builtins.any (r: lib.hasPrefix r (toString file)) foreignRoots;
  noMutation = c:
    builtins.all
      (o: builtins.all (d: !(fromForeign d.file)) c.options.programs.shmulsidian.${o}.definitionsWithLocations)
      [ "enable" "vaultPath" "package" "mcpPackage" ];
  singleDecl = c:
    builtins.all
      (o: builtins.length c.options.programs.shmulsidian.${o}.declarations == 1)
      [ "enable" "vaultPath" "package" "mcpPackage" "mcpConfigFile" ];
  failedAsserts = c: map (a: a.message) (builtins.filter (a: !a.assertion) c.config.assertions);

  allOn = cell "all" true "/srv/vault";
  allOnDefault = cell "all" true null;
  safetyTests = [
    {
      name = "aarch64 default: no mcp package, mcpConfigFile null, enable evaluates; x86_64: both set";
      ok =
        let h = home-manager.lib.homeManagerConfiguration {
              inherit pkgs;
              modules = [ hmBase packModule { programs.shmulsidian.enable = true; } ];
            };
            s = h.config.programs.shmulsidian;
        in if isX86
           then s.mcpPackage != null && s.mcpConfigFile != null
           else s.mcpPackage == null && s.mcpConfigFile == null
                && !(lib.any (p: lib.hasInfix "shmulsidian-mcp" (p.name or "")) h.config.home.packages)
                && builtins.elem s.package h.config.home.packages;
    }
    { name = "no failed HM assertions (all, enabled, /srv/vault)"; ok = failedAsserts allOn == [ ]; }
    { name = "no failed HM assertions (all, enabled, default)"; ok = failedAsserts allOnDefault == [ ]; }
    { name = "no failed HM assertions (all, disabled)"; ok = failedAsserts (cell "all" false null) == [ ]; }
    { name = "no foreign module defines programs.shmulsidian.{enable,vaultPath,package,mcpPackage} (all, enabled)"; ok = noMutation allOn; }
    { name = "no foreign module defines programs.shmulsidian.* (all, disabled)"; ok = noMutation (cell "all" false null); }
    { name = "pack options declared exactly once (all)"; ok = singleDecl allOn; }
    {
      name = "namespaces: both option sets present and distinct";
      ok =
        allOn.options.programs ? shmulsidian
        && allOn.options.programs ? hermes-shmulsidian
        && allOn.options.programs.shmulsidian.enable.loc != allOn.options.programs.hermes-shmulsidian.enable.loc;
    }
    {
      name = "djinn and shmulcode namespaces present beside the pack";
      ok = allOn.options.programs ? djinn && allOn.options.programs ? shmulcode;
    }
  ];

  # ---- independence from the hermes plugin namespace -------------------
  hermesBoth = extra: mkHome ({
    comps = [ "hermes" ];
    enable = true;
    inherit extra;
  });
  indepA = extra: hermesBoth ([ { programs.hermes-shmulsidian.vaultPath = "/other"; } ] ++ extra);
  indepB = extra: (mkHome {
    comps = [ "hermes" ];
    enable = true;
    vaultPath = "/srv/vault";
    inherit extra;
  });
  indepFailures = extra:
    let
      a = indepA extra;
      b = indepB extra;
      hermesEnvA = a.config.services.hermes-agent.environment;
      hermesEnvB = b.config.services.hermes-agent.environment;
    in
    lib.optional (!(a.config.programs.shmulsidian.vaultPath == defaultVault))
      "independence: hermes vaultPath=/other moved programs.shmulsidian.vaultPath to ${a.config.programs.shmulsidian.vaultPath}"
    ++ lib.optional (!(a.config.programs.hermes-shmulsidian.vaultPath == "/other"))
      "independence: hermes vaultPath is not /other"
    ++ lib.optional (!((hermesEnvA.SHMULSIDIAN_VAULT_PATH or null) == "/other"))
      "independence: hermes env var not set from its own vaultPath"
    ++ lib.optional (!((builtins.fromJSON (mcpJson a)).mcpServers.shmulsidian.env.PERSONAL_VAULT_PATH == defaultVault))
      "independence: pack mcp config vault path moved with hermes vaultPath"
    ++ lib.optional (!(b.config.programs.shmulsidian.vaultPath == "/srv/vault"))
      "independence: programs.shmulsidian.vaultPath not /srv/vault"
    ++ lib.optional (!(b.config.programs.hermes-shmulsidian.vaultPath == null))
      "independence: programs.shmulsidian.vaultPath=/srv/vault moved hermes vaultPath"
    ++ lib.optional (hermesEnvB ? SHMULSIDIAN_VAULT_PATH)
      "independence: hermes env var set although hermes vaultPath is null";

  collideModule = { lib, ... }: {
    options.programs.shmulsidian.enable = lib.mkEnableOption "planted colliding option";
  };
  # Mutant of the pack: its vaultPath default is taken from hermes' option.
  mutantReadsHermes = { config, lib, ... }: {
    programs.shmulsidian.vaultPath = lib.mkDefault (
      let h = config.programs.hermes-shmulsidian.vaultPath;
      in if h != null then h else "${config.home.homeDirectory}/shmulsidian");
  };

  collideHome = mkHome { comps = [ "hermes" ]; enable = true; extra = [ collideModule ]; };

  independenceTests = [
    { name = "independence: real modules, both enabled"; ok = indepFailures [ ] == [ ]; }
    {
      name = "both programs.shmulsidian and programs.hermes-shmulsidian enabled together";
      ok = (indepA [ ]).config.programs.shmulsidian.enable
        && (indepA [ ]).config.programs.hermes-shmulsidian.enable
        && (indepA [ ]).config.programs.hermes-agent.enable;
    }
    {
      name = "negative control: planted programs.shmulsidian.enable declaration fails evaluation";
      ok = !(builtins.tryEval collideHome.config.programs.shmulsidian.enable).success;
    }
    {
      name = "negative control: pack vaultPath default read from hermes is caught by the independence assertion";
      ok = indepFailures [ mutantReadsHermes ] != [ ];
    }
  ];

  # ---- enable = false leaves no shmulsidian trace ------------------------
  sweepRe = "/nix/store/[a-z0-9]{32}-(shmulsidian|vault-mcp|pnpm)[^/]*";
  surfaceJson = c: builtins.toJSON {
    f = c.config.home.file;
    p = map toString c.config.home.packages;
    a = lib.mapAttrs (_: v: v.data or (toString v)) c.config.home.activation;
  };
  hits = c: builtins.filter (n: builtins.match sweepRe n != null)
    (builtins.attrNames (builtins.getContext (surfaceJson c)));

  sweepComps = [ "only" "code" "djinn" "hermes" "all" ];
  plain = comp: en: mkHome { comps = compositions.${comp}; enable = en; };
  baseline = comp: mkHome { comps = compositions.${comp}; pack = false; };

  sweepTests = lib.concatMap
    (comp:
      let
        off = plain comp false;
        on = plain comp true;
        base = baseline comp;
      in [
        { name = "sweep ${comp}: enable=false has no shmulsidian/vault-mcp/pnpm store path"; ok = hits off == [ ]; }
        { name = "sweep ${comp}: enable=true positive control sees the pack"; ok = hits on != [ ]; }
        { name = "sweep ${comp}: disabled home-files drvPath == baseline without the pack module"; ok = off.config.home-files.drvPath == base.config.home-files.drvPath; }
        { name = "sweep ${comp}: disabled activationPackage drvPath == baseline without the pack module"; ok = off.activationPackage.drvPath == base.activationPackage.drvPath; }
        { name = "sweep ${comp}: enabled activationPackage drvPath != baseline (control)"; ok = on.activationPackage.drvPath != base.activationPackage.drvPath; }
      ])
    sweepComps;

  # ---- shmulcode launcher wiring -----------------------------------------
  launcherText = c:
    let l = lib.findFirst (p: (p.name or "") == "t") null c.config.home.packages;
    in if l == null then null else builtins.unsafeDiscardStringContext (l.text or "");
  wiredTests = lib.concatMap
    (en:
      let
        c = cell "code" en null;
        t = launcherText c;
        path = builtins.unsafeDiscardStringContext (toString (sp c).mcpConfigFile);
        tag = "shmulcode wiring enable=${lib.boolToString en}";
      in [
        { name = "${tag}: launcher found with script text"; ok = t != null && t != ""; }
        { name = "${tag}: launcher passes --mcp-config <mcpConfigFile>"; ok = t != null && lib.hasInfix "--mcp-config ${path}" t; }
        { name = "${tag}: launcher never passes --strict-mcp-config"; ok = t != null && !(lib.hasInfix "--strict-mcp-config" t); }
        { name = "${tag}: referenced mcpConfigFile is a valid JSON store file"; ok = (builtins.fromJSON (builtins.unsafeDiscardStringContext (sp c).mcpConfigFile.text)) ? mcpServers; }
      ])
    enables
  ++ [
    {
      name = "shmulcode wiring control: unwired launcher has no --mcp-config";
      ok = let t = launcherText (mkHome { comps = [ "code" ]; enable = true; }); in t != null && !(lib.hasInfix "--mcp-config" t);
    }
  ];

  tests = refTests ++ matrixTests ++ safetyTests ++ independenceTests ++ sweepTests ++ wiredTests;
  failures = map (t: t.name) (builtins.filter (t: !t.ok) tests);

  mkCheck = name: failures': passthru:
    if failures' == [ ]
    then pkgs.runCommand name { inherit passthru; } "echo ok > $out"
    else throw "${name}: ${toString (builtins.length failures')} failed assertion(s):\n  - ${lib.concatStringsSep "\n  - " failures'}";
in {
  compose = mkCheck "compose-ok" failures { inherit failures; count = builtins.length tests; };
  mutants = {
    # Planted duplicate declaration: the module system itself must reject it.
    collision = pkgs.runCommand "compose-mutant-collision" { }
      "echo ${toString collideHome.config.programs.shmulsidian.enable} > $out";
    # Pack default read from hermes' option: the independence assertion must name it.
    hermes-default = mkCheck "compose-mutant-hermes-default" (indepFailures [ mutantReadsHermes ]) { };
  };
}
