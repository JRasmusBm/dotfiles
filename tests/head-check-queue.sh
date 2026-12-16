#!/bin/sh
#
# tests/head-check-queue.sh [BIN] — head moves while a load check runs:
# autoland lands at once, one check runs per head (detached), steady
# pushes never restart or stop it, and once it ends only head's newest
# tip is checked next. An older tip's errors, arriving after head moved,
# park the child they come from when its commits are still on head as
# checked (head's current tip replayed without it, later landings
# kept), leave one that pushed since to the next check, and never move
# head back: errors nobody owns keep head as it is, told until a check
# of its tip has none. A hand commit on head is never undone, a merge
# commit never replayed away. `restack-check OLD NEW` still checks.
# Temp repo, HOME and LOCAL_CONFIG; notify, wt-tell and gh faked; the
# hook a trusted fake (as tests/head-load-gate.sh's) that hangs while
# $FAKE/hang exists.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(cd "$(mktemp -d /tmp/hcq.XXXX)" && pwd -P)"
test -n "${KEEP:-}" || trap 'rm -f "$FAKE/hang"; sleep 0.5; rm -rf "$_t"' EXIT
export HOME="$_t/home" LOCAL_CONFIG="$_t/cfg" XDG_CACHE_HOME="$_t/cache" \
  FAKE="$_t/fake"
mkdir -p "$HOME" "$LOCAL_CONFIG/worktrees" "$FAKE/bin"
export PATH="$FAKE/bin:$_bin:$PATH"
cat > "$FAKE/bin/gh" <<'EOF2'
#!/bin/sh
echo '{"data":{"o":{"issueCount":0,"nodes":[]},
  "c0":{"issueCount":0,"nodes":[]}}}'
EOF2
cat > "$FAKE/bin/notify" <<'EOF2'
#!/bin/sh
printf '%s|' "$NOTIFY_CLASS" "$NOTIFY_REF" "$PWD" "$@" >> "$FAKE/notify"
echo >> "$FAKE/notify"
EOF2
cat > "$FAKE/bin/wt-tell" <<'EOF2'
#!/bin/sh
printf '%s|' "$@" >> "$FAKE/tell"; echo >> "$FAKE/tell"
EOF2
chmod +x "$FAKE/bin/"*
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath \
  GIT_CONFIG_VALUE_0=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t \
  GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

_fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; _fail=1; fi; }

_r="$_t/app"
git init -q -b main "$_r"
echo one > "$_r/a.txt"
mkdir "$_r/.jrb"
cat > "$_r/.jrb/wt-hook" <<'EOF2'
#!/bin/sh
case "$1" in
  head-check)
    echo "$2 $(git -C "$2" rev-parse HEAD)" >> "$FAKE/checks"
    test ! -f "$FAKE/down" || exit 9
    while test -f "$FAKE/hang"; do sleep 0.2; done
    cd "$2" || exit 4
    _o=0
    for f in $(git ls-files); do
      n="$(sed -n 's/^NEEDS://p' "$f")"
      test -z "$n" || test -f "$n" || {
        echo "$f(1,1): error TS2305: needs $n"; _o=3; }
      w="$(sed -n 's/^WANTS://p' "$f")"
      test -z "$w" || { _p="${w%%:*}"; _r="${w#*:}"; _w="${_r%%:*}"
        grep -q "$_w" "$_p" || { echo "$f(1,1): error TS2339: ${_r#*:}"
          _o=3; }; }
    done
    exit $_o ;;
  *) exit 1 ;;
esac
EOF2
chmod +x "$_r/.jrb/wt-hook"
trust-digest "$_r/.jrb/wt-hook" >> "$HOME/..dev.digests"
printf '.jrb\n' > "$_r/.git/info/exclude"
mkdir "$_r/lib"
printf '%s\n' 'export interface ThreadMessage {' '  body: string;' '}' \
  > "$_r/types.ts"
printf '%s\n' 'WANTS:types.ts:body:Property "body" does not exist on type "ThreadMessage".' \
  > "$_r/use.ts"
printf '%s\n' 'export const helper = 1;' > "$_r/lib/util.ts"
printf '%s\n' "import { helper } from './lib/util';" \
  'WANTS:lib/util.ts:helper:Cannot find name helper.' > "$_r/imp.ts"
echo z > "$_r/z.txt"
echo 'NEEDS:z.txt' > "$_r/w.txt"
git -C "$_r" add a.txt types.ts use.ts lib imp.ts z.txt w.txt
git -C "$_r" commit -q -m init
git -C "$_r" update-ref refs/remotes/origin/main main
git -C "$_r" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
git -C "$_r" worktree add -q -b feat/me/abc-1-head "$_r/.worktrees/abc-1-head"
_h="$_r/.worktrees/abc-1-head"
printf 'abc-1-head\n' > "$LOCAL_CONFIG/worktrees/app.head"
_base="$(git -C "$_h" rev-parse HEAD)"

child() {  # slug, file, line, subject: a child's commit off $_base
  test -d "$_r/.worktrees/$1" || {
    git -C "$_r" worktree add -q -b "fix/me/$1" "$_r/.worktrees/$1" "$_base"
    printf '%s\n' "$1" >> "$LOCAL_CONFIG/worktrees/app.children"; }
  printf '%s\n' "$3" > "$_r/.worktrees/$1/$2"
  git -C "$_r/.worktrees/$1" add "$2"
  git -C "$_r/.worktrees/$1" commit -q -m "$4"
}
land() { (cd "$_h" && head-status autoland) > "$_t/out" 2>> "$_t/err"; }
tip() { git -C "$_h" rev-parse HEAD; }
ctip() { git -C "$_r/.worktrees/$1" rev-parse HEAD; }
_c="$XDG_CACHE_HOME/head-status/app"
_j="$_c/.landed-abc-1-head.json"
_am="$_c/.autoland-abc-1-head"
_q="$_c/.checks-abc-1-head.json"
_tells() { grep -c "|park:abc-1-head:$1:" "$FAKE/tell" 2>/dev/null; }
runs() { grep -c " $1$" "$FAKE/checks" 2>/dev/null; }
hung() {  # wait until the check of $1 hangs
  for _i in $(seq 100); do test "$(runs "$1")" = 1 && return; sleep 0.1
  done; }
settled() {  # wait until no check runs nor is owed
  for _i in $(seq 300); do
    jq -e '.next == null and .run == null' "$_q" > /dev/null 2>&1 &&
      ! grep -q '^checking ' "$_am" && return
    sleep 0.1; done; }

child abc-2-alpha a.txt alpha 'feat(alpha): a (ABC-2)'
touch "$FAKE/hang"
land
_t1="$(tip)"
hung "$_t1"
_s0="$(date +%s)"
child abc-3-beta b.txt beta 'feat(beta): b (ABC-3)'
land
_t2="$(tip)"
child abc-3-beta b.txt beta2 'feat(beta): b again (ABC-3)'
land
_t3="$(tip)"
child abc-3-beta b.txt beta3 'feat(beta): b once more (ABC-3)'
land
_t4="$(tip)"
_s1="$(date +%s)"
check 'a landing while a check runs moves head at once' \
  'test "$_t2" != "$_t1" && test "$(cat "$_h/b.txt")" = beta3 &&
   test $((_s1 - _s0)) -lt 30'
check 'its mark says its check comes once the running one ends' \
  'grep -q "^checking $_t4 .*once the running one ends" "$_am"'
check 'steady pushes neither restart nor stop the running check' \
  'test "$(wc -l < "$FAKE/checks" | tr -d " ")" = 1 &&
   test -f "$_c/.gate-abc-1-head/running"'
rm "$FAKE/hang"
settled
check 'once it ends, the newest tip is checked, the ones between never' \
  'test "$(runs "$_t1")" = 1 && test "$(runs "$_t4")" = 1 &&
   test "$(runs "$_t2")" = 0 && test "$(runs "$_t3")" = 0'
check 'and its mark says head loads' \
  'grep -q "^landed .*; loads$" "$_am"'

# An older tip's errors, arriving after head moved on.
child abc-4-gamma c.txt 'NEEDS:nope.txt' 'feat(gamma): needs nope (ABC-4)'
child abc-6-eps e.txt 'NEEDS:nope2.txt' 'feat(eps): needs nope2 (ABC-6)'
touch "$FAKE/hang"
land
_t5="$(tip)"
hung "$_t5"
child abc-5-delta d.txt delta 'feat(delta): d (ABC-5)'
child abc-6-eps e.txt eps 'fix(eps): drop the need (ABC-6)'
land
_t6="$(tip)"
rm "$FAKE/hang"
settled
check 'the broken child whose commits head still has is parked' \
  'jq -e --arg b "$(ctip abc-4-gamma)" ".[\"abc-4-gamma\"] |
     .parked and .bad == \$b" "$_j" > /dev/null &&
   test ! -f "$_h/c.txt" && test "$(_tells abc-4-gamma)" = 1'
check 'the later landing stays on head' \
  'test "$(cat "$_h/d.txt")" = delta &&
   git -C "$_h" log --format=%s | grep -qx "feat(delta): d (ABC-5)"'
check 'one that pushed since stays, its new tip left to the next check' \
  'test "$(cat "$_h/e.txt")" = eps && test "$(_tells abc-6-eps)" = 0 &&
   jq -e ".[\"abc-6-eps\"] | .parked | not" "$_j" > /dev/null'
check 'nothing moved head back' \
  '! git -C "$_h" reflog --format=%gs | grep -qE "unland|unrestack"'
check 'the tip it was parked to is checked next, and loads' \
  'test "$(runs "$(tip)")" = 1 && grep -q "; loads$" "$_am"'

# Errors nobody owns, on a tip head has moved on from: head is kept.
git -C "$_r" worktree add -q -b fix/me/abc-10-gone \
  "$_r/.worktrees/abc-10-gone" "$_base"
printf 'abc-10-gone\n' >> "$LOCAL_CONFIG/worktrees/app.children"
git -C "$_r/.worktrees/abc-10-gone" rm -q z.txt
git -C "$_r/.worktrees/abc-10-gone" commit -q -m 'chore: drop z (ABC-10)'
touch "$FAKE/hang"
land
_t7="$(tip)"
hung "$_t7"
child abc-5-delta f.txt foxtrot 'feat(delta): f (ABC-5)'
land
_t8="$(tip)"
rm "$FAKE/hang"
settled
check 'errors nobody owns on an older tip: head kept, not reverted' \
  'test "$(tip)" = "$_t8" && test ! -f "$_h/z.txt" &&
   ! git -C "$_h" reflog --format=%gs | grep -qE "unland|unrestack" &&
   jq -e ".[\"abc-10-gone\"] | .noload | not" "$_j" > /dev/null'
check 'the next check says those errors are still there' \
  'grep -q "^kept $_t8 .*still has 1 errors nobody owns" "$_am"'
check 'the overview says so' \
  '(cd "$_h" && head-status --view) 2>/dev/null | grep -q "^AUTOLAND KEPT"'

# The errors head kept stay known until a check of its tip has none.
child abc-7-zeta g.txt 'NEEDS:nope.txt' 'feat(zeta): needs nope (ABC-7)'
land
settled
check 'a child parked since: the errors head kept are still told' \
  'jq -e ".[\"abc-7-zeta\"].parked" "$_j" > /dev/null &&
   test ! -f "$_h/z.txt" &&
   grep -q "^kept $(tip) .*still has 1 errors nobody owns" "$_am" &&
   (cd "$_h" && head-status --view) 2>/dev/null | grep -q "^AUTOLAND KEPT"'

# A hand commit on top of the one move the round checks.
hand() {  # file, line, subject: his own commit on head
  printf '%s\n' "$2" > "$_h/$1"
  git -C "$_h" add "$1" && git -C "$_h" commit -q -m "$3"
}
child abc-5-delta d.txt delta2 'feat(delta): d again (ABC-5)'
touch "$FAKE/hang"
land
hung "$(tip)"
child abc-3-beta b.txt beta4 'feat(beta): b at last (ABC-3)'
land
hand h.txt 'NEEDS:nope3.txt' 'chore: my own tweak'
_t9="$(tip)"
rm "$FAKE/hang"
settled
check 'errors of a hand commit on the landing checked: nothing undone' \
  'test "$(tip)" = "$_t9" && test "$(cat "$_h/b.txt")" = beta4 &&
   jq -e ".[\"abc-3-beta\"] | .noload | not" "$_j" > /dev/null &&
   grep -q "^kept $_t9 .*head also moved by more than autoland" "$_am"'
check 'new errors head keeps join the ones it kept before' \
  'jq -e ".kept | length == 2 and (tostring | test(\"z.txt\") and
     test(\"nope3.txt\"))" "$_q" > /dev/null'
hand h.txt fixed 'chore: my own tweak, fixed'
child abc-10-gone z.txt z2 'fix: z back (ABC-10)'
land
settled
check 'a check of a tip without them: gone' \
  'jq -e ".kept == []" "$_q" > /dev/null && grep -q "; loads$" "$_am"'

# The call of a head-status from before the queue.
_o="$(tip)"
hand i.txt i 'feat(beta): i (ABC-3)'
_t10="$(tip)"
printf 'checking %s landed abc-3-beta; load check since 10:00' "$_t10" \
  > "$_am"
(cd "$_h" && head-status restack-check "$_o" "$_t10" \
  --autoland abc-3-beta) 2>> "$_t/err"
check 'restack-check OLD NEW --autoland: that move is checked' \
  'test "$(runs "$_t10")" = 1 && grep -q "^landed .*; loads$" "$_am" &&
   jq -e ".next == null and .run == null" "$_q" > /dev/null'

# A hand commit during a restack's check, a child then parked.
base() {  # subject: what is staged in the main checkout, on base
  git -C "$_r" commit -q -m "$1" && git -C "$_r" push -q origin main
}
git init -q --bare "$_t/o.git"
git -C "$_r" remote add origin "$_t/o.git"
echo q > "$_r/q.txt"
git -C "$_r" add q.txt
base 'add q'
(cd "$_h" && head-status restack) > /dev/null 2>> "$_t/err"
settled
_base="$(git -C "$_r" rev-parse main)"
child abc-8-eta j.txt 'NEEDS:q.txt' 'feat(eta): needs q (ABC-8)'
land
settled
git -C "$_r" rm -q q.txt
base 'drop q'
touch "$FAKE/hang"
(cd "$_h" && head-status restack) > /dev/null 2>> "$_t/err"
hung "$(tip)"
hand k.txt 'NEEDS:nope4.txt' 'chore: another tweak'
rm "$FAKE/hang"
settled
check 'a child parked under a hand commit: the restack is not undone' \
  'jq -e ".[\"abc-8-eta\"].parked" "$_j" > /dev/null &&
   test -f "$_h/k.txt" && test ! -f "$_h/j.txt" &&
   grep -q "^kept $(tip) " "$_c/.restack-abc-1-head"'
_t11="$(tip)"
(cd "$_h" && head-status broken) > "$_t/broken" 2>&1
check 'nor by `head-status broken`, which says head moved since' \
  'test "$(tip)" = "$_t11" &&
   grep -q "head moved since the restack" "$_t/broken"'

# A merge commit on head: parking would drop what it holds.
child abc-9-theta l.txt 'NEEDS:nope5.txt' 'feat(theta): nope5 (ABC-9)'
touch "$FAKE/hang"
land
_t12="$(tip)"
hung "$_t12"
git -C "$_h" branch side
hand m.txt m 'chore: m'
git -C "$_r" worktree add -q "$_t/side" side
echo n > "$_t/side/n.txt"
git -C "$_t/side" add n.txt
git -C "$_t/side" commit -q -m 'chore: n'
git -C "$_h" merge -q --no-ff --no-commit side 2> /dev/null
echo own > "$_h/o.txt"
git -C "$_h" add o.txt
git -C "$_h" commit -q -m 'merge side'
_t13="$(tip)"
rm "$FAKE/hang"
settled
check 'a merge commit on head: its content kept, the child not parked' \
  'test "$(tip)" = "$_t13" && test "$(cat "$_h/o.txt")" = own &&
   jq -e ".[\"abc-9-theta\"] | .parked | not" "$_j" > /dev/null &&
   grep -q "^kept $_t12 .*ABC-9 off head would lose what merge" "$_am"'

check 'nobody is pinged' '! test -s "$FAKE/notify"'

exit "$_fail"
