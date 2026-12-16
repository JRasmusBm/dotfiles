#!/bin/sh
#
# tests/head-restack-auto.sh [BIN] — sync's `head-status restack
# --auto` keeps a head that is only behind base up to date: it fetches
# base and moves head onto its tip HEAD_STATUS_RESTACK_EVERY seconds
# after head last moved there, a hand restack counting, a pass skipped
# (a dirty head) not; a running load check holds no pass. A fetch that fails or
# hangs past HEAD_STATUS_FETCH_WAIT is logged and the pass goes on; a
# conflict with no child to park waits as long as a move. An undone
# restack's base tip is not caught up onto again; an untracked file in
# the way or a merge commit on head holds the catch-up, marked, while
# drops and folds go on. In a whole `head-status sync`, a catch-up that
# is due goes before autoland, so a child with a new tip at every pass
# can't put it off, and a render that runs out of time keeps the last
# cache and stops neither. Temp repo with a bare origin, HOME and
# LOCAL_CONFIG; wt-tell and gh faked, the load check a trusted fake
# that answers clean, or hangs.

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
cat > "$FAKE/bin/left-ssh" <<'EOF2'
#!/usr/bin/env python3
# Fails at once, a process in its own session still holding stderr.
import subprocess, sys
subprocess.Popen(['sleep', '4'], stdout=subprocess.DEVNULL,
                 start_new_session=True)
sys.exit(1)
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
_held="$_c/.held-abc-1-head"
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
stamped() { test -n "$(find "$_st" -mmin -50)"; }  # since hour_passes
nearly_due() { touch -t "$(date -v-55M +%Y%m%d%H%M)" "$_st" 2> /dev/null ||
  touch -d '55 minutes ago' "$_st"; }
commit() {  # file, line, subject: a commit made on head itself
  echo "$2" > "$_h/$1"
  git -C "$_h" add "$1"
  git -C "$_h" commit -q -m "$3"
}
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
for _i in $(seq 100); do test -f "$FAKE/running" && break; sleep 0.2; done
base_moves c.txt 5
hour_passes
_was="$(tip)"
auto
check 'a running load check is not waited for: the next pass moves' \
  'test "$(tip)" != "$_was" && on_tip &&
   grep -q "^checking $(tip) .*once the running one ends" "$_m"'
rm "$FAKE/hang"
checked
check 'once it ends, head'"'"'s newest tip is checked next' \
  'grep -q "; loads$" "$_m"'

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
   grep -q "^head-status restack abc-1-head: fetch origin/main failed: \
fatal: .*nowhere.git" "$_t/err"'
git -C "$_r" remote set-url origin ssh://nowhere.invalid/app.git
_at="$(date +%s)"
GIT_SSH_COMMAND=slow-ssh HEAD_STATUS_FETCH_WAIT=1 auto
check 'a fetch that hangs is stopped, its ssh too, and logged' \
  'test $(($(date +%s) - _at)) -lt 15 && test -s "$FAKE/ssh" &&
   ! kill -0 "$(cat "$FAKE/ssh")" 2> /dev/null &&
   grep -q "fetch origin/main failed: no answer in 1s$" "$_t/err"'
GIT_SSH_COMMAND=left-ssh HEAD_STATUS_FETCH_WAIT=1 auto
_rc=$?
check 'a fetch whose git is gone, its pipe held: logged, no traceback' \
  'test $_rc = 0 && ! grep -q Traceback "$_t/err" &&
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
sync
check 'sync, catch-up due, the check still running: both move head' \
  'test "$(cat "$_h/b.txt" "$_h/c.txt" | xargs)" = "3 9" && on_tip'
rm "$FAKE/hang"
checked
git -C "$_r" config --unset remote.origin.uploadpack

cat > "$FAKE/bin/jrb-hook" <<EOF2
#!/bin/sh
test "\$2" != children || echo "\$3" >> "$FAKE/children"
exec "$_bin/jrb-hook" "\$@"
EOF2
chmod +x "$FAKE/bin/jrb-hook"
_view="$XDG_CACHE_HOME/head-status/app/abc-1-head"
echo 'the last render' > "$_view"
base_moves c.txt 10
hour_passes
child_moves 4
(export HEAD_STATUS_RENDER_WAIT=0.01; sync)
check 'sync, the render past its time: logged, the cache kept, no hook' \
  'grep -q "head-status sync: abc-1-head timed out$" "$_t/sync.log" &&
   test "$(cat "$_view")" = "the last render" &&
   test ! -f "$FAKE/children"'
check 'and head still catches up and lands' \
  'test "$(cat "$_h/b.txt" "$_h/c.txt" | xargs)" = "4 10" && on_tip'
checked
sync
check 'the next render in time: the cache written, the hook run' \
  '! grep -q "the last render" "$_view" && test -s "$FAKE/children"'
checked

nearly_due
commit o.txt o 'chore: no ticket'
auto
check 'an orphan dropped onto the merge-base does not use up the hour' \
  '! test -f "$_h/o.txt" && ! stamped'
checked
commit y.txt y 'feat: y (ABC-2)'
base_moves y.txt y
git -C "$_r" fetch -q origin
auto
check 'an in-base commit dropped inside the hour: onto the tip, stamped' \
  'on_tip && ! git -C "$_h" log --format=%s origin/main..HEAD |
   grep -q "feat: y" && stamped'
checked
_clean="$(tip)"

printf '#!/bin/sh\nexit 1\n' > "$FAKE/bin/gh"  # no PR list: no orphans
rm "$_c/.prs.json"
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

commit w.txt w 'feat: w (ABC-9)'
commit w.txt w2 'style: prettier (pre-push)'
hook_fix() { git -C "$_h" log --format=%s origin/main..HEAD |
  grep -q 'style: prettier'; }
hour_passes
auto
check 'a catch-up that conflicts, a hook fix on head: marked, stamped' \
  'hook_fix && grep -q "^conflict " "$_m" && stamped'
auto
check 'and the next pass folds the hook fix without the catch-up' \
  '! hook_fix && ! on_tip && test "$(cat "$_h/w.txt")" = w2'
checked

git -C "$_h" reset -q --hard "$_clean"
undo() { (cd "$_h" && head-status broken 'base is broken') \
  > "$_t/out" 2> "$_t/err"; }
hour_passes
auto
checked
undo
hour_passes
auto
check 'an undone catch-up is not redone onto the same base tip' \
  'test "$(tip)" = "$_clean" && grep -q "^reverted $_clean " "$_m"'
checked
(cd "$_h" && head-status restack) > /dev/null 2>&1
check 'by hand it is' 'on_tip'
checked
hour_passes
base_moves c.txt 10
git -C "$_r" fetch -q origin
undo
auto
check 'an undo starts the hour again' 'test "$(tip)" = "$_clean"'
checked
hour_passes
auto
check 'then head catches up with the tip base moved to since' 'on_tip'
checked

_was="$(tip)"
echo mine > "$_h/new.txt"
echo mine > "$_h/dir"
base_moves new.txt base
hour_passes
auto
check 'an untracked file where base adds one: head held, the file kept' \
  'test "$(tip)" = "$_was" && test "$(cat "$_h/new.txt")" = mine &&
   grep -q "^$_was .*new.txt" "$_held" && ! stamped'
(cd "$_h" && head-status --view) > "$_t/ov" 2> /dev/null
check 'the overview says so' 'grep -q "^HEAD HELD: .*new.txt" "$_t/ov"'
echo new.txt >> "$_r/.git/info/exclude"
echo "unchecked $_was restacked" > "$_m"
rm "$_held"
auto
(cd "$_h" && head-status --view) > "$_t/ov" 2> /dev/null
check 'an ignored one too; said beside a failed check, not instead' \
  'test "$(tip)" = "$_was" && test "$(cat "$_h/new.txt")" = mine &&
   grep -q "^HEAD HELD: .*new.txt" "$_t/ov" &&
   grep -q "^RESTACK UNCHECKED: " "$_t/ov"'
commit w.txt w 'feat: w (ABC-2)'
commit w.txt w2 'style: prettier (pre-push)'
auto
check 'held, a hook fix is still folded, the hour not used up' \
  '! hook_fix && ! on_tip && test "$(cat "$_h/new.txt")" = mine &&
   ! stamped'
checked
rm "$_h/new.txt"
mkdir "$_t/dev/dir"
base_moves dir/x.txt base
_was="$(tip)"
auto
check 'an untracked file where base adds a directory holds it too' \
  'test "$(tip)" = "$_was" && test "$(cat "$_h/dir")" = mine &&
   grep -q "^$_was .*dir" "$_held"'
rm "$_h/dir"
auto
check 'the files gone, the next pass moves, no longer held' \
  'on_tip && stamped && test ! -s "$_held"'
checked

git -C "$_h" checkout -q -b side
commit s.txt s 'feat: s (ABC-2)'
git -C "$_h" checkout -q feat/me/abc-1-head
git -C "$_h" merge -q --no-ff --no-commit side > /dev/null 2>&1
commit glue.txt glue 'Merge side (ABC-2)'
_was="$(tip)"
base_moves c.txt 11
hour_passes
auto
check 'a merge commit on head: held, its own content kept' \
  'test "$(tip)" = "$_was" && test "$(cat "$_h/glue.txt")" = glue &&
   grep -q "^$_was .*merge commit" "$_held" && ! stamped'
(cd "$_h" && head-status restack) > /dev/null 2>&1
check 'by hand it moves, and an undo would not show the old hold' \
  'test "$(tip)" != "$_was" && test ! -s "$_held"'
exit $_fail
