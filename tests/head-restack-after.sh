#!/bin/sh
#
# tests/head-restack-after.sh [BIN] — a hand `head-status restack`
# moves head onto base's tip at once, keeping the old tip as
# refs/restack/<head>/before and the landings as they were, and checks
# it after, detached: errors it adds in a file a child's commit touches
# park that child (head replayed without it, the child told), even
# with autoland landing on head meanwhile; errors nobody owns put head
# back (the landings too, so autoland lands those children again); a
# check that fails says nothing about the code, so head stays moved. `head-status broken`
# with no ticket undoes the last restack by hand, refused when more
# than autoland moved head since. Temp repo with a bare origin, HOME
# and LOCAL_CONFIG; notify, wt-tell and gh faked; the hook a trusted
# fake: a file `NEEDS:<path>` errors when <path> is missing.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(cd "$(mktemp -d /tmp/hra.XXXX)" && pwd -P)"
test -n "${KEEP:-}" || trap 'rm -f "$FAKE/hang"; sleep 0.5; rm -rf "$_t"' EXIT
export HOME="$_t/home" LOCAL_CONFIG="$_t/cfg" XDG_CACHE_HOME="$_t/cache" \
  FAKE="$_t/fake" HEAD_STATUS_UNDO_WAIT=5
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
_o="$_t/origin.git"
git init -q -b main "$_r"
echo one > "$_r/a.txt"
echo here > "$_r/base.txt"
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
    done
    exit $_o ;;
  *) exit 1 ;;
esac
EOF2
chmod +x "$_r/.jrb/wt-hook"
trust-digest "$_r/.jrb/wt-hook" >> "$HOME/..dev.digests"
printf '.jrb\n' > "$_r/.git/info/exclude"
git -C "$_r" add a.txt base.txt
git -C "$_r" commit -q -m init
git clone -q --bare "$_r" "$_o"
git -C "$_r" remote add origin "$_o"
git -C "$_r" fetch -q origin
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
upstream() {  # file, line, subject: a commit on origin's main
  _u="$_t/up"
  test -d "$_u" || git clone -q "$_o" "$_u"
  git -C "$_u" pull -q
  if test -z "$2"; then git -C "$_u" rm -q "$1"
  else printf '%s\n' "$2" > "$_u/$1"; git -C "$_u" add "$1"; fi
  git -C "$_u" commit -q -m "$3"
  git -C "$_u" push -q origin main
}
land() { (cd "$_h" && HEAD_STATUS_GATE_WAIT=1 head-status autoland) \
  > "$_t/out" 2> "$_t/err"; }
restack() { (cd "$_h" && head-status restack) > "$_t/out" 2> "$_t/err"; }
tip() { git -C "$_h" rev-parse HEAD; }
before() { git -C "$_h" rev-parse "refs/restack/abc-1-head/before"; }
lines() { test -f "$FAKE/$1" && wc -l < "$FAKE/$1" | tr -d ' ' || echo 0; }
_c="$XDG_CACHE_HOME/head-status/app"
_j="$_c/.landed-abc-1-head.json"
_m="$_c/.restack-abc-1-head"
_s="$_c/.restack-before-abc-1-head.json"
settled() {  # wait for the detached check to write its last mark
  _i=0
  while grep -q '^checking ' "$_m" && test $_i -lt 150; do
    sleep 0.2; _i=$((_i + 1)); done
  sleep 0.3
}

child abc-2-alpha f.txt 'NEEDS:base.txt' 'feat(alpha): needs base (ABC-2)'
child abc-3-beta g.txt beta 'feat(beta): g (ABC-3)'
land
check 'the children land' 'test -f "$_h/f.txt" && test -f "$_h/g.txt"'

upstream b.txt bee 'chore: b'
_old="$(tip)"
touch "$FAKE/hang"
restack
_new="$(tip)"
check 'a hand restack moves head at once, its check still running' \
  'test "$_new" != "$_old" && git -C "$_h" merge-base --is-ancestor \
     origin/main HEAD && grep -q "^checking $_new " "$_m"'
check 'it keeps the old tip as refs/restack/<head>/before' \
  'test "$(before)" = "$_old"'
check 'and the landings as they were, with both tips' \
  'jq -e --arg o "$_old" --arg n "$_new" ".before == \$o and .new == \$n
     and (.landed | has(\"abc-2-alpha\"))" "$_s" > /dev/null'
check 'it says the check runs after it' \
  'grep -q "load check after it" "$_t/out"'
(cd "$_h" && head-status --view) > "$_t/ov" 2>&1
check 'the overview shows the check under way' \
  'grep -q "^RESTACK CHECKING: " "$_t/ov"'
rm -f "$FAKE/hang"
settled
check 'it loads: head stays, the mark says so' \
  'test "$(tip)" = "$_new" && grep -q "^restacked .*; loads$" "$_m"'

upstream base.txt '' 'chore: drop base.txt'
_old="$(tip)"
touch "$FAKE/hang"
restack
_new="$(tip)"
check 'a restack that will add errors moves at once too' \
  'test "$_new" != "$_old" && test ! -f "$_h/base.txt"'
jq '.["abc-3-beta"].tip = "moved-since"' "$_j" > "$_j.x" && mv "$_j.x" "$_j"
echo x > "$_h/h.txt"
git -C "$_h" add h.txt
_t2="$(git -C "$_h" commit-tree -p HEAD -m 'land (ABC-9)' \
  "$(git -C "$_h" write-tree)")"
git -C "$_h" reset -q HEAD h.txt; rm "$_h/h.txt"
git -C "$_h" update-ref -m 'head-status autoland' \
  refs/heads/feat/me/abc-1-head "$_t2" "$_new"
git -C "$_h" reset -q --hard "$_t2"
rm -f "$FAKE/hang"
settled
check 'its check parks the child whose commit touches the error file' \
  'test ! -f "$_h/f.txt" && test ! -f "$_h/base.txt" &&
   test -f "$_h/g.txt" && jq -e ".[\"abc-2-alpha\"].parked" "$_j" > /dev/null'
check 'head stays on base, with what autoland landed meanwhile' \
  'git -C "$_h" merge-base --is-ancestor origin/main HEAD &&
   git -C "$_h" log --format=%s origin/main..HEAD | grep -q "^land (ABC-9)$" &&
   git -C "$_h" log -g -n 1 --format=%gs feat/me/abc-1-head |
     grep -q "^head-status restack"'
check 'the mark says who left head, with the error' \
  'grep -q "^restacked .*it added errors: off head till they push: ABC-2" \
     "$_m"'
check 'the child is told once, nobody else' \
  'test "$(grep -c "^$_r/.worktrees/abc-2-alpha|park:abc-1-head:abc-2-alpha:" \
     "$FAKE/tell")" = 1 && ! grep -q "abc-3-beta|" "$FAKE/tell"'
check 'nobody is pinged' 'test "$(lines notify)" = 0'
(cd "$_h" && head-status --view) > "$_t/ov" 2>&1
check 'the overview says it is off head' \
  'grep -q "^OFF HEAD: ABC-2 since" "$_t/ov"'

git -C "$_u" revert --no-edit HEAD > /dev/null && git -C "$_u" push -q origin main
echo y > "$_h/y.txt"
git -C "$_h" add y.txt
git -C "$_h" commit -q -m 'chore: y (ABC-77)'
upstream z.txt 'NEEDS:y.txt' 'chore: z needs y'
_old="$(tip)"
restack
settled
check 'errors nobody owns: head back to before' \
  'test "$(tip)" = "$_old" && test -f "$_h/y.txt" &&
   git -C "$_h" log -g -n 1 --format=%gs feat/me/abc-1-head |
     grep -q "^head-status unrestack"'
check '.landed is put back, so those children land again' \
  'test "$(jq -c .landed "$_s")" = "$(jq -c . "$_j")"'
check 'the mark says reverted, with the error' \
  'grep -q "^reverted $_old .*nobody owns.*needs y.txt" "$_m"'
(cd "$_h" && head-status --view) > "$_t/ov" 2>&1
check 'the overview says it was reverted' \
  'grep -q "^RESTACK REVERTED: " "$_t/ov"'

git -C "$_u" revert --no-edit HEAD > /dev/null && git -C "$_u" push -q origin main
upstream c.txt sea 'chore: c'
_old="$(tip)"
touch "$FAKE/down"
restack
_new="$(tip)"
settled
check 'a check that fails does not revert: head stays moved' \
  'test "$_new" != "$_old" && test "$(tip)" = "$_new" &&
   grep -q "^unchecked $_new .*head stays" "$_m"'
(cd "$_h" && head-status --view) > "$_t/ov" 2>&1
check 'the overview says it went unchecked' \
  'grep -q "^RESTACK UNCHECKED: " "$_t/ov"'
rm -f "$FAKE/down"

jq '.["abc-3-beta"].tip = "moved-since"' "$_j" > "$_j.x" && mv "$_j.x" "$_j"
(cd "$_h" && head-status broken -n) > "$_t/b" 2>&1
check 'broken -n says what it would reset, changes nothing' \
  'grep -q "would reset head" "$_t/b" && test "$(tip)" = "$_new"'
(cd "$_h" && head-status broken 'the app does not start') > "$_t/b" 2>&1
check 'broken with no ticket resets head to before' \
  'test "$(tip)" = "$_old" && grep -q "head reset" "$_t/b"'
check 'with .landed put back' \
  'test "$(jq -c .landed "$_s")" = "$(jq -c . "$_j")"'
check 'marked reverted by hand, with the why' \
  'grep -q "^reverted $_old by hand (the app does not start)" "$_m"'
(cd "$_h" && head-status broken) > "$_t/b" 2>&1
_rc=$?
check 'again: refused, head is there already' \
  'test $_rc -ne 0 && grep -q "already" "$_t/b"'

touch "$FAKE/down"
restack
settled
rm -f "$FAKE/down"
_new="$(tip)"
echo y > "$_h/y.txt"
git -C "$_h" add y.txt
git -C "$_h" commit -q -m 'by hand on head'
(cd "$_h" && head-status broken) > "$_t/b" 2>&1
_rc=$?
check 'a commit by hand since: broken refuses, head untouched' \
  'test $_rc -ne 0 && grep -q "by more than" "$_t/b" &&
   test "$(git -C "$_h" rev-parse HEAD~1)" = "$_new"'

exit $_fail
