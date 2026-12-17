# Checks for the shmulsidian CLI. NOTE: only path literals into ./../cli are
# used; never interpolate `${self}` (it would pull the whole vault tree into
# the store, see nix/checks.nix).
{ lib, pkgs, self, system }:
let
  cliDir = ../cli;
  noPython = ../cli/tools/no-python.sh;
  cliPkg = self.packages.${system}.shmulsidian-cli;
  defaultPkg = self.packages.${system}.default;

  inputs = with pkgs; [ bash coreutils findutils gnugrep gnused git jq perl ];

  # Same harness as checks.nix, evaluated here so cli-wiring is a real
  # build-time predicate over the HM config's home.packages closure.
  harness = import ../tests/hm-eval.nix { inherit lib pkgs self; };
  homePkgs = extra: (harness.evalHome extra).config.home.packages;
  closure = extra: pkgs.closureInfo { rootPaths = homePkgs extra; };

  # wired STOREPATHS CLI: the CLI store path is listed in the closure
  wiredFn = ''
    wired() { grep -qxF "$2" "$1/store-paths"; }
  '';
in
{
  cli-tests = pkgs.runCommand "shmulsidian-cli-tests" { nativeBuildInputs = inputs; } ''
    export SHMULSIDIAN_SH=${../cli/shmulsidian.sh}
    bash ${cliDir}/tests/run.sh ${cliDir}/tests
    bash ${cliDir}/tests/mutants.sh ${cliDir}/tests
    touch $out
  '';

  cli-no-python = pkgs.runCommand "shmulsidian-cli-no-python" { nativeBuildInputs = inputs; } ''
    bash ${noPython} ${cliDir}
    touch $out
  '';

  cli-no-python-neg-sh = pkgs.runCommand "shmulsidian-cli-no-python-neg-sh" { nativeBuildInputs = inputs; } ''
    cp -r ${cliDir} copy
    chmod -R u+w copy
    printf '%s\n' 'pyth${"on"}3 -c x' >> copy/shmulsidian.sh
    if bash ${noPython} copy; then echo "CONTROL: planted .sh violation passed"; exit 1; fi
    touch $out
  '';

  cli-no-python-neg-pl = pkgs.runCommand "shmulsidian-cli-no-python-neg-pl" { nativeBuildInputs = inputs; } ''
    cp -r ${cliDir} copy
    chmod -R u+w copy
    f=$(find copy/tests/mutants -name '*.pl' | sort | head -n1)
    test -n "$f"
    printf '%s\n' 'system("pyth${"on"}3 -c x");' >> "$f"
    if bash ${noPython} copy; then echo "CONTROL: planted .pl violation passed"; exit 1; fi
    touch $out
  '';

  cli-wiring = pkgs.runCommand "cli-wiring"
    {
      nativeBuildInputs = inputs;
      enabledPkgs = closure { programs.shmulsidian = { enable = true; mcpPackage = lib.mkForce null; }; };
      disabledPkgs = closure { programs.shmulsidian = { enable = false; mcpPackage = lib.mkForce null; }; };
      cli = cliPkg;
      default = defaultPkg;
    } ''
    ${wiredFn}
    wired "$enabledPkgs" "$cli" || { echo "enabled config does not contain the CLI"; exit 1; }
    if wired "$disabledPkgs" "$cli"; then echo "disabled config contains the CLI"; exit 1; fi
    test "$(readlink -f "$default/bin/shmulsidian")" = "$(readlink -f "$cli/bin/shmulsidian")"
    touch $out
  '';

  # control: a package that does not ship the CLI must report NOT wired
  cli-wiring-neg = pkgs.runCommand "cli-wiring-neg"
    {
      controlPkgs = closure {
        programs.shmulsidian.enable = true;
        programs.shmulsidian.mcpPackage = lib.mkForce null;
        programs.shmulsidian.package = lib.mkForce pkgs.hello;
      };
      cli = cliPkg;
    } ''
    ${wiredFn}
    if wired "$controlPkgs" "$cli"; then echo "CONTROL: hello package reported wired"; exit 1; fi
    touch $out
  '';
}
