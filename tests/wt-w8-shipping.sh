#!/bin/sh
#
# tests/wt-w8-shipping.sh [BIN] — a ship word's wait shows on the board:
# `wt w8 --on merge:#N` parks the row under # SHIPPING (added right
# after # OWNER REVIEW, ticket Ready to deploy), again when the wait
# is already armed, and `wt merged` (merged, or accepted by the ship
# queue) ends the wait and moves the row on: accepted, to # DEPLOYING
# until the deploy lands (`wt deployed`, or `wt w8 done` on the deploy
# wait), then # PROD REVIEW. With a repo head, `wt rd` joins a unit
# off it (refused, one line, when the join is), refuses a child whose
# autoland conflicts or parked it, and parks as is one opted out
# (`wt parent off <why>`).
# Other waits leave the row where it is. Temp repo and LOCAL_CONFIG;
# tmux, Linear, gh and the other neighbours are logging fakes.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(mktemp -d /tmp/wship.XXXX)"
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
git -C "$_r" update-ref refs/remotes/origin/main HEAD
for s in x y z w o; do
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

echo '# wt sh past shipping (read as "show"): refused, row stays'
: > "$FAKE/calls"
wt_ x sh && _rc=0 || _rc=$?
check 'sh refused' 'test "$_rc" != 0'
check 'row stays under PROD REVIEW' 'insec "PROD REVIEW" fix/jrb/x'
check 'ticket untouched' '! grep -q "^lin state" "$FAKE/calls"'
check 'says how to look' 'tail -1 "$_t/err" | grep -q "wt ls"'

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

echo "# an agent's wt rd needs the review ask and the request"
_zd="$_r/.worktrees/z/.jrb/doc.md"
rd_() { : > "$_t/err"; CLAUDECODE=1 wt_ z rd && _rc=0 || _rc=$?; }
refused() { test "$_rc" != 0 && insec SHIPPING fix/jrb/z &&
  test "$(wc -l < "$_t/err")" -eq 1; }
rd_
check 'no doc: refused in one line naming it' \
  'refused && grep -qF "$_zd needs a doc" "$_t/err"'
mkdir -p "${_zd%/*}"
printf '# Z\nNow: x\n\n## Try it\n1. a\n\n## Your review\n- ok?\n\n## Asked\n> do z\n' > "$_zd"
rd_
check 'review not the first section: refused, only that named' \
  'refused && grep -q "Your review" "$_t/err" && ! grep -q "## Asked" "$_t/err"'
printf '# Z\nNow: x\n\n## Your review\n- ok?\n\n## Asked\nto do z\n' > "$_zd"
rd_
check 'request not quoted: refused, only that named' \
  'refused && grep -q "## Asked" "$_t/err" && ! grep -q "## Your" "$_t/err"'
printf '# Z\nNow: x\n\n## Your review\nok?\n- [ ]\n\n## Asked\n> do z\n' > "$_zd"
rd_
check 'review lists nothing: refused, only that named' \
  'refused && grep -q "## Your" "$_t/err" && ! grep -q "## Asked" "$_t/err"'
gsed -n '/^    # ABC-123/,/^    ## Tested/s/^    //p' \
  "${0%/*}/../claude/skills/flow/SKILL.md" > "$_zd"
rd_
check "the skill's template, unfilled: refused, both named" \
  'refused && grep -q "## Your" "$_t/err" && grep -q "## Asked" "$_t/err"'
printf '# Z\r\nNow: \351\r\n\r\n## Your Review:\r\n1) ok?\r\n\r\n## Asked\r\n> do z\r\n' > "$_zd"
rd_
check 'CRLF, other case, a stray byte: parks' \
  'test "$_rc" = 0 && insec "OWNER REVIEW" fix/jrb/z'
wt_ z sh
printf '# Z\nNow: x\n\n## Your review\n- ok?\n\n## Asked\n> do z\n' > "$_zd"
rd_
check 'both there: under OWNER REVIEW' \
  'test "$_rc" = 0 && insec "OWNER REVIEW" fix/jrb/z'
rm -r "${_zd%/*}"
wt_ z sh

echo '# with a head, rd puts the unit on it first'
_cf="$LOCAL_CONFIG/worktrees/app.children"
echo y > "$LOCAL_CONFIG/worktrees/app.head"
git -C "$_r/.worktrees/y" commit -q --allow-empty -m "head work"
rd_
check 'no doc: refused before it joins head' \
  'refused && ! grep -qx z "$_cf"'
wt_ z rd && _rc=0 || _rc=$?
check 'off head: joins it, under OWNER REVIEW' \
  'test "$_rc" = 0 && grep -qx z "$_cf" && insec "OWNER REVIEW" fix/jrb/z'

git -C "$_r/.worktrees/w" reset -q --hard fix/jrb/y
wt_ w sh
: > "$_t/err"
wt_ w rd && _rc=0 || _rc=$?
check 'join refused: one line with its reason, row stays' \
  'test "$_rc" != 0 && insec SHIPPING fix/jrb/w && ! grep -qx w "$_cf" &&
   test "$(wc -l < "$_t/err")" -eq 1 && grep -q "can.t join head y" "$_t/err" &&
   grep -q "rebase --onto" "$_t/err"'

wt_ z sh
_tip="$(git -C "$_r/.worktrees/z" rev-parse HEAD)"
mkdir -p "$XDG_CACHE_HOME/head-status/app"
printf '{"z": {"bad": "%s", "why": "conflict", "sha": "%s", "subj": "z work", "files": ["a.txt"]}}\n' \
  "$_tip" "$_tip" > "$XDG_CACHE_HOME/head-status/app/.landed-y.json"
: > "$_t/err"
wt_ z rd && _rc=0 || _rc=$?
check 'conflicted child: refused in one line naming the fix, row stays' \
  'test "$_rc" != 0 && insec SHIPPING fix/jrb/z &&
   test "$(wc -l < "$_t/err")" -eq 1 && grep -q "conflicts on head y" "$_t/err" &&
   grep -q rerere "$_t/err"'
printf '{"z": {"bad": "%s", "parked": true, "why": "breaks head load", "files": ["a.txt"]}}\n' \
  "$_tip" > "$XDG_CACHE_HOME/head-status/app/.landed-y.json"
: > "$_t/err"
wt_ z rd && _rc=0 || _rc=$?
check 'parked child: refused in one line, row stays' \
  'test "$_rc" != 0 && insec SHIPPING fix/jrb/z &&
   test "$(wc -l < "$_t/err")" -eq 1 && grep -q "parked off head y" "$_t/err"'
printf '{"z": {"tip": "%s"}}\n' "$_tip" \
  > "$XDG_CACHE_HOME/head-status/app/.landed-y.json"
wt_ z rd && _rc=0 || _rc=$?
check 'clean child: under OWNER REVIEW' \
  'test "$_rc" = 0 && insec "OWNER REVIEW" fix/jrb/z'

wt_ o parent off "infra change" >/dev/null
wt_ o rd > "$_t/out" && _rc=0 || _rc=$?
check 'opted out: parks as is, no join, says why' \
  'test "$_rc" = 0 && insec "OWNER REVIEW" fix/jrb/o && ! grep -qx o "$_cf" &&
   grep -q "stays off head y: infra change" "$_t/out"'
printf 'ref-o\t%s\n' "$(printf '%s\t' a b o c d e f g h i)$_r/.worktrees/o" \
  > "$_t/rows"
check 'land dim: off with its reason' \
  'printf "ref-o\n" | WT_REF_ROWS="$_t/rows" head-status dim |
   grep -q "\"state\": \"off\", \"why\": \"infra change\""'
wt_ o parent >/dev/null
check 'joining drops the opt-out' \
  '! grep -q "^o	" "$LOCAL_CONFIG/worktrees/app.offhead"'
rm "$LOCAL_CONFIG/worktrees/app.head" "$_cf"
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
