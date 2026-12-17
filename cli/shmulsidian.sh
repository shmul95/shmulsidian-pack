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

# ---- import ---------------------------------------------------------------

sha_of() { sha256sum <"$1" | cut -d' ' -f1; }

# safe_copy SRC DST: the only write primitive of import. Refuses an existing
# destination and any symlinked directory component below the vault root.
safe_copy() {
  local s=$1 d=$2 rel parent comp cur
  if [ -e "$d" ] || [ -L "$d" ]; then
    die "import: invariant violated, destination exists: $d"
  fi
  rel=${d#"$DST"/}
  parent=$(dirname -- "$rel")
  cur=$DST
  if [ "$parent" != "." ]; then
    local IFS=/
    for comp in $parent; do
      cur=$cur/$comp
      if [ -L "$cur" ]; then
        die "import: symlinked directory in destination path: $cur"
      fi
    done
  fi
  mkdir -p -- "$(dirname -- "$d")"
  cp --no-clobber --preserve=mode,timestamps -- "$s" "$d"
}

# pathsha RELPATH: content hash of the planned or existing dst file, a
# sentinel for non-regular things, empty when absent.
pathsha() {
  local f=$DST/$1
  if [ -n "${PLAN_SHA[$1]+x}" ]; then
    echo "${PLAN_SHA[$1]}"
  elif [ -L "$f" ]; then
    echo SYMLINK
  elif [ -f "$f" ]; then
    sha_of "$f"
  elif [ -e "$f" ]; then
    echo NOTFILE
  fi
}

plan_add() { # kind status src dst
  P_KIND+=("$1")
  P_ST+=("$2")
  P_SRC+=("$3")
  P_DST+=("$4")
}

classify_note() { # rel sha
  local r=$1 h=$2 cur dir="" stem base n=1 cand
  cur=$(pathsha "$r")
  if [ -z "$cur" ]; then
    PLAN_SHA[$r]=$h
    plan_add note new "$r" "$r"
    return 0
  fi
  if [ "$cur" = "$h" ]; then
    plan_add note identical "$r" "$r"
    return 0
  fi
  base=${r##*/}
  stem=${base%.md}
  case "$r" in */*) dir=${r%/*}/ ;; esac
  while :; do
    if [ "$n" -eq 1 ]; then
      cand="${dir}${stem} (imported-${SRCNAME}).md"
    else
      cand="${dir}${stem} (imported-${SRCNAME} ${n}).md"
    fi
    cur=$(pathsha "$cand")
    if [ -z "$cur" ]; then
      PLAN_SHA[$cand]=$h
      plan_add note conflict "$r" "$cand"
      return 0
    fi
    if [ "$cur" = "$h" ]; then
      plan_add note identical "$r" "$cand"
      return 0
    fi
    n=$((n + 1))
  done
}

classify_att() { # rel sha
  local r=$1 h=$2 base stem ext land cur
  if [ -n "${IDX[$h]+x}" ]; then
    plan_add att identical "$r" "${IDX[$h]}"
    return 0
  fi
  base=${r##*/}
  land=$ATTDIR/$base
  cur=$(pathsha "$land")
  if [ -z "$cur" ]; then
    PLAN_SHA[$land]=$h
    IDX[$h]=$land
    plan_add att new "$r" "$land"
    return 0
  fi
  case "$base" in
    ?*.*)
      stem=${base%.*}
      ext=.${base##*.}
      ;;
    *)
      stem=$base
      ext=""
      ;;
  esac
  land=$ATTDIR/${stem}-${h:0:8}${ext}
  cur=$(pathsha "$land")
  [ -z "$cur" ] || die "import: attachment name invariant violated: $land"
  PLAN_SHA[$land]=$h
  IDX[$h]=$land
  plan_add att conflict "$r" "$land"
}

cmd_import() {
  local apply=0 report="" ATTDIR=05_Attachments allow_dirty=0 srcarg="" dstarg=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --apply)
        apply=1
        shift
        ;;
      --allow-dirty)
        allow_dirty=1
        shift
        ;;
      --report)
        [ $# -ge 2 ] || usage_err "--report needs a value"
        report=$2
        shift 2
        ;;
      --report=*)
        report=${1#--report=}
        shift
        ;;
      --attachments)
        [ $# -ge 2 ] || usage_err "--attachments needs a value"
        ATTDIR=$2
        shift 2
        ;;
      --attachments=*)
        ATTDIR=${1#--attachments=}
        shift
        ;;
      -*) usage_err "import: unknown option: $1" ;;
      *)
        if [ -z "$srcarg" ]; then
          srcarg=$1
        elif [ -z "$dstarg" ]; then
          dstarg=$1
        else
          usage_err "import: too many arguments"
        fi
        shift
        ;;
    esac
  done
  : "$allow_dirty"
  [ -n "$srcarg" ] && [ -n "$dstarg" ] || usage_err "import: need <src-vault> <dst-vault>"
  ATTDIR=${ATTDIR%/}
  case "/$ATTDIR/" in
    // | */../* | */./*) usage_err "import: invalid --attachments: $ATTDIR" ;;
  esac
  case "$ATTDIR" in /*) usage_err "import: --attachments must be relative to dst" ;; esac
  [ -d "$srcarg" ] || die "import: not a directory: $srcarg"
  [ -d "$dstarg" ] || die "import: not a directory: $dstarg"
  local SRC DST
  SRC=$(cd "$srcarg" && pwd -P)
  DST=$(cd "$dstarg" && pwd -P)
  case "$SRC/" in "$DST"/*) die "import: src is inside dst or equal to it" ;; esac
  case "$DST/" in "$SRC"/*) die "import: dst is inside src or equal to it" ;; esac

  local rfile=""
  if [ -n "$report" ]; then
    rfile=$(realpath -m -- "$report")
    case "$rfile" in
      "$SRC" | "$SRC"/* | "$DST" | "$DST"/*) die "import: --report file must be outside src and dst" ;;
    esac
    if [ -e "$report" ] || [ -L "$report" ]; then die "import: report file exists: $report"; fi
  fi

  local SRCNAME
  SRCNAME=$(basename -- "$SRC" | LC_ALL=C sed 's/[^A-Za-z0-9._-]/-/g')

  local -A PLAN_SHA=() IDX=()
  local -a P_KIND=() P_ST=() P_SRC=() P_DST=() SKIPS=()

  # sha256 index of everything already under dst/ATTDIR
  local f h rel
  if [ -d "$DST/$ATTDIR" ]; then
    while IFS= read -r -d '' f; do
      h=$(sha_of "$f")
      if [ -z "${IDX[$h]+x}" ]; then IDX[$h]=${f#"$DST"/}; fi
    done < <(LC_ALL=C find -P "$DST/$ATTDIR" -type f -print0 | LC_ALL=C sort -z)
  fi

  local p
  while IFS= read -r -d '' p; do
    rel=${p#./}
    case "$rel" in
      *$'\n'* | *$'\t'*)
        SKIPS+=("$(printf '%s' "$rel" | tr '\n\t' '??'): unsupported character")
        continue
        ;;
      .. | ../* | */../* | */..)
        SKIPS+=("$rel: unsupported character")
        continue
        ;;
    esac
    if [ -L "$SRC/$rel" ]; then
      SKIPS+=("$rel: symlink")
      continue
    fi
    h=$(sha_of "$SRC/$rel")
    case "$rel" in
      *.md) classify_note "$rel" "$h" ;;
      *) classify_att "$rel" "$h" ;;
    esac
  done < <(cd "$SRC" && LC_ALL=C find -P . \( -name .obsidian -o -name .git -o -name .trash \) -prune -o \( -type f -o -type l \) -print0 | LC_ALL=C sort -z)

  if [ "$apply" -eq 1 ]; then
    local i
    for i in "${!P_ST[@]}"; do
      case "${P_ST[$i]}" in
        new | conflict) safe_copy "$SRC/${P_SRC[$i]}" "$DST/${P_DST[$i]}" ;;
      esac
    done
  fi

  local nn=0 ni=0 nc=0 an=0 ai=0 ac=0 i out="" mode=dry-run
  [ "$apply" -eq 1 ] && mode=apply
  local details=""
  for i in "${!P_ST[@]}"; do
    case "${P_KIND[$i]}:${P_ST[$i]}" in
      note:new)
        nn=$((nn + 1))
        details+="  new ${P_SRC[$i]}"$'\n'
        ;;
      note:identical) ni=$((ni + 1)) ;;
      note:conflict)
        nc=$((nc + 1))
        details+="  conflict ${P_SRC[$i]} -> ${P_DST[$i]}"$'\n'
        ;;
      att:new)
        an=$((an + 1))
        details+="  attachment new ${P_SRC[$i]} -> ${P_DST[$i]}"$'\n'
        ;;
      att:identical)
        ai=$((ai + 1))
        details+="  attachment identical ${P_SRC[$i]} -> ${P_DST[$i]}"$'\n'
        ;;
      att:conflict)
        ac=$((ac + 1))
        details+="  attachment conflict ${P_SRC[$i]} -> ${P_DST[$i]}"$'\n'
        ;;
    esac
  done
  local s
  for s in "${SKIPS[@]+"${SKIPS[@]}"}"; do
    details+="  skipped $s"$'\n'
  done
  out="mode: $mode
src: $SRC
dst: $DST
new: $nn
identical: $ni
conflict: $nc
attachments new: $an
attachments identical: $ai
attachments conflict: $ac
links rewritten: 0
unresolved links: 0
skipped: ${#SKIPS[@]}
$details"
  printf '%s' "$out"
  if [ -n "$rfile" ]; then
    (
      set -o noclobber
      printf '%s' "$out" >"$rfile"
    ) || die "import: cannot write report: $report"
  fi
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
    import | merge)
      shift
      cmd_import "$@"
      ;;
    -h | --help) usage ;;
    --version) echo "shmulsidian $VERSION" ;;
    *) usage_err "unknown command: $1" ;;
  esac
}

main "$@"
