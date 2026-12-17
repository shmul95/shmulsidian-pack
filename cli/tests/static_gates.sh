# shellcheck shell=bash
# shellcheck disable=SC2016
# Static gates as cases; each gate has a planted-violation control.
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=cli/tests/_fixture.sh
. "$HERE/_fixture.sh"

GIT_VERBS='add|commit|stash|checkout|switch|reset|clean|rm|mv|restore|apply|am|merge|cherry-pick|rebase|update-index|write-tree|commit-tree|tag|branch|push|pull|fetch|gc'
GIT_RE="git( +(-C +[^ ]+|--git-dir[= ][^ ]+|--work-tree[= ][^ ]+|-c +[^ ]+|--no-optional-locks))* +($GIT_VERBS)([^[:alnum:]_-]|\$)"

# gate_X FILE: succeed when FILE is clean (comment lines stripped first).
gate_git_write() {
  ! { grep -v '^ *#' "$1" | grep -E "$GIT_RE" >/dev/null; }
}
gate_no_python() {
  ! { grep -v '^ *#' "$1" | grep -E 'pyth[o]n' >/dev/null; }
}

# plant FILE LINE: temp copy of FILE with LINE appended; echoes the copy path.
plant() {
  local c
  c=$(mktemp "$T/plant.XXXXXX")
  cp "$1" "$c"
  printf '%s\n' "$2" >>"$c"
  echo "$c"
}

case_git_write_real() { gate_git_write "$SHMULSIDIAN_SH"; }
case_no_python_real() { gate_no_python "$SHMULSIDIAN_SH"; }

case_git_write_control() {
  local v c
  for v in 'git --git-dir=x commit' 'git -c user.name=t commit' 'git -C d add -A' \
    'git --no-optional-locks -C d reset' 'git push origin x'; do
    c=$(plant "$SHMULSIDIAN_SH" "$v")
    ! gate_git_write "$c" || return 1
  done
  # legal forms stay legal
  c=$(plant "$SHMULSIDIAN_SH" 'git -C d --no-optional-locks status --porcelain; git init -q d; git rev-parse HEAD')
  gate_git_write "$c" || return 1
}

case_no_python_control() {
  local c
  c=$(plant "$SHMULSIDIAN_SH" 'pyth''on3 -c x')
  ! gate_no_python "$c" || return 1
}

# live-vault path gate over cli/ (minus this file and the fixture).
gate_no_live_path() {
  # shellcheck disable=SC2016
  ! { grep -rnE '(~|\$HOME|\$\{HOME\})/shmulsidian|/home/[^/ ]+/shmulsidian' "$1" \
    --exclude=static_gates.sh --exclude=_fixture.sh >/dev/null; }
}
case_no_live_vault_path() { gate_no_live_path "$HERE/.."; }
case_no_live_vault_path_control() {
  local d
  d=$(mktemp -d "$T/live.XXXXXX")
  printf 'cd ~/%s\n' 'shmulsidian' >"$d/a.sh"
  ! gate_no_live_path "$d" || return 1
  printf 'cd /ho%s/x/%s\n' me shmulsidian >"$d/a.sh"
  ! gate_no_live_path "$d" || return 1
  # shellcheck disable=SC2016
  printf 'cd $HOME/%s\n' 'shmulsidian' >"$d/a.sh"
  ! gate_no_live_path "$d" || return 1
  printf 'cd /tmp/ok\n' >"$d/a.sh"
  gate_no_live_path "$d" || return 1
}

# The runner must reject vacuous, syntax-error and wrong-kill mutants.
case_mutant_runner_rejects_bad_mutants() {
  local d tag prog out rc exp
  for tag in vacuous syntax wrongkill good; do
    d=$(mktemp -d "$T/mr.XXXXXX")
    mkdir -p "$d/mutants"
    cp "$HERE/run.sh" "$HERE/_fixture.sh" "$d/"
    printf '#!/usr/bin/env bash\necho hello\n' >"$d/stub.sh"
    cat >"$d/t.sh" <<'CASE'
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/_fixture.sh"
case_a() { [ "$(bash "$SHMULSIDIAN_SH")" = hello ]; }
case_b() { true; }
run_cases
CASE
    exp=1
    case "$tag" in
      vacuous) prog='s/NOSUCHTEXT/x/;' ;;
      syntax) prog='s/echo hello/echo (hello/;' ;;
      wrongkill) prog='s/echo hello/echo hello/; s/hello/bye/;' ;;
      good) prog='s/hello/bye/;' exp=0 ;;
    esac
    # wrongkill: expects case_b, which never fails
    local ec=case_a
    [ "$tag" = wrongkill ] && ec=case_b
    printf '# test: t.sh\n# expect: %s\n%s\n' "$ec" "$prog" >"$d/mutants/m.pl"
    out=$(SHMULSIDIAN_SH=$d/stub.sh bash "$HERE/mutants.sh" "$d" 2>&1) && rc=0 || rc=$?
    if [ "$exp" -eq 1 ]; then
      [ "$rc" -ne 0 ] || return 1
    else
      [ "$rc" -eq 0 ] || return 1
    fi
    case "$tag" in
      vacuous) printf '%s' "$out" | grep -q '^VACUOUS:' || return 1 ;;
      syntax) printf '%s' "$out" | grep -q '^SYNTAX:' || return 1 ;;
      wrongkill) printf '%s' "$out" | grep -q '^WRONG-KILL:' || return 1 ;;
    esac
  done
  # survivor: perl change that keeps the behaviour the case checks
  d=$(mktemp -d "$T/mr.XXXXXX")
  mkdir -p "$d/mutants"
  cp "$HERE/run.sh" "$HERE/_fixture.sh" "$d/"
  printf '#!/usr/bin/env bash\necho hello\n' >"$d/stub.sh"
  # shellcheck disable=SC2016
  printf 'HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)\n. "$HERE/_fixture.sh"\ncase_a() { [ "$(bash "$SHMULSIDIAN_SH")" = hello ]; }\nrun_cases\n' >"$d/t.sh"
  printf '# test: t.sh\n# expect: case_a\ns/#!\\/usr\\/bin\\/env bash/#!\\/bin\\/sh -e/;\n' >"$d/mutants/m.pl"
  out=$(SHMULSIDIAN_SH=$d/stub.sh bash "$HERE/mutants.sh" "$d" 2>&1) && rc=0 || rc=$?
  [ "$rc" -ne 0 ] && printf '%s' "$out" | grep -q '^SURVIVED:' || return 1
}

# gate_destructive FILE: no destructive command except one whitelisted trap.
WL_TRAP='trap '"'"'rm -rf -- "$tmp"'"'"' EXIT'
DESTR_RE='(^|[^[:alnum:]_])(rm|rmdir|mv|shred|truncate|unlink|install)( |$)|\\rm|command +rm|cp +(-[a-zA-Z]*f|--force)|cp .*--remove-destination|find .*-delete|perl +(-[0-9a-zA-Z]*i)|sed +(-[a-zA-Z]*i|--in-place)|ln +-[a-zA-Z]*f'
gate_destructive() {
  local body wl
  body=$(grep -v '^ *#' "$1" || true)
  wl=$(printf '%s\n' "$body" | grep -cxF -- "$WL_TRAP" || true)
  [ "$wl" -le 1 ] || return 1
  ! { printf '%s\n' "$body" | grep -vxF -- "$WL_TRAP" | grep -E "$DESTR_RE" >/dev/null; }
}
case_destructive_real() { gate_destructive "$SHMULSIDIAN_SH"; }
case_destructive_control() {
  local v c
  for v in 'rm x' '\rm x' 'mv a b' 'cp -f a b' 'cp --remove-destination a b' 'find . -delete' \
    'unlink x' 'perl -pi -e s/a/b/ f' 'sed -i s/a/b/ f' "$WL_TRAP" \
    'trap '"'"'rm -rf -- "$dst"'"'"' EXIT'; do
    c=$(plant "$SHMULSIDIAN_SH" "$v")
    if [ "$v" = "$WL_TRAP" ]; then
      # the real source already carries the one whitelisted line: a second must fail
      gate_destructive "$SHMULSIDIAN_SH" || return 1
    fi
    ! gate_destructive "$c" || return 1
  done
  # positive control: a file with exactly one whitelisted line passes
  c=$(mktemp "$T/plant.XXXXXX")
  printf 'tmp=$(mktemp -d)\n%s\necho ok\n' "$WL_TRAP" >"$c"
  gate_destructive "$c" || return 1
}

run_cases
