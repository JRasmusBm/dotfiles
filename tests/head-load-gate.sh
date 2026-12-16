#!/bin/sh
#
# tests/head-load-gate.sh [BIN] — head-status's load check after each
# move of head: the repo's `jrb-hook head-check <tree>` runs on head's
# new tip in head's gate worktree (never head's). Autoland and restack
# move head first; errors the move adds park the children they come
# from (by the file an error is in, the type or name it quotes, else
# the files its file imports): head replayed without them, each told a
# work order once (again once after HEAD_STATUS_RETELL unmoved), the
# overview's OFF HEAD line, back on head once its fix lands. Errors
# nobody owns take autoland's landing back (noload); a check that fails
# or hangs never moves head back (none, untrusted, no head-check), and
# a hanging one holds no landing (tests/head-check-queue.sh: the rest).
# `head-status check` names the errors and the commits touching their
# files; an orphan drop that conflicts in a child's commit takes that
# child's branch. Nothing pings (notify).
# Temp repo, HOME and LOCAL_CONFIG; notify, wt-tell and gh faked; the
# hook a trusted fake: a file `NEEDS:<path>` errors when <path> is
# missing, `WANTS:<path>:<word>:<msg>` with msg when path lacks word.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(cd "$(mktemp -d /tmp/hlg.XXXX)" && pwd -P)"
test -n "${KEEP:-}" || trap 'rm -f "$FAKE/hang"; sleep 0.5; rm -rf "$_t"' EXIT
export HOME="$_t/home" LOCAL_CONFIG="$_t/cfg" XDG_CACHE_HOME="$_t/cache" \
  FAKE="$_t/fake"
mkdir -p "$HOME" "$LOCAL_CONFIG/worktrees" "$FAKE/bin"
export PATH="$FAKE/bin:$_bin:$PATH" HEAD_STATUS_GATE_WAIT=1 HEAD_STATUS_CHECK_FG=1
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
land() { (cd "$_h" && head-status autoland) > "$_t/out" 2> "$_t/err"; }
restack() { (cd "$_h" && head-status restack --auto) > "$_t/out" 2> "$_t/err"; }
tip() { git -C "$_h" rev-parse HEAD; }
ctip() { git -C "$_r/.worktrees/$1" rev-parse HEAD; }
lines() { test -f "$FAKE/$1" && wc -l < "$FAKE/$1" | tr -d ' ' || echo 0; }
_j="$XDG_CACHE_HOME/head-status/app/.landed-abc-1-head.json"
_gt="$XDG_CACHE_HOME/head-status/app/.gate-abc-1-head/tree"

child abc-2-alpha a.txt alpha 'feat(alpha): rewrite a (ABC-2)'
land
check 'a child that loads lands' 'test "$(tip)" = "$(ctip abc-2-alpha)"'
check "the check ran in head's gate worktree, on the candidate" \
  'grep -qx "$_gt $(tip)" "$FAKE/checks" && ! grep -q "^$_h " "$FAKE/checks"'

_tells() { grep -c "|park:abc-1-head:$1:" "$FAKE/tell" 2>/dev/null; }
_am="$XDG_CACHE_HOME/head-status/app/.autoland-abc-1-head"
child abc-3-beta b.txt 'NEEDS:nope.txt' 'feat(beta): needs nope (ABC-3)'
child abc-4-gamma c.txt gamma 'feat(gamma): c (ABC-4)'
_was="$(tip)"
land
check 'one that breaks head is parked off it, a sibling that loads stays' \
  'test "$(git -C "$_h" log --format=%s "$_was"..HEAD)" = \
     "feat(gamma): c (ABC-4)" && test ! -f "$_h/b.txt" &&
   grep -q "it added errors: off head till they push: ABC-3" "$_am"'
check 'it is recorded parked at its tip, with the error and its file' \
  'jq -e --arg b "$(ctip abc-3-beta)" ".[\"abc-3-beta\"] | .parked and
     .bad == \$b and .files == [\"b.txt\"] and
     (.load[0] | test(\"needs nope\"))" "$_j" > /dev/null'
check 'it is told a work order once, nobody woken' \
  'test "$(_tells abc-3-beta)" = 1 && test "$(lines notify)" = 0 &&
   grep "|park:abc-1-head:abc-3-beta:" "$FAKE/tell" | grep "needs nope" |
     grep -q "rerere.enabled=true rebase origin/main"'
(cd "$_r/.worktrees/abc-3-beta" && head-status note --chat c1) > "$_t/n1"
check "its agent's note says it is off head, and why" \
  'grep -q "off head" "$_t/n1" && grep -q "needs nope" "$_t/n1"'
(cd "$_h" && head-status --view -a) > "$_t/ov" 2>/dev/null
check 'the overview: off head since when, told, not moved, why' \
  'grep -q "^OFF HEAD: ABC-3 since [0-9:]*, told [0-9:]*, not moved: \
does not load on origin/main: b.txt" "$_t/ov"'
_n="$(lines checks)"
land
check 'unmoved, it is not checked nor told again' \
  'test "$(lines checks)" = "$_n" && test "$(_tells abc-3-beta)" = 1'
HEAD_STATUS_RETELL=0 land
HEAD_STATUS_RETELL=0 land
check 'still unmoved past HEAD_STATUS_RETELL: told once more, only once' \
  'test "$(_tells abc-3-beta)" = 2 &&
   grep -q "|park:abc-1-head:abc-3-beta:[0-9a-f]*:again|" "$FAKE/tell"'
(cd "$_h" && head-status check "$_was" "$(ctip abc-3-beta)") > "$_t/c" 2>&1
check 'head-status check: exit 3, the error, the commit touching it' \
  'test $? -ne 0; (cd "$_h" && head-status check "$_was" \
     "$(ctip abc-3-beta)" > /dev/null 2>&1); test $? = 3 &&
   grep -q "needs nope" "$_t/c" && grep -q "feat(beta): needs nope" "$_t/c"'
(cd "$_h" && head-status check) > "$_t/c" 2>&1
check 'head-status check on head that loads: exit 0' \
  'grep -q "loads as well as" "$_t/c"'

child abc-3-beta nope.txt here 'fix(beta): add nope (ABC-3)'
land
check 'its push is the answer: fixed on its branch, it is back on head' \
  'test -f "$_h/nope.txt" && test -f "$_h/b.txt" &&
   jq -e ".[\"abc-3-beta\"] | .parked | not" "$_j" > /dev/null'

# Errors in files no child touches: the type the error names, else the
# module its file imports, says whose; a child neither explains lands.
child abc-5-types types.ts 'export interface ThreadMessage { text: string }' \
  'feat(types): messages have text (ABC-5)'
child abc-6-util lib/util.ts 'export const other = 1;' \
  'feat(util): other, not helper (ABC-6)'
child abc-8-plain p.txt plain 'feat(plain): p (ABC-8)'
_was="$(tip)"
land
check "one child's type change breaking a file it never touched parks it" \
  'jq -e ".[\"abc-5-types\"].parked" "$_j" > /dev/null &&
   grep -q "body" "$_h/types.ts"'
check "a change to a module an errored file imports parks its child" \
  'jq -e ".[\"abc-6-util\"].parked" "$_j" > /dev/null &&
   grep -q helper "$_h/lib/util.ts"'
check 'the child that loads stays on head, which loads' \
  'test "$(cat "$_h/p.txt")" = plain &&
   (cd "$_h" && head-status check "$_was" > /dev/null 2>&1)'

# Errors no child's commits explain: autoland's landing taken back.
git -C "$_r" worktree add -q -b fix/me/abc-10-gone "$_r/.worktrees/abc-10-gone" \
  "$_base"
printf 'abc-10-gone\n' >> "$LOCAL_CONFIG/worktrees/app.children"
git -C "$_r/.worktrees/abc-10-gone" rm -q z.txt
git -C "$_r/.worktrees/abc-10-gone" commit -q -m 'chore: drop z (ABC-10)'
_was="$(tip)"
land
check 'errors nobody owns: head back where it was, the child noload' \
  'test "$(tip)" = "$_was" && test -f "$_h/z.txt" &&
   jq -e --arg b "$(ctip abc-10-gone)" ".[\"abc-10-gone\"] |
     .noload and .bad == \$b" "$_j" > /dev/null &&
   grep -q "^reverted .*nobody owns" "$_am"'
land
check 'unmoved, it does not land again' 'test "$(tip)" = "$_was"'
printf '%s\n' abc-2-alpha abc-3-beta abc-4-gamma \
  > "$LOCAL_CONFIG/worktrees/app.children"

touch "$FAKE/down"
child abc-4-gamma c.txt gamma2 'feat(gamma): c again (ABC-4)'
_was="$(tip)"
land
land
check 'a check that fails never moves head back, pings nobody' \
  'test "$(cat "$_h/c.txt")" = gamma2 && ! test -s "$FAKE/notify" &&
   grep -q "^unchecked " "$_am"'
rm "$FAKE/down"

# A commit made on head (no child: an orphan) that a child needs.
echo x > "$_h/x.txt"
git -C "$_h" add x.txt
git -C "$_h" commit -q -m 'feat(x): x (ABC-9)'
child abc-2-alpha u.txt 'NEEDS:x.txt' 'feat(alpha): needs x (ABC-2)'
land
check 'the child needing it lands (head has it)' 'test -f "$_h/u.txt"'
_was="$(tip)"
_t0="$(_tells abc-2-alpha)"
restack
restack
_m="$XDG_CACHE_HOME/head-status/app/.restack-abc-1-head"
check 'a restack whose drop breaks a child moves head, the child parked' \
  'test ! -f "$_h/x.txt" && test ! -f "$_h/u.txt" &&
   test -f "$_h/c.txt" &&
   jq -e ".[\"abc-2-alpha\"].parked" "$_j" > /dev/null'
check "the needing commit's child is told once, nobody pinged" \
  '! test -s "$FAKE/notify" && test "$(_tells abc-2-alpha)" = "$((_t0 + 1))"'
(cd "$_h" && head-status --view -a) > "$_t/ov" 2>/dev/null
check 'its mark names who left head' \
  'grep -q "it added errors: off head till they push: ABC-2" "$_m"'
check 'the overview: OFF HEAD for it, no HEAD HELD' \
  'grep -q "^OFF HEAD: ABC-2 since" "$_t/ov" && ! grep -q "^HEAD HELD" "$_t/ov"'

# An orphan head's copy of a child's commit builds on: its drop
# conflicts; the child's own branch (off base) replaces head's copy.
git -C "$_h" reset -q --hard "$_base"
rm -f "$_j"
printf 'abc-4-gamma\n' > "$LOCAL_CONFIG/worktrees/app.children"
child abc-4-gamma o.txt 'mine' 'feat(o): o mine (ABC-4)'
echo orphan > "$_h/o.txt"
git -C "$_h" add o.txt
git -C "$_h" commit -q -m 'feat(o): o (ABC-7)'
echo 'orphan more' > "$_h/o.txt"
git -C "$_h" commit -qam 'fix(o): o on head (ABC-4)'
_copy=$(git -C "$_h" rev-parse HEAD)
restack
check "a drop that conflicts in a child's commit takes the child's branch" \
  'test "$(git -C "$_h" log -1 --format=%s)" = "feat(o): o mine (ABC-4)" &&
   test "$(cat "$_h/o.txt")" = mine && ! git -C "$_h" log --format=%s \
     "$_base"..HEAD | grep -q "ABC-7\|on head" &&
   grep -q "1 commits dropped, head.s ABC-4 taken from its branch" "$_m"'
check "head's own copy is kept under refs/restack" \
  'git -C "$_h" rev-parse -q --verify "refs/restack/abc-1-head/$_copy" >/dev/null'

# A hook that never answers: head moves anyway, the overview saying
# the check after it did not run, and why.
_hook="$_r/.jrb/wt-hook"
cp "$_hook" "$_t/hook"
held() {  # what the overview's AUTOLAND UNCHECKED line says
  (cd "$_h" && head-status --view) 2>/dev/null |
    sed -n 's/^AUTOLAND UNCHECKED: //p'; }
land
echo '# edited' >> "$_hook"
child abc-4-gamma o.txt untrusted 'feat(o): o untrusted (ABC-4)'
land
check 'an untrusted hook: head moves, unchecked, says why' \
  'test "$(cat "$_h/o.txt")" = untrusted &&
   held | grep -q "no load check: skipped untrusted "'
trust-digest "$_hook" >> "$HOME/..dev.digests"
child abc-4-gamma o.txt trusted 'feat(o): o trusted (ABC-4)'
land
check 'trusted, the next landing is checked' \
  'test "$(cat "$_h/o.txt")" = trusted && test -z "$(held)"'
rm "$_hook"
child abc-4-gamma o.txt nohook 'feat(o): o no hook (ABC-4)'
land
check 'no hook at all: head moves, says the repo has no check' \
  'test "$(cat "$_h/o.txt")" = nohook && held | grep -q "wt-hook has none"'
printf '#!/bin/sh\nexit 1\n' > "$_hook"
chmod +x "$_hook"
trust-digest "$_hook" >> "$HOME/..dev.digests"
child abc-4-gamma o.txt nocheck 'feat(o): o no check (ABC-4)'
land
check 'a trusted hook with no head-check: unchecked too' \
  'test "$(cat "$_h/o.txt")" = nocheck && test -n "$(held)"'
check 'nobody is pinged for any of it, but the hook going untrusted' \
  '! grep -v "hook untrusted" "$FAKE/notify" 2>/dev/null | grep -q .'
cp "$_t/hook" "$_hook"

# Detached: head moves at once; a check that hangs holds no landing,
# of its head or a second repo's, every line stamped.
_r2="$_t/app2"
git init -q -b main "$_r2"
echo one > "$_r2/a.txt"
mkdir "$_r2/.jrb"
printf '#!/bin/sh\ntest "$1" = head-check || exit 1\n' > "$_r2/.jrb/wt-hook"
chmod +x "$_r2/.jrb/wt-hook"
trust-digest "$_r2/.jrb/wt-hook" >> "$HOME/..dev.digests"
printf '.jrb\n' > "$_r2/.git/info/exclude"
git -C "$_r2" add a.txt
git -C "$_r2" commit -q -m init
git -C "$_r2" update-ref refs/remotes/origin/main main
git -C "$_r2" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
git -C "$_r2" worktree add -q -b feat/me/abc-50-head \
  "$_r2/.worktrees/abc-50-head"
printf 'abc-50-head\n' > "$LOCAL_CONFIG/worktrees/app2.head"
git -C "$_r2" worktree add -q -b fix/me/abc-51-x "$_r2/.worktrees/abc-51-x" main
printf 'abc-51-x\n' > "$LOCAL_CONFIG/worktrees/app2.children"
(cd "$_r2/.worktrees/abc-50-head" && env -u HEAD_STATUS_GATE_WAIT \
  -u HEAD_STATUS_CHECK_FG head-status autoland) 2>/dev/null
echo x > "$_r2/.worktrees/abc-51-x/x.txt"
git -C "$_r2/.worktrees/abc-51-x" add x.txt
git -C "$_r2/.worktrees/abc-51-x" commit -q -m 'feat(x): x (ABC-51)'
child abc-4-gamma o.txt hangs 'feat(o): o hangs (ABC-4)'
_was="$(tip)"
touch "$FAKE/hang"
_s0="$(date +%s)"
sync2() {
  WT_SYNC_REPOS="$_r $_r2" env -u HEAD_STATUS_GATE_WAIT \
    -u HEAD_STATUS_CHECK_FG head-status sync \
    2>> "$_t/sync.log"; }
sync2
_hang="$(tip)"
for _i in 1 2 3 4 5 6 7 8 9 10; do
  test -f "$XDG_CACHE_HOME/head-status/app/.gate-abc-1-head/running" &&
    break; sleep 0.2; done
sync2
_s1="$(date +%s)"
check 'two syncs return while the check hangs' 'test $((_s1 - _s0)) -lt 60'
check "the other repo's child lands meanwhile" \
  'test -f "$_r2/.worktrees/abc-50-head/x.txt"'
child abc-4-gamma o.txt next 'feat(o): o next (ABC-4)'
sync2
check 'head moved at once; its next landing lands too, checked after' \
  'test "$(git -C "$_h" log -1 --format=%s)" = "feat(o): o next (ABC-4)" &&
   (cd "$_h" && head-status --view) 2>/dev/null |
     grep -q "^AUTOLAND CHECKING: landed abc-4-gamma"'
check 'every sync log line is stamped' \
  'test -s "$_t/sync.log" && ! grep -vE \
     "^[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2} " "$_t/sync.log"'
rm "$FAKE/hang"
for _i in $(seq 50); do
  test -f "$XDG_CACHE_HOME/head-status/app/.gate-abc-1-head/running" ||
    break; sleep 0.2; done
sync2
for _i in $(seq 50); do
  (cd "$_h" && head-status --view) 2>/dev/null |
    grep -q "^AUTOLAND CHECKING" || break; sleep 0.2; done
sync2
check 'once the check answers, head'"'"'s newest tip is checked once' \
  'test "$(cat "$_h/o.txt")" = next && test -z "$(held)" &&
   test "$(grep -c " $(tip)$" "$FAKE/checks")" = 1'
check 'the hanging check ran once for all those passes' \
  'test "$(grep -c " $_hang$" "$FAKE/checks")" = 1'
check "the gate's log has the check's outcome, stamped" \
  'grep -qE "^[0-9-]{10} [0-9:]{8} abc-1-head [0-9a-f]{11}: clean$" \
     "$XDG_CACHE_HOME/head-status/app/.gate-abc-1-head/log"'

exit "$_fail"
