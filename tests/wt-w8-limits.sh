#!/bin/sh
#
# tests/wt-w8-limits.sh [BIN] — `wt w8` never wakes an agent past the
# hour-long prompt cache: a deadline over 55 minutes is refused, an
# event's ceiling is 3x its p90 at most 55 minutes, and `--on ci` on a
# draft PR is refused (nothing tells it). Temp repo and LOCAL_CONFIG;
# tmux, Linear, gh and the other neighbours are logging fakes.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(mktemp -d /tmp/wlim.XXXX)"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
unset TMUX TMUX_PANE CLAUDECODE
export LOCAL_CONFIG="$_t/cfg" FAKE="$_t/fake" TMUX_TMPDIR="$_t/tmux"
mkdir -p "$LOCAL_CONFIG/worktrees" "$FAKE/bin" "$TMUX_TMPDIR"
for c in tmux notif notify tsp wt-tell lin jrb-hook gh pr-push-check; do
  printf '#!/bin/sh\necho "%s $*" >> "$FAKE/calls"\n' "$c" \
    > "$FAKE/bin/$c"
  chmod +x "$FAKE/bin/$c"
done
echo 'test "$1" = id && echo ABC-1; exit 0' >> "$FAKE/bin/lin"
echo 'exit 1' >> "$FAKE/bin/pr-push-check"
# PR #5 is a draft.
echo 'case "$*" in *"view 5 "*isDraft*) echo true ;;
  *isDraft*) echo false ;; esac' >> "$FAKE/bin/gh"
export PATH="$FAKE/bin:$_bin:$PATH"
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath \
  GIT_CONFIG_VALUE_0=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t \
  GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

_fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; _fail=1; fi; }

git init -q -b main "$_t/app"
_r="$_t/app"
git -C "$_r" commit -q --allow-empty -m init
git -C "$_r" worktree add -q -b fix/jrb/x "$_r/.worktrees/x"
printf '%s\n' '# IN PROGRESS' fix/jrb/x > "$LOCAL_CONFIG/worktrees/app"
_wf="$LOCAL_CONFIG/worktrees/app.waiting"
w8() { (cd "$_r/.worktrees/x" && wt w8 "$@") 2>"$_t/err"; }
mins() { echo $(( ($(gdate -d "$(awk -F '\t' '{ print $3 }' "$_wf")" \
  +%s) - $(date +%s) + 59) / 60 )); }

echo '# a deadline within the hour is kept'
w8 30m "the backfill" && _rc=0 || _rc=$?
check '30m passes' 'test "$_rc" = 0'
check '30m written' 'test "$(mins)" -le 30'

echo '# past 55 minutes is refused'
w8 done
w8 90m "the backfill" && _rc=0 || _rc=$?
check '90m refused' 'test "$_rc" != 0'
check 'points to wt sz and --on' \
  'grep -q "wt sz" "$_t/err" && grep -q "w8 --on" "$_t/err"'
check 'nothing written' '! test -s "$_wf"'
w8 2h "the backfill" && _rc=0 || _rc=$?
check '2h refused' 'test "$_rc" != 0'
w8 55m "the backfill" && _rc=0 || _rc=$?
check '55m passes' 'test "$_rc" = 0'

echo '# ceilings are at most 55 minutes'
for e in cr merge deploy; do
  w8 done
  w8 --on "$e:#7"
  check "$e ceiling <= 55m" 'test "$(mins)" -le 55'
done
w8 done
w8 --on ci:#7 && _rc=0 || _rc=$?
check 'ready PR ci passes' 'test "$_rc" = 0'

echo '# a draft'"'"'s CI is refused'
w8 done
w8 --on ci:#5 && _rc=0 || _rc=$?
check 'draft ci refused' 'test "$_rc" != 0'
check 'says end the turn' 'grep -q "End the turn" "$_t/err"'
check 'nothing written' '! test -s "$_wf"'

test "$_fail" = 0 && { echo "all passed"; exit 0; }
cat "$_t/err"
exit 1
