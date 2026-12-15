#!/bin/sh
#
# tests/head-load-gate.sh [BIN] — head-status's load gate: the repo's
# `jrb-hook head-check <tree>` runs on the candidate in head's gate
# worktree (never head's), and head moves only when it adds no error.
# Autoland keeps each child that loads and leaves one that breaks head
# off it as noload (land dim, a note for its agent, no recheck until
# its tip or head moves); `head-status check` names the errors and the
# commits touching their files; a check that fails holds head and
# pings head's row; a restack whose result does not load (an orphan
# drop a later commit needs) holds head and tells the commit's child
# once; one whose orphan drop conflicts in a child's commit takes that
# child's branch instead; a restack stuck 30 min pings head's row.
# Temp repo, HOME and LOCAL_CONFIG; notify, wt-tell and gh faked; the
# hook a trusted fake: a file `NEEDS:<path>` errors when <path> is
# missing.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(cd "$(mktemp -d /tmp/hlg.XXXX)" && pwd -P)"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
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
    cd "$2" || exit 4
    _o=0
    for f in $(git ls-files); do
      n="$(sed -n 's/^NEEDS://p' "$f")"
      test -z "$n" || test -f "$n" || {
        echo "$f(1,1): error TS2305: needs $n"; _o=3; }
    done
    exit $_o ;;
  *) exit 1 ;;
esac
EOF2
chmod +x "$_r/.jrb/wt-hook"
trust-digest "$_r/.jrb/wt-hook" >> "$HOME/..dev.digests"
printf '.jrb\n' > "$_r/.git/info/exclude"
git -C "$_r" add a.txt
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
restack() { (cd "$_h" && head-status restack) > "$_t/out" 2> "$_t/err"; }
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

child abc-3-beta b.txt 'NEEDS:nope.txt' 'feat(beta): needs nope (ABC-3)'
child abc-4-gamma c.txt gamma 'feat(gamma): c (ABC-4)'
_was="$(tip)"
land
check 'one that breaks head stays off it, a sibling that loads lands' \
  'test "$(git -C "$_h" log --format=%s "$_was"..HEAD)" = \
     "feat(gamma): c (ABC-4)" && test ! -f "$_h/b.txt"'
check 'it is recorded noload, with the error and its file' \
  'jq -e --arg b "$(ctip abc-3-beta)" ".[\"abc-3-beta\"] | .noload and
     .bad == \$b and .files == [\"b.txt\"] and
     (.load[0] | test(\"needs nope\"))" "$_j" > /dev/null'
check 'nobody is woken for it' 'test "$(lines notify)" = 0'
(cd "$_r/.worktrees/abc-3-beta" && head-status note --chat c1) > "$_t/n1"
check "its agent's note says head does not load with it" \
  'grep -q "does not load with it" "$_t/n1" && grep -q "needs nope" "$_t/n1"'
_n="$(lines checks)"
land
check 'unmoved, it is not checked again' \
  'test "$(lines checks)" = "$_n"'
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
check 'fixed on its branch, it lands' \
  'test -f "$_h/nope.txt" && test -f "$_h/b.txt" &&
   jq -e ".[\"abc-3-beta\"] | .noload | not" "$_j" > /dev/null'

touch "$FAKE/down"
child abc-4-gamma c.txt gamma2 'feat(gamma): c again (ABC-4)'
_was="$(tip)"
land
land
check 'a check that fails holds head, pings head once' \
  'test "$(tip)" = "$_was" &&
   test "$(grep -c "|gate:abc-1-head:down:.*held: its load check fails" \
     "$FAKE/notify")" = 1'
rm "$FAKE/down"
land
check 'back up, the child lands' \
  'test "$(cat "$_h/c.txt")" = gamma2'

# A commit made on head (no child: an orphan) that a child needs.
echo x > "$_h/x.txt"
git -C "$_h" add x.txt
git -C "$_h" commit -q -m 'feat(x): x (ABC-9)'
child abc-2-alpha u.txt 'NEEDS:x.txt' 'feat(alpha): needs x (ABC-2)'
land
check 'the child needing it lands (head has it)' 'test -f "$_h/u.txt"'
_was="$(tip)"
restack
restack
check 'a restack whose drop breaks head holds head' \
  'test "$(tip)" = "$_was" && test -f "$_h/x.txt"'
check "the needing commit's child is pinged and told, once" \
  'test "$(grep -c \
     "^fail|restack:abc-1-head:noload:.*|abc-2-alpha|.*does not load" \
     "$FAKE/notify")" = 1 &&
   test "$(grep -c "^$_r/.worktrees/abc-2-alpha|restack:abc-1-head:noload" \
     "$FAKE/tell")" = 1'
(cd "$_h" && head-status --view -a) > "$_t/ov" 2>/dev/null
_m="$XDG_CACHE_HOME/head-status/app/.restack-abc-1-head"
check 'its mark says why' 'grep -q "^noload $_was result does not load" "$_m"'
_s="$XDG_CACHE_HOME/head-status/app/.restack-abc-1-head.stuck"
printf '%s %s\n' "$_was" "$(($(date +%s) - 3600))" > "$_s"
restack
restack
check "stuck 30 min, head's row is pinged once" \
  'test "$(grep -c "|restack:abc-1-head:stuck:.*stuck 1h" "$FAKE/notify")" = 1'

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

exit "$_fail"
