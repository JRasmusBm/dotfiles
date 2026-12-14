#!/bin/sh
#
# tests/head-start.sh [HOOK] — claude/head-start.sh tells a session in
# a head's worktree to load head-branch and shows the cached overview
# (not the cards) with its age, or a live head-status run without a
# cache; a head's child is told to run head-child (RAS-195); a
# worktree on no head or the main checkout gets nothing. Temp repo, config
# and cache; head-status is a fake.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_hook="${1:-$_root/claude/head-start.sh}"
_t="$(cd "$(mktemp -d /tmp/hsk.XXXX)" && pwd -P)"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
export LOCAL_CONFIG="$_t/cfg" XDG_CACHE_HOME="$_t/cache" \
  GIT_CONFIG_GLOBAL=/dev/null PATH="$_t/bin:$PATH"
_fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; _fail=1; fi; }

_r="$_t/app"
git init -q "$_r"
git -C "$_r" -c user.name=t -c user.email=t@t commit -q --allow-empty -m i
for s in abc-1-head abc-2-child abc-3-loose abc-4-orphan; do
  git -C "$_r" worktree add -q -b "$s" "$_r/.worktrees/$s"
done
mkdir -p "$_t/cfg/worktrees" "$_t/bin"
echo abc-1-head > "$_t/cfg/worktrees/app.heads"
printf 'abc-2-child\tabc-1-head\nabc-4-orphan\tabc-0-gone\n' \
  > "$_t/cfg/worktrees/app.children"
printf '#!/bin/sh\necho "live overview from $(pwd -P)"\n' \
  > "$_t/bin/head-status"
chmod +x "$_t/bin/head-status"
run() { printf '{"cwd":"%s"}' "$1" | sh "$_hook"; }

run "$_r/.worktrees/abc-1-head" > "$_t/live"
check 'head, no cache: the nudge, then a live run in the head' \
  'grep -q "^This worktree is a head branch: load the head-branch skill" \
     "$_t/live" &&
   grep -qx "live overview from $_r/.worktrees/abc-1-head" "$_t/live"'

mkdir -p "$_t/cache/head-status/app"
printf 'abc-1-head: 2 commits\nSTALLED\n ABC-2\n## ABC-2 card\nbody\n' \
  > "$_t/cache/head-status/app/abc-1-head"
run "$_r/.worktrees/abc-1-head" > "$_t/cached"
check 'head with a cache: its overview and age, no cards' \
  'grep -q "^head-status overview, 0m old" "$_t/cached" &&
   grep -qx " ABC-2" "$_t/cached" && ! grep -q "^## " "$_t/cached" &&
   ! grep -q "live overview" "$_t/cached"'

check 'a child: run head-child, no overview' \
  'test "$(run "$_r/.worktrees/abc-2-child")" = "This worktree is head \
branch abc-1-head'"'"'s child: run the head-child skill before your next \
step, its rules are yours."'
check 'a worktree on no head says nothing' \
  'test -z "$(run "$_r/.worktrees/abc-3-loose")"'
check 'a child of a head no longer marked says nothing' \
  'test -z "$(run "$_r/.worktrees/abc-4-orphan")"'
check 'the main checkout says nothing' 'test -z "$(run "$_r")"'
exit $_fail
