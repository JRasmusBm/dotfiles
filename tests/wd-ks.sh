#!/bin/sh
#
# tests/wd-ks.sh — bin/wd-ks against a fake `wt` and `tmux`: units
# wt1:r/wt-a (a worktree, dormant, up), wt1:r/repo (the repo root,
# working) and wt1:r/gone (dormant, not up), on a real throwaway git repo. The fake
# `wt ls --kill` logs the refs it got; WD_KS_TTY stands in for the
# terminal. Nothing real is killed.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_t="$(mktemp -d /tmp/wdks.XXXX)"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
mkdir -p "$_t/bin"
git init -q "$_t/repo"
git -C "$_t/repo" commit -q --allow-empty -m init
git -C "$_t/repo" worktree add -q "$_t/repo/.worktrees/wt-a" -b wt-a
unset TMUX_PANE
export PATH="$_t/bin:$_root/bin:$PATH" LOG="$_t/log" R="$_t/repo"
cat > "$_t/bin/wt" <<'X'
#!/bin/sh
_row() {
  case "$1" in
    wt1:r/wt-a) printf 'dormant\twt-a\tr\twt-a\t-\t-\t-\t-\t-\t-\t%s\n' \
      "$R/.worktrees/wt-a" ;;
    wt1:r/repo) printf 'working\trepo\tr\tmain\tabc\t-\t-\t-\t-\t-\t%s\n' \
      "$R" ;;
    wt1:r/gone) printf 'dormant\tgone\tr\tg\t-\t-\t-\t-\t-\t-\t-\n' ;;
    *) echo "wt ref: $1: not a ref" >&2; return 1 ;;
  esac
}
case "$1 $2" in
  "ref --keyed")
    shift 2
    test $# -gt 0 || set -- $(cat)
    for r; do printf '%s\t' "$r"; _row "$r" || exit 1; done ;;
  "ref --field") cat | sed 's#^wt1:r/##' ;;
  "ls --refs")
    shift 2
    for f; do
      case "$f" in
        dormant) printf 'wt1:r/wt-a\nwt1:r/gone\n' ;;
        all) printf 'wt1:r/wt-a\nwt1:r/repo\nwt1:r/gone\n' ;;
        r) printf 'wt1:r/wt-a\nwt1:r/repo\nwt1:r/gone\n' ;;
        wt-a|ras-1) echo wt1:r/wt-a ;;
        repo) echo wt1:r/repo ;;
      esac
    done ;;
  "ls --kill")
    printf 'kill %s pane=%s: %s\n' "${3:-}" "${TMUX_PANE:-}" \
      "$(cat | tr '\n' ' ')" >> "$LOG"
    echo "killed	fake" ;;
esac
X
cat > "$_t/bin/tmux" <<'X'
#!/bin/sh
case "$1" in
  has-session) test "$3" != =gone ;;
  list-sessions) printf 'wt-a\nrepo\n' ;;
  *) echo wt-a ;;
esac
X
chmod +x "$_t/bin/"*

_pass=0 _fail=0
_check() {
  if eval "$2"; then _pass=$((_pass + 1)); echo "ok   $1"
  else _fail=$((_fail + 1)); echo "FAIL $1"; fi
}
_reset() { : > "$LOG"; }

export WD_KS_TTY="$_t/no-tty"
_reset
_out="$(wd ks wt1:r/wt-a </dev/null)"
_check "a worktree's session is killed without asking" \
  'test "$(cat "$LOG")" = "kill  pane=: wt1:r/wt-a "'
_reset
_out="$(wd ks wt1:r/repo </dev/null)"
_check "a root with no terminal is skipped, nothing killed" \
  'test ! -s "$LOG" && test "$_out" = \
    "skipped	repo: a repo root; confirm it in a terminal"'
echo n > "$_t/tty"
export WD_KS_TTY="$_t/tty"
_reset
_out="$(wd ks repo wt1:r/wt-a </dev/null 2>"$_t/err")"
_check "a root answered N is skipped; the worktree still dies" \
  'grep -q "is the root of" "$_t/err" \
    && printf "%s\n" "$_out" \
      | grep -qx "skipped	repo: a repo root, not confirmed" \
    && test "$(cat "$LOG")" = "kill  pane=: wt1:r/wt-a "'
echo y > "$_t/tty"
_reset
_out="$(printf 'wt1:r/repo\tx\n' | wd ks --force 2>/dev/null)"
_check "piped root answered y is killed, --force passes on" \
  'test "$(cat "$LOG")" = "kill --force pane=: wt1:r/repo "'
_reset
_out="$(wd ks -n wt1:r/wt-a </dev/null)"
_check "-n: would kill, nothing killed" \
  'test ! -s "$LOG" && test "$_out" = "would kill	wt-a"'
_reset
_out="$(wd ks gone nope </dev/null)"; _rc=$?
_check "a unit not up is skipped; an unknown one too, exit 1" \
  'test "$_rc" = 1 && test ! -s "$LOG" \
    && printf "%s\n" "$_out" | grep -qx "skipped	nope: no such unit"'
_reset
_out="$(TMUX_PANE=%1 wd ks . </dev/null)"
_check "'.' finds the pane's unit and goes through --kill unskipped" \
  'test "$(cat "$LOG")" = "kill  pane=: wt1:r/wt-a "'
_reset
_out="$(TMUX_PANE=%1 wd ks . repo </dev/null 2>/dev/null)"
_check "'.' dies last, after the others" \
  'test "$(sed -n 1p "$LOG")" = "kill  pane=%1: wt1:r/repo " \
    && test "$(sed -n 2p "$LOG")" = "kill  pane=: wt1:r/wt-a "'
_reset
_out="$(wd ks r </dev/null)"; _rc=$?
_check "a repo name is not a filter: no unit is called r, none die" \
  'test "$_rc" = 1 && test ! -s "$LOG"'
_reset
_out="$(echo wt1:r/wt-a | TMUX_PANE=%1 wd ks)"
_check "the pane's own session piped in: wt ls --kill sees the pane" \
  'test "$(cat "$LOG")" = "kill  pane=%1: wt1:r/wt-a "'
_reset
_out="$(cd "$_t" && touch wt-a && wd ks "foo wt-a" "*" </dev/null)"
_check "an arg is one name: not split on spaces, not globbed" \
  'test ! -s "$LOG" && printf "%s\n" "$_out" | grep -qx \
    "skipped	foo wt-a: no such unit"'
_reset
_out="$(wd ks -n </dev/null 2>&1)"
_check "no args: the pick offers dormant units only while up" \
  'printf "%s\n" "$_out" | grep -q "wt-a" \
    && ! printf "%s\n" "$_out" | grep -q gone'

echo "$_pass passed, $_fail failed"
test "$_fail" = 0
