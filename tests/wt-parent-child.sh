#!/bin/sh
#
# tests/wt-parent-child.sh [BIN] — an existing unit joins a head:
# `wt parent <head>` in it, or `wt child <child>` in the head, names
# the worktree fuzzily (slug, ticket, words of a slug) and records
# child<TAB>head in <repo>.children; idempotent; `off` undoes it.
# Refused: a target that is no head, a would-be child that is a head,
# another head's child, or a branch holding head's own commits (a
# child is built off base). Temp origin, clone and config.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(cd "$(mktemp -d /tmp/wtpc.XXXX)" && pwd -P)"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
export LOCAL_CONFIG="$_t/cfg" GIT_CONFIG_GLOBAL=/dev/null \
  GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t \
  GIT_COMMITTER_EMAIL=t@t PATH="$_bin:$PATH"
unset CLAUDECODE CLAUDE_CODE_SESSION_ID
_fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; _fail=1; fi; }

mkdir -p "$LOCAL_CONFIG/worktrees"
git init -q --bare -b main "$_t/origin.git"
git clone -q "$_t/origin.git" "$_t/app" 2>/dev/null
git -C "$_t/app" commit -q --allow-empty -m base
git -C "$_t/app" push -q origin main
git -C "$_t/app" remote set-head origin main
_w="$_t/app/.worktrees"
for s in abc-1-threads-head abc-2-loose abc-4-other-head abc-5-kid; do
  git -C "$_t/app" worktree add -q -b "fix/jrb/$s" "$_w/$s" origin/main
  git -C "$_w/$s" commit -q --allow-empty -m "$s work"
done
git -C "$_t/app" worktree add -q -b fix/jrb/abc-3-onhead "$_w/abc-3-onhead" \
  fix/jrb/abc-1-threads-head
git -C "$_w/abc-3-onhead" commit -q --allow-empty -m "abc-3 work"
printf 'abc-1-threads-head\nabc-4-other-head\n' \
  > "$LOCAL_CONFIG/worktrees/app.heads"
_cf="$LOCAL_CONFIG/worktrees/app.children"
printf 'abc-5-kid\tabc-4-other-head\n' > "$_cf"

at() { _d="$1"; shift; ( cd "$_w/$_d" && wt "$@" ) >"$_t/out" 2>&1; }
rows() { grep -c "^$1	" "$_cf"; }
row() { grep -qx "$1	$2" "$_cf"; }

at abc-2-loose parent
check 'no args: usage, fails' 'test $? -ne 0 && grep -q Usage "$_t/out"'
at abc-2-loose parent thr-head
check 'parent by slug words: the head'"'"'s child' \
  'row abc-2-loose abc-1-threads-head'
at abc-2-loose parent threads head
check 'again: idempotent, one row' \
  'test $? -eq 0 && test "$(rows abc-2-loose)" = 1'
at abc-2-loose parent off
check 'parent off: no row' 'test "$(rows abc-2-loose)" = 0'
at abc-2-loose parent ABC-1
check 'parent by ticket id' 'row abc-2-loose abc-1-threads-head'
at abc-2-loose parent off
at abc-2-loose parent head
check 'ambiguous words: lists both, fails, no row' \
  'test $? -ne 0 && grep -q abc-4-other-head "$_t/out" &&
   test "$(rows abc-2-loose)" = 0'
at abc-2-loose parent abc-5-kid
check 'a target that is no head: refused' \
  'test $? -ne 0 && test "$(rows abc-2-loose)" = 0'
at abc-4-other-head parent abc-1
check 'a head as child: refused' \
  'test $? -ne 0 && test "$(rows abc-4-other-head)" = 0'
at abc-5-kid parent abc-1
check 'another head'"'"'s child: refused, row kept' \
  'test $? -ne 0 && row abc-5-kid abc-4-other-head &&
   test "$(rows abc-5-kid)" = 1'
at abc-3-onhead parent abc-1
check 'a branch holding head'"'"'s commits: refused, names them' \
  'test $? -ne 0 && grep -q "abc-1-threads-head work" "$_t/out" &&
   grep -q "rebase --onto origin/main" "$_t/out" &&
   test "$(rows abc-3-onhead)" = 0'

at abc-2-loose child loose
check 'child in a non-head: refused' \
  'test $? -ne 0 && test "$(rows abc-2-loose)" = 0'
at abc-1-threads-head child loose
check 'child in the head: its child' 'row abc-2-loose abc-1-threads-head'
at abc-1-threads-head child off abc-5-kid
check 'child off another head'"'"'s child: refused, row kept' \
  'test $? -ne 0 && row abc-5-kid abc-4-other-head'
at abc-1-threads-head child off loose
check 'child off: no row' 'test "$(rows abc-2-loose)" = 0'
at abc-1-threads-head child nope
check 'no match: lists worktrees, fails' \
  'test $? -ne 0 && grep -q abc-2-loose "$_t/out"'
exit $_fail
