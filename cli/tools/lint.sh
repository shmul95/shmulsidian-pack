#!/usr/bin/env bash
# Runs shellcheck over the CLI and its tests; nix-run fallback when not installed.
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
cd "$ROOT"
files=(cli/shmulsidian.sh cli/tests/*.sh cli/tools/*.sh)
if command -v shellcheck >/dev/null 2>&1; then
  shellcheck -x "${files[@]}"
else
  nix run nixpkgs#shellcheck -- -x "${files[@]}"
fi
