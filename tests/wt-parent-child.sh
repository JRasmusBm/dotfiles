#!/bin/sh
#
# tests/wt-parent-child.sh [BIN] — one head per repo. `wt head` marks
# it (<repo>.head), refused while another worktree is the head; a
# ticketless one works. An existing unit joins it: `wt parent` in it,
# or `wt child <child>` in the head (the worktree named fuzzily),
# records its slug in <repo>.children; idempotent; `off` undoes it.
# Refused: no head, the head itself, a branch holding head's own
# commits (a child is built off base), each one line. Every new `wt
# add` unit joins the head; `parent off` opts out. wd parent / wd
# unparent run it per ref (a shim answers `wt ref --keyed`). `wt head
# off` drops the head and its children. Temp origin, clone and config.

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
for s in abc-2-loose abc-4-other; do
  git -C "$_t/app" worktree add -q -b "fix/jrb/$s" "$_w/$s" origin/main
  git -C "$_w/$s" commit -q --allow-empty -m "$s work"
done
git -C "$_t/app" worktree add -q -b jrb/head "$_w/head" origin/main
git -C "$_w/head" commit -q --allow-empty -m "head work"
git -C "$_t/app" worktree add -q -b fix/jrb/abc-3-onhead "$_w/abc-3-onhead" \
  jrb/head
git -C "$_w/abc-3-onhead" commit -q --allow-empty -m "abc-3 work"
_hf="$LOCAL_CONFIG/worktrees/app.head"
_cf="$LOCAL_CONFIG/worktrees/app.children"

in_wt() { _d="$1"; shift; ( cd "$_w/$_d" && wt "$@" ) >"$_t/out" 2>&1; }
rows() { cat "$_cf" 2>/dev/null | grep -cx "$1"; }

in_wt abc-2-loose parent
check 'no head: refused, one line' \
  'test $? -ne 0 && grep -q "has no head" "$_t/out" &&
   test "$(rows abc-2-loose)" = 0'
in_wt head head
check 'a ticketless head: marked' 'test $? -eq 0 && test "$(cat "$_hf")" = head'
in_wt abc-4-other head
check 'a second head: refused, one line, head kept' \
  'test $? -ne 0 && grep -q "one per repo" "$_t/out" &&
   test "$(cat "$_hf")" = head'
in_wt abc-2-loose parent head
check 'parent takes no head arg: usage' \
  'test $? -ne 0 && grep -q Usage "$_t/out"'
in_wt abc-2-loose parent
check 'parent: on head' 'test $? -eq 0 && test "$(rows abc-2-loose)" = 1'
in_wt abc-2-loose parent
check 'again: idempotent, one row' \
  'test $? -eq 0 && test "$(rows abc-2-loose)" = 1'
in_wt abc-2-loose parent off
check 'parent off: no row' 'test "$(rows abc-2-loose)" = 0'
in_wt head parent
check 'the head as child: refused' \
  'test $? -ne 0 && test "$(rows head)" = 0'
in_wt abc-3-onhead parent
check 'a branch holding head'"'"'s commits: one line, the rebase' \
  'test $? -ne 0 && grep -q "holds 1 of head" "$_t/out" &&
   grep -q "rebase --onto origin/main" "$_t/out" &&
   test "$(wc -l < "$_t/out")" -eq 1 && test "$(rows abc-3-onhead)" = 0'

in_wt abc-2-loose child loose
check 'child in a non-head: refused' \
  'test $? -ne 0 && test "$(rows abc-2-loose)" = 0'
in_wt head child loose
check 'child in the head: its child' 'test "$(rows abc-2-loose)" = 1'
in_wt head child off abc-4-other
check 'child off a non-child: refused' 'test $? -ne 0'
in_wt head child off loose
check 'child off: no row' 'test "$(rows abc-2-loose)" = 0'
in_wt head child nope
check 'no match: lists worktrees, fails' \
  'test $? -ne 0 && grep -q abc-2-loose "$_t/out"'

( cd "$_t/app" && wt add fix/jrb/abc-7-new ) > "$_t/out" 2>&1
check 'a new unit joins the head' 'test "$(rows abc-7-new)" = 1'
git -C "$_t/app" branch -q fix/jrb/abc-8-dirty jrb/head
( cd "$_t/app" && wt add fix/jrb/abc-8-dirty ) > "$_t/out" 2>&1
check 'one holding head'"'"'s commits: started, one refusal line' \
  'test -d "$_w/abc-8-dirty" && test "$(rows abc-8-dirty)" = 0 &&
   test "$(grep -c "not on head" "$_t/out")" = 1'
in_wt abc-7-new parent off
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
  | wd parent > "$_t/out" 2> "$_t/err"
check 'wd parent: joins, one line per refusal, the count' \
  'test $? -ne 0 && test "$(rows abc-2-loose)" = 1 &&
   test "$(rows abc-7-new)" = 1 && test "$(wc -l < "$_t/err")" -eq 2 &&
   grep -q "^wd parent: abc-8-dirty: " "$_t/err" &&
   grep -qx "wd parent: 2 joined, 2 refused" "$_t/out"'
printf 'abc-2-loose\nabc-4-other\n' | wd unparent > "$_t/out" 2> "$_t/err"
check 'wd unparent: off, a non-child refused in one line' \
  'test "$(rows abc-2-loose)" = 0 && test "$(wc -l < "$_t/err")" -eq 1'

in_wt abc-4-other head off
check 'head off in a non-head: refused' 'test $? -ne 0 && test -e "$_hf"'
in_wt head head off
check 'head off: no head, no children' 'test ! -e "$_hf" && test ! -e "$_cf"'
in_wt abc-4-other head
check 'then another worktree can be the head' \
  'test $? -eq 0 && test "$(cat "$_hf")" = abc-4-other'
exit $_fail
