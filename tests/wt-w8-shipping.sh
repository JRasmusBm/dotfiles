#!/bin/sh
#
# tests/wt-w8-shipping.sh [BIN] — a ship word's wait shows on the board:
# `wt w8 --on merge:#N` parks the row under # SHIPPING (added right
# after # OWNER REVIEW, ticket Ready to deploy), again when the wait
# is already armed, and `wt merged` (merged, or accepted by the ship
# queue) ends the wait and moves the row on: accepted, to # DEPLOYING
# until the deploy lands (`wt deployed`, or `wt w8 done` on the deploy
# wait), then # PROD REVIEW. With a repo head, `wt rd` refuses a unit
# off it.
# Other waits leave the row where it is. Temp repo and LOCAL_CONFIG;
# tmux, Linear, gh and the other neighbours are logging fakes.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(mktemp -d /tmp/wship.XXXX)"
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
echo 'exit 1' >> "$FAKE/bin/wt-tell"
echo 'exit 1' >> "$FAKE/bin/pr-push-check"
# The ship queue accepted the PR when $FAKE/ship exists.
echo 'test "$2" = verdict && test -f "$FAKE/ship" && echo accepted; exit 0' \
  >> "$FAKE/bin/jrb-hook"
echo 'case "$*" in *"--state all"*) echo 7 ;; esac' >> "$FAKE/bin/gh"
export PATH="$FAKE/bin:$_bin:$PATH"
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath \
  GIT_CONFIG_VALUE_0=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t \
  GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

_fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; _fail=1; fi; }

git init -q -b main "$_t/app"
_r="$_t/app"
git -C "$_r" commit -q --allow-empty -m init
for s in x y z; do
  git -C "$_r" worktree add -q -b "fix/jrb/$s" "$_r/.worktrees/$s"
done
_of="$LOCAL_CONFIG/worktrees/app"
_wf="$LOCAL_CONFIG/worktrees/app.waiting"
printf '%s\n' '# IN PROGRESS' fix/jrb/x fix/jrb/y fix/jrb/z '' \
  '# OWNER REVIEW' fix/jrb/r '' '# PROD REVIEW' '' '# BLOCKED' \
  > "$_of"
insec() { awk -v s="# $1" -v r="$2" '/^# /{c=$0} $0==r{f=(c==s)}
  END{exit !f}' "$_of"; }
wt_() { (cd "$_r/.worktrees/$1" && shift && wt "$@") 2>>"$_t/err"; }
heads() { grep '^# ' "$_of" | tr '\n' '|'; }
waits() { awk -F '\t' -v s="$1" '$1 == s { print $7 }' "$_wf"; }

echo '# w8 --on merge parks under SHIPPING'
wt_ x w8 --on merge:#7 && _rc=0 || _rc=$?
check 'w8 passes' 'test "$_rc" = 0'
check 'row under SHIPPING' 'insec SHIPPING fix/jrb/x'
check 'SHIPPING right after OWNER REVIEW' \
  'test "$(heads)" = "# IN PROGRESS|# OWNER REVIEW|# SHIPPING|# PROD REVIEW|# BLOCKED|"'
check 'OWNER REVIEW row stays' 'insec "OWNER REVIEW" fix/jrb/r'
check 'ticket Ready to deploy' \
  'grep -q "^lin state Ready to deploy ABC-1" "$FAKE/calls"'
check 'waits on the merge' 'test "$(waits x)" = "merge:#7"'

echo '# a second shipping row joins the section'
wt_ y w8 --on merge:#8
check 'row under SHIPPING' 'insec SHIPPING fix/jrb/y'
check 'one SHIPPING heading' 'test "$(grep -c "^# SHIPPING" "$_of")" = 1'

echo '# armed wait, row elsewhere: the same w8 moves it'
gsed -i '/^fix\/jrb\/x$/d' "$_of"
printf '%s\n' fix/jrb/x >> "$_of"
check 'row under BLOCKED first' 'insec BLOCKED fix/jrb/x'
wt_ x w8 --on merge:#7
check 'row back under SHIPPING' 'insec SHIPPING fix/jrb/x'
check 'wait kept' 'test "$(waits x)" = "merge:#7"'

echo '# other waits leave the row'
: > "$FAKE/calls"
wt_ z w8 --on deploy:#9
wt_ z w8 --on ci:#9
wt_ z w8 30m "the backfill"
check 'row still IN PROGRESS' 'insec "IN PROGRESS" fix/jrb/z'
check 'no Linear move' '! grep -q "^lin state" "$FAKE/calls"'
wt_ z w8 --on deploy:#9
wt_ z w8 done
check 'deploy wait ends on w8 done' 'test -z "$(waits z)"'

echo '# accepted by the ship queue: DEPLOYING, waits on the deploy'
touch "$FAKE/ship"
wt_ x merged
check 'row under DEPLOYING' 'insec DEPLOYING fix/jrb/x'
check 'DEPLOYING between SHIPPING and PROD REVIEW' \
  'heads | grep -q "# SHIPPING|# DEPLOYING|# PROD REVIEW|"'
check 'merge wait ended, deploy wait on' 'test "$(waits x)" = "deploy:#7"'
check 'ticket Needs live verification' \
  'grep -q "^lin state Needs live verification ABC-1" "$FAKE/calls"'
wt_ x merged
check 'merged again: stays under DEPLOYING' 'insec DEPLOYING fix/jrb/x'

echo '# the deploy lands (wt-eta): PROD REVIEW, the wait stays'
(cd "$_r" && wt deployed x) 2>>"$_t/err"
check 'row under PROD REVIEW' 'insec "PROD REVIEW" fix/jrb/x'
check 'deploy wait kept for the tell' 'test "$(waits x)" = "deploy:#7"'
(cd "$_r" && wt deployed z) 2>>"$_t/err"
check 'deployed elsewhere: a no-op' 'insec "IN PROGRESS" fix/jrb/z'

echo '# w8 done on the deploy wait: DEPLOYING to PROD REVIEW'
gsed -i '/^fix\/jrb\/x$/d' "$_of"
gsed -i 's/^# DEPLOYING$/&\nfix\/jrb\/x/' "$_of"
check 'row back under DEPLOYING' 'insec DEPLOYING fix/jrb/x'
wt_ x w8 done
check 'row under PROD REVIEW' 'insec "PROD REVIEW" fix/jrb/x'
check 'wait ended' 'test -z "$(waits x)"'

echo '# merged, nothing deploys it: SHIPPING'
rm "$FAKE/ship"
wt_ y merged
check 'row stays under SHIPPING' 'insec SHIPPING fix/jrb/y'
check 'no wait left' 'test -z "$(waits y)"'

echo '# wt rd parks under OWNER REVIEW, wt sh under SHIPPING'
wt_ z rd
check 'rd: row under OWNER REVIEW' 'insec "OWNER REVIEW" fix/jrb/z'
wt_ z sh
check 'sh: row under SHIPPING' 'insec SHIPPING fix/jrb/z'

echo '# with a head, rd parks only a unit on it'
echo y > "$LOCAL_CONFIG/worktrees/app.head"
: > "$_t/err"
wt_ z rd && _rc=0 || _rc=$?
check 'off head: refused in one line, row stays' \
  'test "$_rc" != 0 && insec SHIPPING fix/jrb/z &&
   test "$(wc -l < "$_t/err")" -eq 1 && grep -q "wt parent" "$_t/err"'
echo z > "$LOCAL_CONFIG/worktrees/app.children"
wt_ z rd
check 'its child: under OWNER REVIEW' 'insec "OWNER REVIEW" fix/jrb/z'
rm "$LOCAL_CONFIG/worktrees/app.head" "$LOCAL_CONFIG/worktrees/app.children"
wt_ z sh

echo '# snoozed while SHIPPING: the row stays, the date shows'
wt_ z sz tomorrow
check 'row still under SHIPPING' 'insec SHIPPING fix/jrb/z'
check 'snooze recorded' \
  'awk -F "\t" "\$1 == \"z\" && \$4 == \"SHIPPING\"" \
    "$_of.snoozed" | grep -q .'
check 'badge reads shipping <date>' \
  '(cd "$_r/.worktrees/z" && wt-badge) | grep -q "shipping [0-9]"'

test "$_fail" = 0 && { echo "all passed"; exit 0; }
cat "$_t/err"
exit 1
