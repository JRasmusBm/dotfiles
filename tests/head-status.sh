#!/bin/sh
#
# tests/head-status.sh [BIN] — `head-status` sorts a head's children
# into groups from the board, the children's sessions and one gh call;
# a ticket squash-merged into base counts as shipped, a commit whose
# content base lacks and that no child or open PR carries is an
# orphan; selectors pick cards. Temp repo, HOME and LOCAL_CONFIG; gh
# is a fake that prints one GraphQL answer.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(cd "$(mktemp -d /tmp/hst.XXXX)" && pwd -P)"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
export HOME="$_t/home" LOCAL_CONFIG="$_t/cfg" FAKE="$_t/fake"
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
put d.txt 'const leftOver = "never reached base";' \
  'fix(alpha): an extra the PR lost (ABC-4)'
put e.txt 'const liveLine = "merged and deployed";' 'feat(gamma): live (ABC-5)'
put f.txt 'const hungLine = "agent froze mid-turn";' 'feat(delta): hung (ABC-6)'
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
  abc-9-announce; do
  mkdir -p "$_r/.worktrees/$s/.jrb"
  printf '%s\t%s\n' "$s" abc-1-head >> "$_w/app.children"
done
printf '# ABC-3: the ready one\nWhat: shows a ready thing\n' \
  > "$_r/.worktrees/abc-3-ready/.jrb/doc.md"
printf '%s\n' '# P0' feat/me/abc-3-ready feat/me/abc-6-hung \
  feat/me/abc-8-merged '# PROD REVIEW' feat/me/abc-5-live \
  '# TO ANNOUNCE' feat/me/abc-9-announce > "$_w/app"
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
sed "s/@OLD@/$OLD/g" <<'J'
{"data":{"o":{"issueCount":1,"nodes":[{"number":3,"headRefName":"feat/me/abc-3-ready",
"title":"feat(beta): ready to ship (ABC-3)","state":"OPEN",
"isDraft":true,"mergedAt":null,"updatedAt":"2026-12-10T10:00:00Z",
"commits":{"nodes":[{"commit":{"statusCheckRollup":{"state":"PENDING",
"contexts":{"nodes":[{"name":"test","status":"COMPLETED",
"conclusion":"SUCCESS"},{"context":"gated deploy","state":"PENDING"}]}}}}]}}]},

"c0":{"issueCount":4,"nodes":[{"number":8,"headRefName":"feat/me/abc-8-merged",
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
check 'ABC-3 ready to ship (pending status is no running CI)' \
  'grp "READY TO SHIP" | grep -q "ABC-3 .*#3 .*green"'
check 'ABC-3 line says what it does' \
  'grp "READY TO SHIP" | grep -q "the ready one"'
check 'ABC-5 in PROD REVIEW: live, needs check' \
  'grp "LIVE, NEEDS CHECK" | grep -q "ABC-5 .*#12"'
check 'ABC-6 mid-turn 4 days: stalled' \
  'grp STALLED | grep -q "ABC-6 .*mid-turn"'
check 'merged, in neither rp nor ra: stalled' \
  'grp STALLED | grep -q "ABC-8 .*merged, no check"'
check 'TO ANNOUNCE: needs announcement' \
  'grp "NEEDS ANNOUNCEMENT" | grep -q "ABC-9 .*#9"'
check 'wt done child is gone' '! grep -q ABC-7 "$_t/out"'
check 'unticketed commit is an orphan' \
  'grp ORPHANS | grep -q "a stray tweak"'
check 'shipped ticket with a lost commit is an orphan' \
  'grp ORPHANS | grep -q "ABC-4 (#11 merged)"'
check 'ticket with no child nor PR is an orphan' \
  'grp ORPHANS | grep -q "XYZ-3 (no PR)"'
check 'squash-merged ABC-2 counts as shipped' \
  'grep -q "SHIPPED, STILL ON HEAD: 1 " "$_t/out"'
check 'the head ticket is no child' '! grep -q "ABC-1 " "$_t/out"'

head-status abc-3 > "$_t/card" 2>&1
check 'card header from the doc' \
  'grep -q "What: shows a ready thing" "$_t/card"'
check 'card carries the Status line' \
  'grep -q "Status: ready · ship word · jrb" "$_t/card"'
check 'card shows the PR and CI' 'grep -q "PR #3 open draft, green" "$_t/card"'
check 'no overview without --full' '! grep -q "^STALLED" "$_t/card"'
head-status 3 > "$_t/amb" 2>&1 && _rc=0 || _rc=$?
check 'bare 3 is ambiguous, naming both' \
  'test "$_rc" != 0 && grep -q "ABC-3" "$_t/amb" && grep -q "XYZ-3" "$_t/amb"'
head-status 6 > "$_t/six" 2>&1
check 'bare 6 resolves to ABC-6' 'grep -q "^== ABC-6" "$_t/six"'
head-status stalled,ready > "$_t/grp" 2>&1
check 'group selectors, comma-joined' \
  'grep -q "^== ABC-6" "$_t/grp" && grep -q "^== ABC-3" "$_t/grp"'
head-status @beta touches:f.txt > "$_t/at" 2>&1
check '@area and touches:' \
  'grep -q "^== ABC-3" "$_t/at" && grep -q "^== ABC-6" "$_t/at" &&
   test "$(grep -c "^==" "$_t/at")" = 2'
head-status --full abc-5 > "$_t/full" 2>&1
check '--full prints overview and cards' \
  'grep -q "^STALLED" "$_t/full" && grep -q "^== ABC-5" "$_t/full"'
exit $_fail
