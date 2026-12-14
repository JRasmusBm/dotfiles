#!/bin/sh
#
# tests/wt-parent-child.sh [BIN] — an existing unit joins a head:
# `wt parent <head>` in it, or `wt child <child>` in the head, names
# the worktree fuzzily (slug, ticket, words of a slug) and records
# child<TAB>head in <repo>.children; idempotent; `off` undoes it.
# Refused: a target that is no head, a would-be child that is a head,
# another head's child, or a branch holding head's own commits (a
# child is built off base), each one line. `--from <old>` moves a
# child between heads. `wt head default` (or a lone head) takes every
# new `wt add` unit; `parent off` opts out. wd parent / wd unparent
# run it per ref (a shim answers `wt ref --keyed`). A ticketless head
# works. Temp origin, clone and config.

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
check 'a branch holding head'"'"'s commits: one line, the rebase' \
  'test $? -ne 0 && grep -q "holds 1 of abc-1-threads-head" "$_t/out" &&
   grep -q "rebase --onto origin/main" "$_t/out" &&
   test "$(wc -l < "$_t/out")" -eq 1 && test "$(rows abc-3-onhead)" = 0'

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
at abc-5-kid parent --from abc-4-other-head abc-1
check 'parent --from old new: moved, one row' \
  'test $? -eq 0 && row abc-5-kid abc-1-threads-head &&
   test "$(rows abc-5-kid)" = 1'
at abc-5-kid parent --from abc-4-other-head abc-4-other-head
check '--from a head it is no child of: refused, row kept' \
  'test $? -ne 0 && row abc-5-kid abc-1-threads-head'

_df="$LOCAL_CONFIG/worktrees/app.default-head"
git -C "$_t/app" worktree add -q -b jrb/head "$_w/head" origin/main
at head head
check 'a ticketless head: marked' \
  'test $? -eq 0 && grep -qx head "$LOCAL_CONFIG/worktrees/app.heads"'
( cd "$_t/app" && wt add fix/jrb/abc-6-new ) >/dev/null 2>&1
check 'three heads, no default: a new unit joins none' \
  'test "$(rows abc-6-new)" = 0'
at head head default
check 'wt head default: the marker' 'test "$(cat "$_df")" = head'
( cd "$_t/app" && wt add fix/jrb/abc-7-new ) > "$_t/out" 2>&1
check 'a new unit joins the default head' 'row abc-7-new head'
git -C "$_t/app" branch -q fix/jrb/abc-8-dirty fix/jrb/abc-3-onhead
git -C "$_w/head" commit -q --allow-empty -m "head work"
git -C "$_t/app" branch -q -f fix/jrb/abc-8-dirty jrb/head
( cd "$_t/app" && wt add fix/jrb/abc-8-dirty ) > "$_t/out" 2>&1
check 'one holding head'"'"'s commits: started, one refusal line' \
  'test -d "$_w/abc-8-dirty" && test "$(rows abc-8-dirty)" = 0 &&
   test "$(grep -c "not head.s child" "$_t/out")" = 1'
at abc-7-new parent off
check 'parent off: opted out' 'test "$(rows abc-7-new)" = 0'

_real="$_bin/wt"
mkdir -p "$_t/shim"
cat > "$_t/shim/wt" <<SHIM
#!/bin/sh
if test "\$1 \$2" = "ref --keyed"; then
  while read -r r; do
    printf 'ref:%s\tidle\t%s\tapp\t-\t-\t-\t-\t-\t-\t-\t%s\t-\n' \
      "\$r" "\$r" "$_w/\$r"
  done
  exit 0
fi
exec "$_real" "\$@"
SHIM
chmod +x "$_t/shim/wt"
wd() { PATH="$_t/shim:$PATH" "$_bin/wd-$@"; }
printf 'abc-2-loose\nabc-7-new\nabc-8-dirty\nhead\n' \
  | wd parent head > "$_t/out" 2> "$_t/err"
check 'wd parent: joins, one line per refusal, the count' \
  'test $? -ne 0 && row abc-2-loose head && row abc-7-new head &&
   test "$(wc -l < "$_t/err")" -eq 2 && grep -q "^wd parent: abc-8-dirty: " \
   "$_t/err" && grep -qx "wd parent: 2 joined, 2 refused" "$_t/out"'
wd parent --from head abc-1 abc-2-loose abc-7-new > "$_t/out" 2>&1
check 'wd parent --from: moved' \
  'row abc-2-loose abc-1-threads-head && row abc-7-new abc-1-threads-head'
printf 'abc-2-loose\nabc-6-new\n' | wd unparent > "$_t/out" 2> "$_t/err"
check 'wd unparent: off, a non-child refused in one line' \
  'test "$(rows abc-2-loose)" = 0 && test "$(wc -l < "$_t/err")" -eq 1'

at head head off
check 'head off on the default: marker gone' 'test ! -e "$_df"'
exit $_fail
