#!/usr/bin/env bash
# shmulsidian: vault scaffolding and safe import. See `shmulsidian --help`.
set -euo pipefail

VERSION="0.1.0"

usage() {
  cat <<'USAGE'
Usage:
  shmulsidian init <dir> --purpose personal|group|test [--git] [--force-into-empty]
  shmulsidian import <src-vault> <dst-vault> [options]   (alias: merge)
  shmulsidian --help | --version
USAGE
}

die() {
  echo "shmulsidian: $*" >&2
  exit 1
}

usage_err() {
  echo "shmulsidian: $*" >&2
  usage >&2
  exit 2
}

readme_text() {
  local purpose=$1
  printf '# Vault\n\nPurpose: %s\n\n' "$purpose"
  case "$purpose" in
    personal) printf 'A personal knowledge vault: notes, references and projects for one person.\n' ;;
    group) printf 'A shared vault for a group project: agree on structure in CONTRIBUTING.md.\n' ;;
    test) printf 'A throwaway vault for experiments and tests. Safe to delete.\n' ;;
  esac
}

cmd_init() {
  local dir="" purpose="" want_git=0 force=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --purpose)
        [ $# -ge 2 ] || usage_err "--purpose needs a value"
        purpose=$2
        shift 2
        ;;
      --purpose=*)
        purpose=${1#--purpose=}
        shift
        ;;
      --git)
        want_git=1
        shift
        ;;
      --force-into-empty)
        force=1
        shift
        ;;
      -*) usage_err "init: unknown option: $1" ;;
      *)
        [ -z "$dir" ] || usage_err "init: more than one directory given"
        dir=$1
        shift
        ;;
    esac
  done
  [ -n "$dir" ] || usage_err "init: missing <dir>"
  [ -n "$purpose" ] || usage_err "init: --purpose is required"
  case "$purpose" in
    personal | group | test) ;;
    *) usage_err "init: invalid purpose: $purpose" ;;
  esac

  # All validation happens before any write.
  if [ -e "$dir" ] || [ -L "$dir" ]; then
    [ -d "$dir" ] || die "init: not a directory: $dir"
    if [ -n "$(find "$dir" -mindepth 1 -print -quit)" ]; then
      die "init: refusing non-empty directory: $dir"
    fi
    [ "$force" -eq 1 ] || die "init: directory exists (use --force-into-empty): $dir"
  fi

  local dirs
  case "$purpose" in
    test) dirs="00_Inbox 01_Zettelkasten 05_Attachments" ;;
    *) dirs="00_Inbox 01_Zettelkasten 02_Projects 03_References 04_Archive 05_Attachments/Organized 06_Metadata/Templates 06_Metadata/Reference 06_Metadata/Plans" ;;
  esac

  mkdir -p "$dir"
  local d
  for d in $dirs; do
    mkdir -p "$dir/$d"
  done

  (
    set -o noclobber
    readme_text "$purpose" >"$dir/README.md"
    printf '.obsidian/workspace*.json\n.trash/\n' >"$dir/.gitignore"
    case "$purpose" in
      group) printf '# Contributing\n\nDescribe how this vault is organised and who edits what.\n' >"$dir/CONTRIBUTING.md" ;;
      test) : >"$dir/.shmulsidian-test-vault" ;;
    esac
  )

  if [ "$want_git" -eq 1 ]; then
    git init -q "$dir"
  fi
  echo "initialised $purpose vault at $dir"
}

main() {
  [ $# -ge 1 ] || {
    usage >&2
    exit 2
  }
  case "$1" in
    init)
      shift
      cmd_init "$@"
      ;;
    import | merge) die "import: not implemented" ;;
    -h | --help) usage ;;
    --version) echo "shmulsidian $VERSION" ;;
    *) usage_err "unknown command: $1" ;;
  esac
}

main "$@"
