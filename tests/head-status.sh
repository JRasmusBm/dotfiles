#!/bin/sh
#
# tests/head-status.sh [BIN] — `head-status` sorts a head's children
# into groups from the board, the children's sessions and one gh call;
# a commit squash-merged into base counts as in base; selectors pick
# cards; sync restacks in code (drops in-base commits and orphans, a
# commit no child or open PR carries, under refs/restack/, skips a
# dirty head, tells the child owning a conflicting commit, replays its
# rerere resolution; only orphans: base stays put). Temp repo, HOME
# and LOCAL_CONFIG; gh is a fake that prints one GraphQL answer, tmux
# and dev fakes stand in for a running stack.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(cd "$(mktemp -d /tmp/hst.XXXX)" && pwd -P)"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
export HOME="$_t/home" LOCAL_CONFIG="$_t/cfg" FAKE="$_t/fake" \
  XDG_CACHE_HOME="$_t/cache"
mkdir -p "$HOME" "$LOCAL_CONFIG/worktrees" "$FAKE/bin"
export PATH="$FAKE/bin:$_bin:$PATH"
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath \
  GIT_CONFIG_VALUE_0=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t \
  GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

_fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; _fail=1; fi; }

_r="$_t/app"
git init -q -b main "$_r"
git -C "$_r" remote add origin git@github.com:me/app.git
git -C "$_r" commit -q --allow-empty -m init
git -C "$_r" update-ref refs/remotes/origin/main main
git -C "$_r" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
git -C "$_r" worktree add -q -b feat/me/abc-1-head "$_r/.worktrees/abc-1-head"
_h="$_r/.worktrees/abc-1-head"
put() { printf '%s\n' "$2" > "$_h/$1"; git -C "$_h" add "$1"
  git -C "$_h" commit -q -m "$3"; }
put a.txt 'const shippedLine = "squash merged";' 'feat(alpha): one (ABC-2)'
put b.txt 'const readyLine = "waits for the word";' \
  'feat(beta): ready to ship (ABC-3)'
put c.txt 'const strayLine = "nobody ships this";' 'chore: a stray tweak'
put h.txt 'const tagLost = "subject lost its ticket";' 'feat(eps): lost its tag'
put d.txt 'const leftOver = "never reached base";' \
  'fix(alpha): an extra the PR lost (ABC-4)'
put e.txt 'const liveLine = "merged and deployed";' 'feat(gamma): live (ABC-5)'
put f.txt 'const hungLine = "agent froze mid-turn";' 'feat(delta): hung (ABC-6)'
echo 'const readyToo = "ready reuses it";' >> "$_h/f.txt"
git -C "$_h" commit -qam 'fix(beta): ready reuses the hung file (ABC-3)'
put g.txt 'const otherKey = "same number, other team";' \
  'feat(delta): another three (XYZ-3)'

git -C "$_r" checkout -q main
printf '%s\n' 'const shippedLine = "squash merged";' > "$_r/a.txt"
printf '%s\n' 'const liveLine = "merged and deployed";' > "$_r/e.txt"
git -C "$_r" add a.txt e.txt
git -C "$_r" commit -q -m 'feat(alpha): one (ABC-2) (#10)'
git -C "$_r" commit -q --allow-empty -m '[ABC-4] fix(alpha): the PR (#11)'
git -C "$_r" commit -q --allow-empty -m 'feat(gamma): live (ABC-5) (#12)'
git -C "$_r" update-ref refs/remotes/origin/main main

_w="$LOCAL_CONFIG/worktrees"
echo abc-1-head > "$_w/app.heads"
for s in abc-3-ready abc-5-live abc-6-hung abc-7-done abc-8-merged \
  abc-9-announce abc-10-ships abc-20-fresh abc-21-held; do
  mkdir -p "$_r/.worktrees/$s/.jrb"
  printf '%s\t%s\n' "$s" abc-1-head >> "$_w/app.children"
done
printf '# ABC-3: the ready one\nWhat: shows a ready thing\nWorkstream: W9\n' \
  > "$_r/.worktrees/abc-3-ready/.jrb/doc.md"
printf '%s\n' '# P0' feat/me/abc-3-ready feat/me/abc-6-hung \
  feat/me/abc-8-merged feat/me/abc-20-fresh '# PROD REVIEW' feat/me/abc-5-live \
  '# TO ANNOUNCE' feat/me/abc-9-announce '# SHIPPING' \
  feat/me/abc-10-ships '# BLOCKED' feat/me/abc-21-held > "$_w/app"
printf 'abc-21-held\tfeat/me/abc-21-held\t\tXYZ-9\n' > "$_w/app.blocked"
printf 'abc-10-ships\tfeat/me/abc-10-ships\t2099-01-02T08:00\tSHIPPING\n' \
  > "$_w/app.snoozed"
printf 'abc-7-done\tfeat/me/abc-7-done\tdeadbeef\t2026-12-01\tDone\n' \
  > "$_w/app.registry"

jsonl() {
  _d="$HOME/.claude/projects/$(printf '%s' "$_r/.worktrees/$1" |
    tr '/.' '--')"
  mkdir -p "$_d"
  printf '%s\n' "$2" > "$_d/s.jsonl"
}
_old="$(date -u -v-4d +%Y-%m-%dT%H:%M:%S.000Z 2>/dev/null ||
  date -u -d '4 days ago' +%Y-%m-%dT%H:%M:%S.000Z)"
export OLD="$_old"
_now="$(date -u +%Y-%m-%dT%H:%M:%S.000Z)"
jsonl abc-3-ready '{"type":"user","timestamp":"'"$_now"'","message":{"content":"go"}}
{"type":"assistant","timestamp":"'"$_now"'","message":{"stop_reason":"end_turn","content":[{"type":"text","text":"Done.\nStatus: ready · ship word · jrb"}]}}'
jsonl abc-6-hung '{"type":"user","timestamp":"'"$_old"'","message":{"content":"go"}}
{"type":"assistant","timestamp":"'"$_old"'","message":{"stop_reason":"tool_use","content":[{"type":"tool_use"}]}}'

cat > "$FAKE/bin/gh" <<'EOF'
#!/bin/sh
echo "gh $*" >> "$FAKE/calls"
_c=cat
test ! -f "$FAKE/open-only" || _c="jq -c {data:{o:.data.o}}"
sed "s/@OLD@/$OLD/g" <<'J' | $_c
{"data":{"o":{"issueCount":1,"nodes":[{"number":3,"headRefName":"feat/me/abc-3-ready",
"title":"feat(beta): ready to ship (ABC-3)","state":"OPEN",
"isDraft":true,"mergedAt":null,"updatedAt":"2026-12-10T10:00:00Z",
"commits":{"nodes":[{"commit":{"statusCheckRollup":{"contexts":{
"checkRunCountsByState":[{"state":"SUCCESS","count":1},
{"state":"FAILURE","count":0}],
"statusContextCountsByState":[{"state":"PENDING","count":1}]}}}}]}}]},

"c0":{"issueCount":5,"nodes":[{"number":13,
"headRefName":"feat/me/abc-11-tag","title":"[ABC-11] feat(eps): lost its tag",
"state":"MERGED","isDraft":false,"mergedAt":"2026-12-09T09:00:00Z",
"updatedAt":"2026-12-09T09:00:00Z"},{"number":8,"headRefName":"feat/me/abc-8-merged",
"title":"x (ABC-8)","state":"MERGED","isDraft":false,"mergedAt":"@OLD@",
"updatedAt":"@OLD@"},{"number":9,"headRefName":"feat/me/abc-9-announce",
"title":"y (ABC-9)","state":"MERGED","isDraft":false,"mergedAt":"@OLD@",
"updatedAt":"@OLD@"},{"number":12,"headRefName":"feat/me/abc-5-live",
"title":"feat(gamma): live (ABC-5)","state":"MERGED","isDraft":false,
"mergedAt":"2026-12-10T09:00:00Z","updatedAt":"2026-12-10T09:00:00Z"},
{"number":11,"headRefName":"fix/me/abc-4-extra","title":"[ABC-4] fix(alpha): the PR",
"state":"MERGED","isDraft":false,"mergedAt":"2026-12-09T09:00:00Z",
"updatedAt":"2026-12-09T09:00:00Z"}]}}}
J
EOF
chmod +x "$FAKE/bin/gh"

cd "$_h" || exit 1
head-status > "$_t/out" 2> "$_t/err"
cat "$_t/out"
grp() { awk -v g="$1" '/^[A-Z]/ { on = index($0, g) == 1 } on' "$_t/out"; }
check 'one gh call' 'test "$(grep -c "api graphql" "$FAKE/calls")" = 1'
touch "$FAKE/open-only"
head-status > "$_t/out2" 2>&1
rm "$FAKE/open-only"
check 'closed PRs are kept: a run gh gives only open ones says the same' \
  'cmp -s "$_t/out" "$_t/out2"'
check 'ABC-3 waits on the ship word (pending status is no running CI)' \
  'grp "WAITING ON YOU" | grep -q "ABC-3 .*#3 .*green ship word?"'
check 'ABC-3 line says what it does' \
  'grp "WAITING ON YOU" | grep -q "the ready one"'
check 'snoozed under SHIPPING: its ship date' \
  'grp SHIPPING | grep -q "ABC-10 .*ships 2099-01-02T08:00"'
check 'ABC-5 on the board in PROD REVIEW' \
  'grp "PROD REVIEW" | grep -q "ABC-5 .*#12"'
check 'ABC-6 mid-turn 4 days: IN PROGRESS, annotated stalled' \
  'grp "IN PROGRESS" | grep -q "ABC-6 .*working  \[stalled: mid-turn"'
check 'merged, in neither rp nor ra: SHIPPING, annotated stalled' \
  'grp SHIPPING | grep -q "ABC-8 .*\[stalled: merged, no check"'
check 'no STALLED group' '! grep -q "^STALLED" "$_t/out"'
check 'ABC-9 on the board in TO ANNOUNCE' \
  'grp "TO ANNOUNCE" | grep -q "ABC-9 .*#9"'
check 'wt done child is gone' '! grep -q ABC-7 "$_t/out"'
check 'no ORPHANS, no JUDGMENT DUE, no no-child rows' \
  '! grep -q "^ORPHANS\|^JUDGMENT\|no child" "$_t/out"'
head-status abc-11 > "$_t/lost" 2>&1
check 'a subject without its ticket takes it from its PR title' \
  'grep -q "^## ABC-11: no live child; 1 head commits" "$_t/lost"'
check 'squash-merged ABC-2 and ABC-4 v1 count as in base' \
  'grep -q "^IN BASE, STILL ON HEAD: 2 commits, code restack: within" \
   "$_t/out"'
check 'the head ticket is no child' '! grep -q "ABC-1 " "$_t/out"'

head-status abc-3 > "$_t/card" 2>&1
check 'card header from the doc' \
  'grep -q "What: shows a ready thing" "$_t/card"'
check 'card carries the Status line' \
  'grep -q "Status: ready · ship word · jrb" "$_t/card"'
check 'card shows the PR and CI' 'grep -q "PR #3 open draft, green" "$_t/card"'
check 'no overview without --full' '! grep -q "^SHIPPING" "$_t/card"'
head-status 3 > "$_t/amb" 2>&1 && _rc=0 || _rc=$?
check 'bare 3 is ambiguous, naming both' \
  'test "$_rc" != 0 && grep -q "ABC-3" "$_t/amb" && grep -q "XYZ-3" "$_t/amb"'
head-status 6 > "$_t/six" 2>&1
check 'bare 6 resolves to ABC-6' 'grep -q "^## ABC-6" "$_t/six"'
head-status stalled,rd > "$_t/grp" 2>&1
check 'group selectors, comma-joined, wt short forms' \
  'grep -q "^## ABC-6" "$_t/grp" && grep -q "^## ABC-3" "$_t/grp"'
head-status prod-review to-announce > "$_t/sec" 2>&1
check 'board section names select' \
  'test "$(grep "^## " "$_t/sec" | cut -d" " -f2 | tr "\n" " ")" = \
   "ABC-5 ABC-9 "'
head-status @beta touches:f.txt > "$_t/at" 2>&1
check '@area and touches:' \
  'grep -q "^## ABC-3" "$_t/at" && grep -q "^## ABC-6" "$_t/at" &&
   test "$(grep -c "^## " "$_t/at")" = 2'
printf 'abc-6-hung\tabc-1-head\t%s\tblocked\tClaude: x\tneeds permission
abc-3-ready\tabc-1-head\t1000\tfail\tClaude: x\tseen already
abc-3-ready\tother-head\t%s\tfail\tClaude: x\tanother head\n' \
  "$(date +%s)" "$(date +%s)" > "$_w/app.pings"
head-status > "$_t/ping" 2>&1
head-status abc-6 > "$_t/pingc" 2>&1
check "a child's ping waits on the head, even mid-turn" \
  'awk "/^[A-Z]/ { on = index(\$0, \"WAITING ON YOU\") == 1 } on" \
   "$_t/ping" | grep -q "ABC-6 .*ping blocked: needs permission"'
check 'and its card shows it' \
  'grep -q "ping blocked .* ago: Claude: x: needs permission" "$_t/pingc"'
check "one its session moved past, or another head's, is gone" \
  '! grep -q "seen already\|another head" "$_t/ping"'
rm "$_w/app.pings"
printf 'abc-6-hung\tabc-1-head\t%s\treport\tdone\tgreen, jrb tries it
abc-5-live\tabc-1-head\t%s\treport\tlive\tdeployed fine\n' \
  "$(date +%s)" "$(date +%s)" > "$_w/app.pings"
HEAD_STATUS_SYNC=1 head-status > "$_t/rep0" 2>&1
head-status > "$_t/rep1" 2>&1
head-status > "$_t/rep2" 2>&1
head-status abc-5 > "$_t/repc" 2>&1
check "a child's report to head shows under REPORTS" \
  'awk "/^[A-Z]/ { on = index(\$0, \"REPORTS\") == 1 } on" "$_t/rep1" \
   | grep -q "ABC-5 .*live: deployed fine"'
check 'one naming him waits on the head, even mid-turn' \
  'awk "/^[A-Z]/ { on = index(\$0, \"WAITING ON YOU\") == 1 } on" \
   "$_t/rep1" | grep -q "ABC-6 .*report: green, jrb tries it"'
check 'one without an ask does not' \
  '! awk "/^[A-Z]/ { on = index(\$0, \"WAITING ON YOU\") == 1 } on" \
   "$_t/rep1" | grep -q "ABC-5"'
check 'sync leaves them unread; the next overview has read them' \
  'grep -q "^REPORTS" "$_t/rep0" && ! grep -q "^REPORTS" "$_t/rep2" &&
   ! grep -q "report: green" "$_t/rep2"'
check 'its card keeps the newest' \
  'grep -q "^  report .* ago: live: deployed fine" "$_t/repc"'
rm "$_w/app.pings"
mkdir -p "$_r/.worktrees/xyz-3-key"
printf 'xyz-3-key\tabc-1-head\n' >> "$_w/app.children"
head-status --full abc-5 > "$_t/full" 2>&1
check '--full prints overview and cards' \
  'grep -q "^SHIPPING" "$_t/full" && grep -q "^## ABC-5" "$_t/full"'
(cd "$_h" && head-status --full all) > "$_t/all" 2>&1
_ov="$(awk '/^## /{exit} {print}' "$_t/all")"
check 'all: a card per overview child, in overview order' \
  'test "$(grep "^## " "$_t/all" | cut -d" " -f2 | tr "\n" " ")" = \
   "$(printf "%s\n" "$_ov" | grep -oE "\b[A-Z]+-[0-9]+\b" |
      awk "!s[\$0]++" | while read -r x; do
        grep -q "^## $x " "$_t/all" && printf "%s " "$x"; done)"'
others() { awk '/^## / { t = $2; next } t { s = $0
  while (match(s, /[A-Z]+-[0-9]+/)) { x = substr(s, RSTART, RLENGTH)
    if (x != t) print x; s = substr(s, RSTART + RLENGTH) } }' "$1"; }
check 'cards name other tickets by bare number' \
  'grep -A30 "^## ABC-3 " "$_t/all" | grep -q "shares files with: 6 (" &&
   test -z "$(others "$_t/all")"'
# `*` with iskeyword+=-: from the overview, an ID's next whole-word
# match is its card header.
_jump=ok
for _x in $(grep "^## " "$_t/all" | cut -d" " -f2); do
  _n="$(awk -v x="$_x" 'f && match($0, "(^|[^A-Za-z0-9_-])" x \
    "([^A-Za-z0-9_-]|$)") { print; exit } /^## / { f = 1;
    if (index($0, "## " x " ") == 1) { print; exit } }' "$_t/all")"
  case "$_n" in "## $_x "*) ;; *) _jump="$_x: $_n" ;; esac
done
check '* on an overview ID lands on its card' 'test "$_jump" = ok'

printf '#!/bin/sh\nprintf "s1\\tbe\\t%%s\\n" "%s"\n' "$_h" \
  > "$FAKE/bin/tmux"
printf '#!/bin/sh\necho "$DEV_SESSION $*" >> "$FAKE/dev"\n' \
  > "$FAKE/bin/dev"
chmod +x "$FAKE/bin/tmux" "$FAKE/bin/dev"
mkdir "$_r/.worktrees/abc-7-old-head"
echo abc-7-old-head >> "$_w/app.heads"
git -C "$_r" worktree add -q -b other "$_r/.worktrees/abc-12-moved-head"
echo abc-12-moved-head >> "$_w/app.heads"
printf 'abc-12-moved-head\tfeat/me/abc-12-moved-head\n' >> "$_w/app.registry"
printf '#!/bin/sh\necho "$*" >> "$FAKE/hook"\ncat >> "$FAKE/hook.in"
echo "said $*"\necho "failed $*" >&2\n' > "$FAKE/bin/jrb-hook"
chmod +x "$FAKE/bin/jrb-hook"
printf '#!/bin/sh\nprintf "%%s|" "$@" >> "$FAKE/tell"; echo >> "$FAKE/tell"
test ! -f "$FAKE/tell-fails"\n' > "$FAKE/bin/wt-tell"
chmod +x "$FAKE/bin/wt-tell"
_pre="$(git -C "$_h" rev-parse HEAD)"
_orph="$(git -C "$_h" log --format=%H --grep='stray tweak' \
  --grep='lost its tag' --grep='extra the PR lost' origin/main..HEAD)"
WT_SYNC_REPOS="$_r" head-status sync \
  2> "$_t/sync.err"
_sync=$?
rm "$FAKE/bin/jrb-hook"
check 'sync runs the children hook, live heads only' \
  'test "$(cat "$FAKE/hook")" = "$_r children abc-1-head"'
check 'sync hands the hook each child, its group as a selector last' \
  'grep -qx "ABC-3	W9	$_r/.worktrees/abc-3-ready	the ready one	\
waiting-on-you	-" "$FAKE/hook.in" &&
   grep -q "^ABC-5	-	.*	prod-review	-$" "$FAKE/hook.in" &&
   grep -q "^ABC-6	-	.*	in-progress	-$" "$FAKE/hook.in" &&
   grep -q "^ABC-10	-	.*	shipping	-$" "$FAKE/hook.in"'
check 'a child with no commit, PR or doc: not-started' \
  'grep -q "^ABC-20	-	.*	not-started	-$" "$FAKE/hook.in"'
check 'a blocked child: what it is blocked on, last' \
  'grep -q "^ABC-21	-	.*	blocked	XYZ-9$" "$FAKE/hook.in"'
check 'and a closed child: done' \
  'grep -qx "ABC-7	-	$_r/.worktrees/abc-7-done	-	done	-" "$FAKE/hook.in"'
check 'the hook'"'"'s output and errors go to the sync log, by head' \
  'grep -qx "head-status children abc-1-head: said .* children abc-1-head" \
     "$_t/sync.err" &&
   grep -qx "head-status children abc-1-head: failed .* children abc-1-head" \
     "$_t/sync.err"'
check 'sync writes --full all to the cache' \
  'cmp -s "$_t/cache/head-status/app/abc-1-head" "$_t/all"'
check 'a stale head entry: exit 0, quiet, named in its cache' \
  'test $_sync = 0 &&
   ! grep -v "^head-status children \|^head-status restack abc-1-head: " \
     "$_t/sync.err" &&
   grep -qx "stale head entry: abc-7-old-head has no worktree: drop it from \
app.heads" "$_t/cache/head-status/app/abc-7-old-head"'
check 'a head entry whose worktree moved branch: says so, not "drop it"' \
  'grep -qx "stale head entry: abc-12-moved-head: worktree is on other, \
not its head branch feat/me/abc-12-moved-head: \`wt head off\` there if \
done" "$_t/cache/head-status/app/abc-12-moved-head"'

subjs() { git -C "$_h" log --format=%s origin/main..HEAD; }
check 'sync restacks in code: the in-base commits are gone' \
  '! subjs | grep -q "(ABC-2)\|(ABC-5)" &&
   test "$(subjs | wc -l | tr -d " ")" = 4 &&
   test "$(git -C "$_h" merge-base HEAD origin/main)" = \
     "$(git -C "$_r" rev-parse main)" &&
   test -z "$(git -C "$_h" status --porcelain -uno)"'
check 'the rest keep their authors' \
  'test "$(git -C "$_h" log -1 --format=%an)" = t'
for _i in 1 2 3 4 5 6 7 8 9 10; do
  test -s "$FAKE/dev" && break; sleep 0.2; done
check 'the running stack restarts' 'grep -qx "s1 restart" "$FAKE/dev"'
check 'an unticketed orphan is dropped' '! subjs | grep -q "stray tweak"'
check 'tickets with no live child nor open PR are dropped (ABC-4, ABC-11)' \
  '! subjs | grep -q "extra the PR lost\|lost its tag" &&
   subjs | grep -q "(XYZ-3)"'
_rs() { git -C "$_r" for-each-ref --format='%(objectname) %(refname)' \
  refs/restack/abc-1-head/; }
check 'each dropped orphan and the old tip stay under refs/restack/' \
  '_rs | grep -qx "$_pre refs/restack/abc-1-head/before" &&
   for _o in $_orph; do
     _rs | grep -qx "$_o refs/restack/abc-1-head/$_o" || exit 1; done &&
   test "$(_rs | wc -l | tr -d " ")" = 4'
check 'one log line names the drop' \
  'test "$(grep -c "^head-status restack abc-1-head: dropped " \
     "$_t/sync.err")" = 1 &&
   grep -qE "^head-status restack abc-1-head: dropped [0-9a-f]+ [0-9a-f]+ \
[0-9a-f]+ \(refs/restack/abc-1-head/\)$" "$_t/sync.err"'
head-status > "$_t/after" 2>&1
check 'nothing in base left on head' '! grep -q "^IN BASE" "$_t/after"'

git -C "$_r" checkout -q main
printf '%s\n' 'const readyLine = "waits for the word";' > "$_r/b.txt"
printf '%s\n' 'const otherKey = "base wrote it first";' > "$_r/g.txt"
git -C "$_r" add b.txt g.txt
git -C "$_r" commit -q -m 'feat(beta): ready to ship (ABC-3) (#3)'
git -C "$_r" update-ref refs/remotes/origin/main main
_old="$(git -C "$_h" rev-parse HEAD)"
echo dirt >> "$_h/f.txt"
head-status restack
head-status > "$_t/dirty" 2>&1
check 'a dirty head is left alone, and says why' \
  'test "$(git -C "$_h" rev-parse HEAD)" = "$_old" &&
   grep -q "^IN BASE, STILL ON HEAD: 1 commits, code restack: skipped \
(uncommitted changes)" "$_t/dirty"'
git -C "$_h" checkout -q f.txt
touch "$FAKE/tell-fails"
head-status restack
head-status > "$_t/conflict" 2>&1
rm "$FAKE/tell-fails"
check 'a conflict whose tell fails leaves head, retries next minute' \
  'test "$(git -C "$_h" rev-parse HEAD)" = "$_old" &&
   test -z "$(git -C "$_h" status --porcelain -uno)" &&
   grep -q "^IN BASE, STILL ON HEAD: 1 commits, code restack: waits on \
XYZ-3 (conflict in [0-9a-f]*, tell failed, retries every minute)" \
     "$_t/conflict"'
head-status restack
head-status restack
head-status > "$_t/told" 2>&1
check 'a conflict tells the child that owns the commit, once' \
  'test "$(wc -l < "$FAKE/tell" | tr -d " ")" = 2 &&
   grep -q "^$_r/.worktrees/xyz-3-key|restack:abc-1-head:[0-9a-f]*|" \
     "$FAKE/tell" && grep -q "(g.txt).*rerere.enabled=true rebase" \
     "$FAKE/tell" &&
   grep -q "^IN BASE, STILL ON HEAD: 1 commits, code restack: waits on \
XYZ-3 (conflict in [0-9a-f]*, told)" "$_t/told"'

_x="$(git -C "$_h" log --format=%H --grep=XYZ-3 -1)"
git -C "$_r" worktree add -q --detach "$_t/scratch" origin/main
git -C "$_t/scratch" -c rerere.enabled=true cherry-pick "$_x" \
  > /dev/null 2>&1
echo 'const otherKey = "both, resolved";' > "$_t/scratch/g.txt"
git -C "$_t/scratch" add g.txt
git -C "$_t/scratch" -c rerere.enabled=true commit -q --no-edit \
  > /dev/null 2>&1
git -C "$_r" worktree remove --force "$_t/scratch"
head-status restack
check 'its resolution, recorded by rerere, replays head' \
  'test "$(git -C "$_h" merge-base HEAD origin/main)" = \
     "$(git -C "$_r" rev-parse main)" &&
   test "$(cat "$_h/g.txt")" = "const otherKey = \"both, resolved\";" &&
   ! subjs | grep -q "ready to ship" &&
   ! git -C "$_r" worktree list | grep -q head-restack-'

_mb="$(git -C "$_h" merge-base HEAD origin/main)"
git -C "$_r" commit -q --allow-empty -m 'chore: base moves on'
git -C "$_r" update-ref refs/remotes/origin/main main
echo 'const wip = "nobody ships this";' > "$_h/w.txt"
git -C "$_h" add w.txt && git -C "$_h" commit -q -m 'wip: stray again'
echo 'const qrs = "a ticket nobody holds";' > "$_h/q.txt"
git -C "$_h" add q.txt && git -C "$_h" commit -q -m 'feat: q (QRS-1)'
head-status restack 2> "$_t/only.err"
check 'only orphans to drop: dropped, base not pulled in under the rest' \
  '! subjs | grep -q "stray again\|QRS-1" &&
   test "$(git -C "$_h" merge-base HEAD origin/main)" = "$_mb" &&
   test "$(git -C "$_h" rev-parse HEAD)" = "$(git -C "$_h" rev-parse \
     refs/restack/abc-1-head/before~2)" &&
   grep -q "^head-status restack abc-1-head: dropped .* .* (refs/" \
     "$_t/only.err"'
exit $_fail
