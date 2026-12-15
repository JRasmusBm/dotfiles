#!/bin/sh
#
# tests/wt-head-board.sh [BIN] — a head's row lives in # HEAD (RAS-188):
# `wt head` moves it there (added right after # IN PROGRESS, ticket In
# Progress); no park, wait, snooze, block or settle moves it out, and
# its ticket stays In Progress; a child moves as before; `wt head off`
# sends it back to # IN PROGRESS. prio never pulls it into # P0. Temp
# repo and LOCAL_CONFIG; tmux, Linear, gh and the other neighbours are
# logging fakes.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(mktemp -d /tmp/whead.XXXX)"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
unset TMUX TMUX_PANE CLAUDECODE
export LOCAL_CONFIG="$_t/cfg" FAKE="$_t/fake" TMUX_TMPDIR="$_t/tmux" \
  XDG_CACHE_HOME="$_t/cache" WT_NO_FETCH=1
mkdir -p "$LOCAL_CONFIG/worktrees" "$FAKE/bin" "$TMUX_TMPDIR"
for c in tmux notif notify tsp wt-tell lin jrb-hook gh pr-push-check; do
  printf '#!/bin/sh\necho "%s $*" >> "$FAKE/calls"\n' "$c" \
    > "$FAKE/bin/$c"
  chmod +x "$FAKE/bin/$c"
done
echo 'test "$1" = id && echo ABC-1; exit 0' >> "$FAKE/bin/lin"
echo 'exit 1' >> "$FAKE/bin/wt-tell"
echo 'exit 1' >> "$FAKE/bin/pr-push-check"
echo 'case "$*" in *"--state merged"*) echo 7 ;; esac' >> "$FAKE/bin/gh"
export PATH="$FAKE/bin:$_bin:$PATH"
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath \
  GIT_CONFIG_VALUE_0=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t \
  GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

_fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; _fail=1; fi; }

git init -q -b main "$_t/app"
_r="$_t/app"
git -C "$_r" commit -q --allow-empty -m init
git -C "$_r" update-ref refs/remotes/origin/main HEAD
for s in h c; do
  git -C "$_r" worktree add -q -b "fix/jrb/$s" "$_r/.worktrees/$s"
done
_of="$LOCAL_CONFIG/worktrees/app"
printf '%s\n' '# IN PROGRESS' fix/jrb/h fix/jrb/c '' \
  '# OWNER REVIEW' '' '# PROD REVIEW' '' > "$_of"
insec() { awk -v s="# $1" -v r="$2" '/^# /{c=$0} $0==r{f=(c==s)}
  END{exit !f}' "$_of"; }
wt_() { (cd "$_r/.worktrees/$1" && shift && wt "$@") 2>>"$_t/err"; }
heads() { grep '^# ' "$_of" | tr '\n' '|'; }
lin_last() { grep '^lin state' "$FAKE/calls" | tail -1; }

echo '# wt head moves the row into # HEAD'
wt_ h head
check 'row under HEAD' 'insec HEAD fix/jrb/h'
check 'HEAD right after IN PROGRESS' \
  'test "$(heads)" = "# IN PROGRESS|# HEAD|# OWNER REVIEW|# PROD REVIEW|"'
check 'ticket In Progress' 'test "$(lin_last)" = "lin state In Progress ABC-1"'

for cmd in sh rd rt rp ra ip merged 'w8 --on merge:#7' 'sz tomorrow' \
    'rb c' 'fx try it'; do
  : > "$FAKE/calls"
  # shellcheck disable=SC2086
  wt_ h $cmd >/dev/null || true
  check "wt $cmd: stays in HEAD" 'insec HEAD fix/jrb/h'
  check "wt $cmd: ticket In Progress, if moved" \
    '! grep "^lin state" "$FAKE/calls" | grep -qv "In Progress"'
done
check 'one HEAD heading' 'test "$(grep -c "^# HEAD" "$_of")" = 1'

echo '# wt settle (wt-cold) leaves a head in HEAD'
(cd "$_r" && wt settle fix/jrb/h 'PROD REVIEW') 2>>"$_t/err"
check 'stays in HEAD' 'insec HEAD fix/jrb/h'

echo '# a child moves as before (rd joins it to head)'
wt_ c rd
check 'child under OWNER REVIEW' 'insec "OWNER REVIEW" fix/jrb/c'
check 'its ticket Ready to deploy' \
  'test "$(lin_last)" = "lin state Ready to deploy ABC-1"'

echo '# prio never pulls a head into # P0'
check 'HEAD in prio KEEP' 'grep -q "^KEEP = {.HEAD." "$_bin/prio"'

echo '# wt head off: back to IN PROGRESS'
wt_ h head off >/dev/null
check 'row under IN PROGRESS' 'insec "IN PROGRESS" fix/jrb/h'
wt_ h rd
check 'no head: it parks again' 'insec "OWNER REVIEW" fix/jrb/h'

test "$_fail" = 0 || { echo '--- stderr'; cat "$_t/err"; }
exit $_fail
