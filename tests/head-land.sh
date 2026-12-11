#!/bin/sh
#
# tests/head-land.sh [BIN] — `head-status land <sha>`, run in a child:
# fast-forwards head, replays a pick prepared on an older tip, bounces
# a conflict with head's tip and the files (the second bounce names
# the overlapping tickets, and the overview shows a HOTSPOT), refuses
# a dirty head worktree, and queues two lands on one lock. Temp repo,
# HOME and LOCAL_CONFIG; no origin remote, so no gh call and no push.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(cd "$(mktemp -d /tmp/hld.XXXX)" && pwd -P)"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
export HOME="$_t/home" LOCAL_CONFIG="$_t/cfg" XDG_CACHE_HOME="$_t/cache"
mkdir -p "$HOME" "$LOCAL_CONFIG/worktrees"
export PATH="$_bin:$PATH"
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath \
  GIT_CONFIG_VALUE_0=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t \
  GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

_fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; _fail=1; fi; }

_r="$_t/app"
git init -q -b main "$_r"
printf 'one\ntwo\nthree\n' > "$_r/a.txt"
git -C "$_r" add a.txt
git -C "$_r" commit -q -m init
git -C "$_r" update-ref refs/remotes/origin/main main
git -C "$_r" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
git -C "$_r" worktree add -q -b feat/me/abc-1-head "$_r/.worktrees/abc-1-head"
_h="$_r/.worktrees/abc-1-head"
printf 'abc-1-head\n' > "$LOCAL_CONFIG/worktrees/app.heads"
_base="$(git -C "$_h" rev-parse HEAD)"

child() {  # slug, file, line, subject: a child's pick off $_base
  git -C "$_r" worktree add -q -b "fix/me/$1" "$_r/.worktrees/$1" "$_base"
  printf '%s\tabc-1-head\n' "$1" >> "$LOCAL_CONFIG/worktrees/app.children"
  printf '%s\n' "$3" > "$_r/.worktrees/$1/$2"
  git -C "$_r/.worktrees/$1" add "$2"
  git -C "$_r/.worktrees/$1" commit -q -m "$4"
}
land() { (cd "$_r/.worktrees/$1" && head-status land HEAD) \
  > "$_t/out" 2> "$_t/err"; }
tip() { git -C "$_h" rev-parse HEAD; }

child abc-2-alpha a.txt 'alpha' 'feat(alpha): rewrite a (ABC-2)'
land abc-2-alpha
check 'a pick off head tip fast-forwards head' \
  'test "$(tip)" = "$(git -C "$_r/.worktrees/abc-2-alpha" rev-parse HEAD)"'
check 'it prints the landed sha' 'grep -q "^landed " "$_t/out"'
check 'head worktree is reset to it' 'test "$(cat "$_h/a.txt")" = alpha'

child abc-3-beta b.txt 'beta' 'feat(beta): add b (ABC-3)'
land abc-3-beta
check 'a pick off an older tip replays onto head' \
  'test "$(cat "$_h/b.txt")" = beta && test "$(cat "$_h/a.txt")" = alpha'
check 'the replay keeps its subject on top of head' \
  'test "$(git -C "$_h" log -1 --format=%s)" = "feat(beta): add b (ABC-3)"'

child abc-4-gamma a.txt 'gamma' 'feat(gamma): also rewrite a (ABC-4)'
_was="$(tip)"
land abc-4-gamma; _rc=$?
check 'a conflict exits 1 and leaves head' \
  'test "$_rc" = 1 && test "$(tip)" = "$_was"'
check 'it names head tip and the files' \
  'grep -q "head is now $_was" "$_t/err" && grep -q "^files: a.txt" "$_t/err"'
check 'the first bounce is no hotspot' '! grep -q hotspot "$_t/err"'
land abc-4-gamma
check 'the second bounce names the overlapping ticket' \
  'grep -q "hotspot: .*overlaps ABC-2" "$_t/err"'
(cd "$_h" && head-status) > "$_t/ov"
check 'the overview shows the hotspot and cues the agents' \
  'grep -q "^HOTSPOT ABC-4: bounced 2× landing, overlaps ABC-2" "$_t/ov" &&
   grep -q "^JUDGMENT DUE: .*1 hotspots → .*restack subagent" "$_t/ov"'

echo dirty > "$_h/a.txt"
child abc-5-delta d.txt 'delta' 'feat(delta): add d (ABC-5)'
_was="$(tip)"
land abc-5-delta; _rc=$?
check 'a dirty head worktree refuses and leaves head' \
  'test "$_rc" != 0 && test "$(tip)" = "$_was" &&
   grep -q "uncommitted changes" "$_t/err"'
git -C "$_h" checkout -q -- a.txt

child abc-6-eps e.txt 'eps' 'feat(eps): add e (ABC-6)'
(cd "$_r/.worktrees/abc-5-delta" && head-status land HEAD) \
  > "$_t/o5" 2>&1 &
(cd "$_r/.worktrees/abc-6-eps" && head-status land HEAD) > "$_t/o6" 2>&1
wait
check 'two lands at once both land, one after the other' \
  'grep -q "^landed" "$_t/o5" && grep -q "^landed" "$_t/o6" &&
   test -f "$_h/d.txt" && test -f "$_h/e.txt" &&
   test "$(git -C "$_h" rev-list --count "$_base"..HEAD)" = 4'

exit "$_fail"
