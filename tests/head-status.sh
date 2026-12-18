#!/bin/sh
#
# tests/head-status.sh [BIN] — `head-status` sorts a head's children
# into groups from the board, git and one gh call;
# a commit squash-merged into base counts as in base; selectors pick
# cards; sync restacks in code (drops in-base commits and orphans, a
# commit no child or open PR carries, under refs/restack/, skips a
# dirty head, tells the child owning a conflicting commit, replays its
# rerere resolution; drops a conflicting commit whose PR merged; only
# orphans: base stays put). Temp repo, HOME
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
mkdir -p "$_r/.jrb" "$HOME"  # no load check: its hook answers clean
printf '#!/bin/sh\ntest "$1" = head-check || exit 1\n' > "$_r/.jrb/wt-hook"
chmod +x "$_r/.jrb/wt-hook"
trust-digest "$_r/.jrb/wt-hook" >> "$HOME/..dev.digests"
printf '.jrb\n' >> "$_r/.git/info/exclude"
export HEAD_STATUS_GATE_WAIT=1 HEAD_STATUS_CHECK_FG=1
git -C "$_r" remote add origin git@github.com:me/app.git
export GIT_SSH_COMMAND=false  # nothing fetches from there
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
echo abc-1-head > "$_w/app.head"
for s in abc-3-ready abc-5-live abc-6-hung abc-7-done abc-8-merged \
  abc-9-announce abc-10-ships abc-20-fresh abc-21-held; do
  mkdir -p "$_r/.worktrees/$s/.jrb"
  printf '%s\n' "$s" >> "$_w/app.children"
done
printf '# ABC-3: the ready one\nWhat: shows a ready thing\nWorkstream: W9\n' \
  > "$_r/.worktrees/abc-3-ready/.jrb/doc.md"
printf '%s\n' '# OWNER REVIEW' feat/me/abc-3-ready '# P0' feat/me/abc-6-hung \
  feat/me/abc-8-merged feat/me/abc-20-fresh '# PROD REVIEW' feat/me/abc-5-live \
  '# TO ANNOUNCE' feat/me/abc-9-announce '# SHIPPING' \
  feat/me/abc-10-ships '# BLOCKED' feat/me/abc-21-held > "$_w/app"
printf 'abc-21-held\tfeat/me/abc-21-held\t\tXYZ-9\n' > "$_w/app.blocked"
printf 'abc-10-ships\tfeat/me/abc-10-ships\t2099-01-02T08:00\tSHIPPING\n' \
  > "$_w/app.snoozed"
printf 'abc-7-done\tfeat/me/abc-7-done\tdeadbeef\t2026-12-01\tDone\n' \
  > "$_w/app.registry"

_old="$(date -u -v-4d +%Y-%m-%dT%H:%M:%S.000Z 2>/dev/null ||
  date -u -d '4 days ago' +%Y-%m-%dT%H:%M:%S.000Z)"
export OLD="$_old"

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
head-status --view > "$_t/out" 2> "$_t/err"
cat "$_t/out"
head-status --view all > "$_t/cards" 2>&1
grp() { grep "^## [A-Z0-9-]* $1: " "$_t/cards"; }
check 'one gh call' 'test "$(grep -c "api graphql" "$FAKE/calls")" = 1'
touch "$FAKE/open-only"
head-status --view > "$_t/out2" 2>&1
rm "$FAKE/open-only"
check 'closed PRs are kept: a run gh gives only open ones says the same' \
  'cmp -s "$_t/out" "$_t/out2"'
check 'ABC-3 waits on the ship word (pending status is no running CI)' \
  'grp "WAITING ON YOU" | grep -q "ABC-3 .*#3 .*green ship word?"'
check 'snoozed under SHIPPING: its ship date' \
  'grp SHIPPING | grep -q "ABC-10 .*ships 2099-01-02T08:00"'
check 'ABC-5 on the board in PROD REVIEW' \
  'grp "PROD REVIEW" | grep -q "ABC-5 .*#12"'
check 'ABC-6: IN PROGRESS from its board row, no stall of its agent' \
  'grp "IN PROGRESS" | grep -q "ABC-6 .*no PR" && ! grep -q stalled "$_t/out"'
check 'merged, in neither rp nor ra: SHIPPING' \
  'grp SHIPPING | grep -q "ABC-8 .*merged, deploying"'
check 'header: head not moved, nothing landed' \
  'head -1 "$_t/out" | grep -q "^abc-1-head: not moved yet; 0 ready to try"'
check 'ABC-9 on the board in TO ANNOUNCE' \
  'grp "TO ANNOUNCE" | grep -q "ABC-9 .*#9"'
check 'wt done child is gone' '! grep -q ABC-7 "$_t/out"'
check 'no ORPHANS, no JUDGMENT DUE, no no-child rows' \
  '! grep -q "^ORPHANS\|^JUDGMENT\|no child" "$_t/out"'

# ABC-3's tip landed: ready to try; ABC-6's moved since it landed.
for s in abc-3-ready abc-6-hung; do
  mv "$_r/.worktrees/$s" "$_t/$s"
  git -C "$_r" worktree add -q -b "feat/me/$s" "$_r/.worktrees/$s" main
  cp -R "$_t/$s/.jrb" "$_r/.worktrees/$s/"
done
_lf="$XDG_CACHE_HOME/head-status/app/.landed-abc-1-head.json"
mkdir -p "${_lf%/*}"
printf '{"abc-3-ready":{"tip":"%s"},"abc-6-hung":{"tip":"0123"}}' \
  "$(git -C "$_r/.worktrees/abc-3-ready" rev-parse HEAD)" > "$_lf"
_ht="$(git -C "$_h" rev-parse HEAD)"
git -C "$_h" update-ref refs/heads/feat/me/abc-1-head HEAD~
git -C "$_h" update-ref -m 'head-status autoland' \
  refs/heads/feat/me/abc-1-head \
  "$_ht"
head-status --view > "$_t/ready" 2>&1
head-status --view -a > "$_t/every" 2>&1
check 'header: when head moved, how many ready and more' \
  'head -1 "$_t/ready" | grep -q \
   "^abc-1-head: moved 0m ago (autoland); 1 ready to try, 1 more on head (-a)$"'
check 'ready: ABC-3 only, what it does' \
  'test "$(sed 1d "$_t/ready" | grep -c "^ [A-Z]")" = 1 &&
   grep -q "^ ABC-3 .*the ready one" "$_t/ready"'
check '-a: ABC-6 too, marked moved' \
  'grep -q "^ ABC-6 .*\[moved\]" "$_t/every" &&
   grep -q "^ ABC-3 " "$_t/every" &&
   ! head -1 "$_t/every" | grep -q "(-a)"'
# Piped: the refs of the rows the text lists, in its order; wt a fake
# minting `wt1:app/<slug>` refs.
mkdir -p "$_t/wtf"
cat > "$_t/wtf/wt" <<'EOF'
#!/bin/sh
case "$1 $*" in
  "ls "*--refs*) sed 's,^,wt1:app/,' "$LOCAL_CONFIG/worktrees/app.children" ;;
  "ref "*) sed 's,^wt1:app/,,' ;;
esac
EOF
chmod +x "$_t/wtf/wt"
PATH="$_t/wtf:$PATH" head-status > "$_t/p1" 2>&1
PATH="$_t/wtf:$PATH" head-status -a > "$_t/p2" 2>&1
PATH="$_t/wtf:$PATH" head-status abc-6 abc-3 > "$_t/p3" 2>&1
check 'piped: the refs of the rows it lists, in order; -a and selectors' \
  'test "$(cat "$_t/p1")" = wt1:app/abc-3-ready &&
   test "$(grep -c . "$_t/p2")" = 2 && grep -qx wt1:app/abc-6-hung "$_t/p2" &&
   test "$(tr "\n" " " < "$_t/p3")" = "wt1:app/abc-6-hung wt1:app/abc-3-ready "'
check 'piped with --view: the text' \
  'PATH="$_t/wtf:$PATH" head-status --view | head -1 | grep -q "ready to try"'
rm "$_lf"
for s in abc-3-ready abc-6-hung; do
  git -C "$_r" worktree remove --force "$_r/.worktrees/$s"
  git -C "$_r" branch -q -D "feat/me/$s"
  mv "$_t/$s" "$_r/.worktrees/$s"
done

head-status --view abc-11 > "$_t/lost" 2>&1
check 'a subject without its ticket takes it from its PR title' \
  'grep -q "^## ABC-11: no live child; 1 head commits" "$_t/lost"'
check 'squash-merged ABC-2 and ABC-4 v1 count as in base' \
  'grep -q "^IN BASE, STILL ON HEAD: 2 commits, code restack: within" \
   "$_t/out"'
check 'the head ticket is no child' '! grep -q "ABC-1 " "$_t/out"'

head-status --view abc-3 > "$_t/card" 2>&1
check 'card header from the doc' \
  'grep -q "What: shows a ready thing" "$_t/card"'
check 'card shows the PR and CI' 'grep -q "PR #3 open draft, green" "$_t/card"'
check 'no overview without --full' '! grep -q "ready to try" "$_t/card"'
head-status --view 3 > "$_t/amb" 2>&1 && _rc=0 || _rc=$?
check 'bare 3 is ambiguous, naming both' \
  'test "$_rc" != 0 && grep -q "ABC-3" "$_t/amb" && grep -q "XYZ-3" "$_t/amb"'
head-status --view 6 > "$_t/six" 2>&1
check 'bare 6 resolves to ABC-6' 'grep -q "^## ABC-6" "$_t/six"'
head-status --view ip,rd > "$_t/grp" 2>&1
check 'group selectors, comma-joined, wt short forms' \
  'grep -q "^## ABC-6" "$_t/grp" && grep -q "^## ABC-3" "$_t/grp"'
head-status --view prod-review to-announce > "$_t/sec" 2>&1
check 'board section names select' \
  'test "$(grep "^## " "$_t/sec" | cut -d" " -f2 | tr "\n" " ")" = \
   "ABC-5 ABC-9 "'
head-status --view @beta touches:f.txt > "$_t/at" 2>&1
check '@area and touches:' \
  'grep -q "^## ABC-3" "$_t/at" && grep -q "^## ABC-6" "$_t/at" &&
   test "$(grep -c "^## " "$_t/at")" = 2'
mkdir -p "$_r/.worktrees/xyz-3-key"
printf 'xyz-3-key\n' >> "$_w/app.children"
head-status --view --full abc-5 > "$_t/full" 2>&1
check '--full prints overview and cards' \
  'grep -q "ready to try" "$_t/full" && grep -q "^## ABC-5" "$_t/full"'
(cd "$_h" && head-status --view --full all) > "$_t/all" 2>&1
_ov="$(awk '/^## /{exit} {print}' "$_t/all")"
check 'all: a card per child, the overview'"'"'s in its order' \
  'test "$(grep "^## " "$_t/all" | cut -d" " -f2 | while read -r x; do
        printf "%s\n" "$_ov" | grep -q "^ $x " && printf "%s " "$x"; done)" = \
   "$(printf "%s\n" "$_ov" | grep -oE "^ [A-Z]+-[0-9]+" | tr -d " " |
      tr "\n" " ")" && test "$(grep -c "^## " "$_t/all")" -gt 5'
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

printf '#!/bin/sh\nprintf "s1\\tbe\\t%%s\\t100\\n" "%s"\n' "$_h" \
  > "$FAKE/bin/tmux"
printf '#!/bin/sh\necho "$DEV_SESSION $*" >> "$FAKE/dev"\n' \
  > "$FAKE/bin/dev"
printf '#!/bin/sh\ncat "$FAKE/ps"\n' > "$FAKE/bin/ps"
chmod +x "$FAKE/bin/tmux" "$FAKE/bin/dev" "$FAKE/bin/ps"
printf '100 1 02:00:00\n101 100 02:00:00\n' > "$FAKE/ps"
printf '#!/bin/sh\ncase "$2" in head-check) exit 0 ;; children) ;;
*) exit 1 ;; esac\necho "$*" >> "$FAKE/hook"\ncat >> "$FAKE/hook.in"
echo "said $*"\necho "failed $*" >&2\n' > "$FAKE/bin/jrb-hook"
chmod +x "$FAKE/bin/jrb-hook"
printf '#!/bin/sh\ngrep -qF "|$2|" "$FAKE/tell" 2>/dev/null && exit 0
printf "%%s|" "$@" >> "$FAKE/tell"; echo >> "$FAKE/tell"
test ! -f "$FAKE/tell-fails"\n' > "$FAKE/bin/wt-tell"
chmod +x "$FAKE/bin/wt-tell"
cat > "$FAKE/bin/notify" <<'EOF2'
#!/bin/sh
printf '%s|' "$NOTIFY_CLASS" "$NOTIFY_CTX" "$NOTIFY_REF" "$PWD" "$@" \
  >> "$FAKE/notify"; echo >> "$FAKE/notify"
EOF2
chmod +x "$FAKE/bin/notify"
_pre="$(git -C "$_h" rev-parse HEAD)"
_orph="$(git -C "$_h" log --format=%H --grep='stray tweak' \
  --grep='lost its tag' --grep='extra the PR lost' origin/main..HEAD)"
WT_SYNC_REPOS="$_r" head-status sync \
  2> "$_t/sync.raw"
_sync=$?
sed -E 's/^[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2} //' \
  "$_t/sync.raw" > "$_t/sync.err"
rm "$FAKE/bin/jrb-hook"
mkdir "$_r/.worktrees/abc-7-old-head"
git -C "$_r" worktree add -q -b other "$_r/.worktrees/abc-12-moved-head"
printf 'abc-12-moved-head\tfeat/me/abc-12-moved-head\n' >> "$_w/app.registry"
for _s in abc-7-old-head abc-12-moved-head; do
  echo "$_s" > "$_w/app.head"
  WT_SYNC_REPOS="$_r" head-status sync 2> "$_t/stale.err" \
    || echo "$_s" >> "$_t/stale.err"
done
echo abc-1-head > "$_w/app.head"
check 'sync runs the children hook for the head' \
  'test "$(cat "$FAKE/hook")" = "$_r children abc-1-head"'
check 'sync hands the hook each child, its group as a selector, then held and why it is not ready to try' \
  'grep -qx "ABC-3	W9	$_r/.worktrees/abc-3-ready	the ready one	\
waiting-on-you	-	moved" "$FAKE/hook.in" &&
   grep -q "^ABC-5	-	.*	prod-review	-	[a-z]*$" "$FAKE/hook.in" &&
   grep -q "^ABC-6	-	.*	in-progress	-	[a-z]*$" "$FAKE/hook.in" &&
   grep -q "^ABC-10	-	.*	shipping	-	[a-z]*$" "$FAKE/hook.in"'
check 'a child with no commit, PR or doc: not-started' \
  'grep -q "^ABC-20	-	.*	not-started	-	[a-z]*$" "$FAKE/hook.in"'
check 'a blocked child: what it is blocked on, last' \
  'grep -q "^ABC-21	-	.*	blocked	XYZ-9	[a-z]*$" "$FAKE/hook.in"'
check 'and a closed child: done' \
  'grep -qx "ABC-7	-	$_r/.worktrees/abc-7-done	-	done	-	-" "$FAKE/hook.in"'
check 'the hook'"'"'s output and errors go to the sync log, by head' \
  'grep -qx "head-status children abc-1-head: said .* children abc-1-head" \
     "$_t/sync.err" &&
   grep -qx "head-status children abc-1-head: failed .* children abc-1-head" \
     "$_t/sync.err"'
check 'each sync log line starts with its date and time' \
  'test -s "$_t/sync.raw" && ! grep -vE \
     "^[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2} " "$_t/sync.raw"'
check 'sync writes --full all to the cache' \
  'cmp -s "$_t/cache/head-status/app/abc-1-head" "$_t/all"'
check 'sync: exit 0, quiet but for the hook and restack' \
  'test $_sync = 0 &&
   ! grep -v "^head-status children \|^head-status restack abc-1-head: " \
     "$_t/sync.err"'
check 'a stale head entry: exit 0, quiet, named in its cache' \
  'test ! -s "$_t/stale.err" &&
   grep -qx "stale head entry: abc-7-old-head has no worktree: drop \
app.head" "$_t/cache/head-status/app/abc-7-old-head"'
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
check 'a source-only move: the running stack stays up, the log says so' \
  '! grep -qs "s1 restart" "$FAKE/dev" &&
   grep -q "^head-status restack .*, s1.s stack kept running$" "$_t/sync.err"'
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
[0-9a-f]+ \(refs/restack/abc-1-head/\), s1.s stack kept running$" "$_t/sync.err"'
head-status --view > "$_t/after" 2>&1
check 'nothing in base left on head' '! grep -q "^IN BASE" "$_t/after"'

git -C "$_r" checkout -q main
printf '%s\n' 'const readyLine = "waits for the word";' > "$_r/b.txt"
printf '%s\n' 'const otherKey = "base wrote it first";' > "$_r/g.txt"
git -C "$_r" add b.txt g.txt
git -C "$_r" commit -q -m 'feat(beta): ready to ship (ABC-3) (#3)'
git -C "$_r" update-ref refs/remotes/origin/main main
_old="$(git -C "$_h" rev-parse HEAD)"
echo dirt >> "$_h/f.txt"
head-status restack --auto
head-status --view > "$_t/dirty" 2>&1
check 'a dirty head is left alone, and says why' \
  'test "$(git -C "$_h" rev-parse HEAD)" = "$_old" &&
   grep -q "^IN BASE, STILL ON HEAD: 1 commits, code restack: skipped \
(uncommitted changes)" "$_t/dirty"'
git -C "$_h" checkout -q f.txt
_x="$(git -C "$_h" log --format=%H --grep=XYZ-3 -1)"
head-status restack --auto
head-status restack --auto
head-status --view > "$_t/told" 2>&1
check 'a conflict parks its child: head moves onto base without it' \
  'test "$(git -C "$_h" merge-base HEAD origin/main)" = \
     "$(git -C "$_r" rev-parse main)" &&
   ! subjs | grep -q "XYZ-3\|ready to ship" &&
   git -C "$_r" rev-parse -q --verify "refs/restack/abc-1-head/$_x" \
     > /dev/null &&
   test -z "$(git -C "$_h" status --porcelain -uno)" &&
   test ! -s "$FAKE/notify"'
check 'the child is told a work order once: rebase with rerere, push' \
  'test "$(grep -c "|park:abc-1-head:xyz-3-key:" "$FAKE/tell")" = 1 &&
   grep "|park:abc-1-head:xyz-3-key:" "$FAKE/tell" |
     grep "rerere.enabled=true rebase origin/main" |
     grep -q "your push is the answer" &&
   grep -q "^OFF HEAD: XYZ-3 since [0-9:]*, told [0-9:]*, not moved: conflict on origin/main" \
     "$_t/told"'

_mb="$(git -C "$_h" merge-base HEAD origin/main)"
git -C "$_r" commit -q --allow-empty -m 'chore: base moves on'
git -C "$_r" update-ref refs/remotes/origin/main main
echo 'const wip = "nobody ships this";' > "$_h/w.txt"
git -C "$_h" add w.txt && git -C "$_h" commit -q -m 'wip: stray again'
echo 'const qrs = "a ticket nobody holds";' > "$_h/q.txt"
git -C "$_h" add q.txt && git -C "$_h" commit -q -m 'feat: q (QRS-1)'
head-status restack --auto 2> "$_t/only.err"
check 'only orphans to drop: dropped, base not pulled in under the rest' \
  '! subjs | grep -q "stray again\|QRS-1" &&
   test "$(git -C "$_h" merge-base HEAD origin/main)" = "$_mb" &&
   test "$(git -C "$_h" rev-parse HEAD)" = "$(git -C "$_h" rev-parse \
     refs/restack/abc-1-head/before~2)" &&
   grep -q "^head-status restack abc-1-head: dropped .* .* (refs/" \
     "$_t/only.err"'

put k.txt 'const kLine = "squashed in";' 'feat: k (ABC-2)'
put m.txt 'const mLine = "head copy";' 'feat: m (ABC-8)'
git -C "$_r" checkout -q main
echo 'const kLine = "squashed in";' > "$_r/k.txt"
echo 'const mLine = "merged copy";' > "$_r/m.txt"
git -C "$_r" add k.txt m.txt
git -C "$_r" commit -q -m 'feat: k and m (#20)'
git -C "$_r" update-ref refs/remotes/origin/main main
head-status restack --auto
check 'a conflict on a merged PR'"'"'s commit: dropped, base kept, no ping' \
  'test "$(git -C "$_h" merge-base HEAD origin/main)" = \
     "$(git -C "$_r" rev-parse main)" &&
   ! subjs | grep -q "ABC-8" &&
   test "$(cat "$_h/m.txt")" = "const mLine = \"merged copy\";" &&
   test ! -s "$FAKE/notify"'

git -C "$_r" commit -q --allow-empty -m 'chore: base moves on again'
git -C "$_r" update-ref refs/remotes/origin/main main
_old="$(git -C "$_h" rev-parse HEAD)"
head-status restack --auto > "$_t/auto.out"
check 'sync'"'"'s restack: head only behind base, inside the hour, stays put' \
  'test "$(git -C "$_h" rev-parse HEAD)" = "$_old" &&
   test ! -s "$_t/auto.out"'
git -C "$_r" commit -q --allow-empty -m 'chore: base moves, not fetched'
git -C "$_r" remote set-url origin "$_r"
head-status restack > "$_t/hand.out"
check 'by hand: fetches base, replays head onto its tip, says so' \
  'test "$(git -C "$_r" rev-parse origin/main)" = \
     "$(git -C "$_r" rev-parse main)" &&
   test "$(git -C "$_h" merge-base HEAD origin/main)" = \
     "$(git -C "$_r" rev-parse main)" &&
   test "$(git -C "$_h" log --format=%s origin/main..HEAD)" = \
     "$(git -C "$_h" log --format=%s main..$_old)" &&
   grep -q "^head-status restack abc-1-head: restacked " "$_t/hand.out"'

# What the running stack does on a move: base gains FILE, head restacks.
moved() {
  : > "$FAKE/dev"
  mkdir -p "$(dirname "$_r/$1")"
  echo "$2" > "$_r/$1"
  git -C "$_r" add -f "$1"
  git -C "$_r" commit -q -m "chore: $1 $2"
  head-status restack > /dev/null 2> "$_t/moved.err"
  head-status --view > "$_t/moved.view" 2>&1
}
says() {
  grep -q "^head-status restack abc-1-head: moved .*, .*$1$" \
    "$_t/moved.err" && grep -q "^last move: .*$1$" "$_t/moved.view"
}
kept() { ! grep -q restart "$FAKE/dev" && says "stack kept running"; }
restarted() {
  grep -qx "s1 restart" "$FAKE/dev" && says "restarting s1's stack ($1)"
}
_bad=''
for _f in src/a.ts src/a.json app/vite.config.ts jest.config.js \
  .env.example docs/package.md; do
  moved "$_f" 1; kept || _bad="$_bad $_f"
done
check 'files the watchers reload keep the stack running' 'test -z "$_bad"'
_bad=''
for _f in web/package.json yarn.lock .yarnrc.yml .nvmrc .env api/.env.local \
  tsconfig.base.json .yarn/patches/x.patch web/.storybook/main.js \
  web/tailwind.config.js; do
  moved "$_f" 1; restarted "$_f" || _bad="$_bad $_f"
done
check 'dependencies, env and tool config restart it, the file named' \
  'test -z "$_bad"'
moved src/a.ts 2
check 'a restart that never took is asked for again by the next move' \
  'restarted web/tailwind.config.js'
printf '100 1 00:00\n101 100 00:00\n' > "$FAKE/ps"
moved src/a.ts 3
check 'once it took, source-only moves keep the stack running' kept
printf '100 1 00:05\n' > "$FAKE/ps"
moved src/a.ts 4
check 'a pane still starting is no dead process' kept
printf '100 1 1-00:00:05\n' > "$FAKE/ps"
moved src/a.ts 5
check 'a dead process restarts the stack' 'restarted "be died"'
head-status restack > "$_t/again.out"
check 'by hand, already on base'"'"'s tip: one line says so' \
  'test "$(wc -l < "$_t/again.out" | tr -d " ")" = 1 &&
   grep -q "^head-status restack abc-1-head: on origin/main.s tip \
([0-9a-f]*), nothing to drop$" "$_t/again.out"'
exit $_fail
