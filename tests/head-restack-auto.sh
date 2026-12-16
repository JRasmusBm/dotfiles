#!/bin/sh
#
# tests/head-restack-auto.sh [BIN] — sync's `head-status restack
# --auto` keeps a head that is only behind base up to date: it fetches
# base and moves head onto its tip HEAD_STATUS_RESTACK_EVERY seconds
# after head last moved there, a hand restack counting, a pass skipped
# (a dirty head, a running load check) not. A fetch that fails or
# hangs past HEAD_STATUS_FETCH_WAIT is logged and the pass goes on; a
# conflict with no child to park waits as long as a move. In a whole
# `head-status sync`, a catch-up that is due goes before autoland, so
# a child with a new tip at every pass can't put it off. Temp repo
# with a bare origin, HOME and LOCAL_CONFIG; wt-tell and gh faked, the
# load check a trusted fake that answers clean, or hangs.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(cd "$(mktemp -d /tmp/hau.XXXX)" && pwd -P)"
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
printf '#!/bin/sh\n' > "$FAKE/bin/wt-tell"
cat > "$FAKE/bin/slow-ssh" <<'EOF2'
#!/bin/sh
echo $$ > "$FAKE/ssh"
exec sleep 30
EOF2
cat > "$FAKE/bin/pack-once-checking" <<'EOF2'
#!/bin/sh
# Serves a fetch once the check autoland started, if any, is running.
for _i in $(seq 100); do
  grep -q '^checking' "$AMARK" && ! test -f "$FAKE/running" || break
  sleep 0.2
done
exec git upload-pack "$@"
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
mkdir "$_r/.jrb"
cat > "$_r/.jrb/wt-hook" <<'EOF2'
#!/bin/sh
test "$1" = head-check || exit 1
touch "$FAKE/running"
while test -f "$FAKE/hang"; do sleep 0.2; done
rm "$FAKE/running"
EOF2
chmod +x "$_r/.jrb/wt-hook"
trust-digest "$_r/.jrb/wt-hook" >> "$HOME/..dev.digests"
printf '.jrb\n' > "$_r/.git/info/exclude"
git -C "$_r" add a.txt
git -C "$_r" commit -q -m init
git clone -q --bare "$_r" "$_o"
git clone -q "$_o" "$_t/dev"
git -C "$_r" remote add origin "$_o"
git -C "$_r" fetch -q origin
git -C "$_r" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
git -C "$_r" worktree add -q -b feat/me/abc-1-head "$_r/.worktrees/abc-1-head"
_h="$_r/.worktrees/abc-1-head"
printf 'abc-1-head\n' > "$LOCAL_CONFIG/worktrees/app.head"
git -C "$_r" worktree add -q -b fix/me/abc-2-b "$_r/.worktrees/abc-2-b"
printf 'abc-2-b\n' > "$LOCAL_CONFIG/worktrees/app.children"
echo b > "$_r/.worktrees/abc-2-b/b.txt"
git -C "$_r/.worktrees/abc-2-b" add b.txt
git -C "$_r/.worktrees/abc-2-b" commit -q -m 'feat: b (ABC-2)'

_c="$XDG_CACHE_HOME/head-status/app"
_st="$_c/.restacked-abc-1-head"
_m="$_c/.restack-abc-1-head"
export AMARK="$_c/.autoland-abc-1-head"
auto() { (cd "$_h" && head-status restack --auto) > "$_t/out" 2> "$_t/err"; }
tip() { git -C "$_h" rev-parse HEAD; }
pushed() { git -C "$_o" rev-parse main; }
known() { git -C "$_r" rev-parse origin/main; }
on_tip() {
  git -C "$_h" merge-base --is-ancestor "$(pushed)" HEAD 2> /dev/null
}
base_moves() {  # file, line: a commit on origin's main, not fetched
  echo "$2" > "$_t/dev/$1"
  git -C "$_t/dev" add "$1"
  git -C "$_t/dev" commit -q -m "chore: base writes $1"
  git -C "$_t/dev" push -q origin main
}
hour_passes() { touch -t "$(date -v-61M +%Y%m%d%H%M)" "$_st" 2> /dev/null ||
  touch -d '61 minutes ago' "$_st"; }
checked() {  # until the detached load check is done
  for _i in $(seq 50); do
    grep -qs '^checking' "$_m" "$AMARK" || break; sleep 0.2; done
  sleep 0.3
}

(cd "$_h" && HEAD_STATUS_CHECK_FG=1 head-status autoland) 2> /dev/null
base_moves c.txt 1
auto
check 'a head only behind base: base fetched, head moved onto its tip' \
  'on_tip && test "$(cat "$_h/b.txt" "$_h/c.txt" | xargs)" = "b 1" &&
   test ! -s "$_t/out"'
checked

base_moves c.txt 2
_was="$(tip)"
_ref="$(known)"
auto
check 'inside the hour: neither fetched nor moved' \
  'test "$(tip)" = "$_was" && test "$(known)" = "$_ref"'
hour_passes
auto
check 'once the hour is up it moves again' 'on_tip && test "$(tip)" != "$_was"'
checked

base_moves c.txt 3
hour_passes
_mark="$(cat "$_m")"
echo dirt >> "$_h/a.txt"
_was="$(tip)"
auto
check 'a dirty head is skipped, the last restack'"'"'s outcome kept' \
  'test "$(tip)" = "$_was" && test "$(cat "$_m")" = "$_mark"'
git -C "$_h" checkout -q a.txt
auto
check 'the skipped pass did not use up the hour: the next one moves' 'on_tip'
checked

touch "$FAKE/hang"
base_moves c.txt 4
hour_passes
auto
base_moves c.txt 5
hour_passes
_was="$(tip)"
auto
check 'a running load check is waited for' \
  'test "$(tip)" = "$_was" && ! on_tip && grep -q "^checking $_was " "$_m"'
rm "$FAKE/hang"
checked
auto
check 'and once it ends the next pass moves' 'on_tip'
checked

base_moves c.txt 6
hour_passes
(cd "$_h" && head-status restack) > /dev/null 2>&1
checked
base_moves c.txt 7
_was="$(tip)"
auto
check 'a hand restack counts as the last one' 'test "$(tip)" = "$_was"'

hour_passes
git -C "$_r" remote set-url origin "$_t/nowhere.git"
auto
_rc=$?
check 'a failed fetch: one log line, exit 0, head left where it was' \
  'test $_rc = 0 && test "$(tip)" = "$_was" &&
   test "$(wc -l < "$_t/err" | tr -d " ")" = 1 &&
   grep -q "^head-status restack abc-1-head: fetch origin/main failed: ." \
     "$_t/err"'
git -C "$_r" remote set-url origin ssh://nowhere.invalid/app.git
_at="$(date +%s)"
GIT_SSH_COMMAND=slow-ssh HEAD_STATUS_FETCH_WAIT=1 auto
check 'a fetch that hangs is stopped, its ssh too, and logged' \
  'test $(($(date +%s) - _at)) -lt 15 && test -s "$FAKE/ssh" &&
   ! kill -0 "$(cat "$FAKE/ssh")" 2> /dev/null &&
   grep -q "fetch origin/main failed: no answer in 1s$" "$_t/err"'
git -C "$_r" fetch -q "$_o" main
git -C "$_r" update-ref refs/remotes/origin/main FETCH_HEAD
git -C "$_r" remote set-url origin "$_t/nowhere.git"
auto
check 'a failed fetch still moves head onto the base it has' \
  'on_tip && grep -q "fetch origin/main failed" "$_t/err"'
checked
git -C "$_r" remote set-url origin "$_o"

sync() { WT_SYNC_REPOS="$_r" head-status sync 2>> "$_t/sync.log"; }
child_moves() {  # line: a new tip on the child's branch
  echo "$1" > "$_r/.worktrees/abc-2-b/b.txt"
  git -C "$_r/.worktrees/abc-2-b" commit -q -a -m "feat: b $1 (ABC-2)"
}
check_runs() {
  for _i in $(seq 100); do
    test -f "$FAKE/running" && break; sleep 0.2; done
}
git -C "$_r" config remote.origin.uploadpack pack-once-checking
touch "$FAKE/hang"
child_moves 2
sync
check_runs
check 'sync, catch-up not due: the child'"'"'s new tip lands, its check hangs' \
  'test "$(cat "$_h/b.txt")" = 2 && grep -q "^checking " "$AMARK"'
base_moves c.txt 9
hour_passes
child_moves 3
_was="$(tip)"
sync
check 'sync, catch-up due, the check still running: head stays' \
  'test "$(tip)" = "$_was"'
rm "$FAKE/hang"
checked
touch "$FAKE/hang"
sync
check 'the first sync after the check catches up, a newer child tip or not' \
  'on_tip'
check_runs
rm "$FAKE/hang"
checked
sync
check 'and the child'"'"'s tip lands once the catch-up'"'"'s check ends' \
  'test "$(cat "$_h/b.txt" "$_h/c.txt" | xargs)" = "3 9" && on_tip'
checked
git -C "$_r" config --unset remote.origin.uploadpack
rm "$_c/.prs.json"  # sync's, else the next case has a PR list

printf '#!/bin/sh\nexit 1\n' > "$FAKE/bin/gh"  # no PR list: no orphans
echo head > "$_h/z.txt"
git -C "$_h" add z.txt
git -C "$_h" commit -q -m 'feat: z (ABC-9)'
base_moves z.txt base
hour_passes
_was="$(tip)"
auto
check 'a conflict with no child to park leaves head, marked' \
  'test "$(tip)" = "$_was" && grep -q "^conflict $_was waits on ABC-9 " "$_m"'
_ref="$(known)"
base_moves c.txt 8
auto
check 'and is tried again after the hour, not every minute' \
  'test "$(known)" = "$_ref"'
exit $_fail
