#!/usr/bin/env bash
# Usage: run.sh <system> [--mutant <name>]
# Evaluates (x86_64-linux: builds) checks.<system>.compose of the compose
# sub-flake against the local pack clone. Mutants must FAIL (non-zero exit).
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
system=${1:?usage: run.sh <system> [--mutant <name>]}
shift
attr=compose
if [ "${1:-}" = "--mutant" ]; then
  attr="compose-mutant-${2:?mutant name required}"
fi

flake="path:$ROOT/tests/compose"
common=(--no-write-lock-file --override-input shmulsidian "git+file://$ROOT")
ref="$flake#checks.$system.$attr"

if [ "$system" = "x86_64-linux" ]; then
  timeout 3000 nix build --no-link "${common[@]}" "$ref"
  echo "built $ref"
else
  # Foreign architecture: real evaluation, no build. drvPath forces every
  # assertion (the check throws on failure); .failures is printed explicitly.
  timeout 3000 nix eval --raw "${common[@]}" "$ref.drvPath"
  echo
  if [ "$attr" = compose ]; then
    timeout 3000 nix eval --json "${common[@]}" "$ref.failures"
    echo
  fi
fi
echo "OK $system $attr"
