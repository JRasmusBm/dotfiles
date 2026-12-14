#!/bin/sh
#
# tests/topic.sh — bin/topic and `wt settopic`: the first run seeds
# topics from prio once; ls shows names and Linear ids; mv renames
# only; link sets a topic's Linear grouping and reads its tickets into
# the cache; set (wt settopic) moves a ticket into a linked topic's
# grouping in Linear, else writes a local override; merge sets every
# member of one topic into another; wt-ls's topic_of
# reads all of it. Linear is tests/prio-linear-fake; a temp
# LOCAL_CONFIG and repo, nothing real touched.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_t="$(mktemp -d /tmp/tpc.XXXX)"
test -n "${KEEP:-}" && echo "$_t" || trap 'rm -rf "$_t"' EXIT
unset TMUX TMUX_PANE
export LOCAL_CONFIG="$_t/cfg" HOME="$_t/home" GIT_CONFIG_NOSYSTEM=1 \
  PRIO_LINEAR_CMD="$_root/tests/prio-linear-fake" PRIO_FAKE="$_t/fake.json"
export PATH="$_root/bin:$PATH"
mkdir -p "$LOCAL_CONFIG" "$HOME"
_c="$LOCAL_CONFIG"

_pass=0 _fail=0
_check() {
  if eval "$2"; then _pass=$((_pass + 1)); echo "ok   $1"
  else _fail=$((_fail + 1)); echo "FAIL $1"; fi
}
# topic_of as wt-ls calls it: the name for a branch, `-` for none.
_of() {
  python3 -c 'import sys
from importlib.machinery import SourceFileLoader as L
t = L("t", sys.argv[1]).load_module().topic_of((sys.argv[2], ""))
print(t[1] if t else "-")' "$_root/bin/topic" "$1"
}

cat > "$_c/priorities" <<X
# a comment
Ship it: the first
  in label:x
Second with no colon
X
printf 'Ship it: the first\tX-14\topen\tt\n' > "$_c/priorities.tickets"
printf '1\tlinear\t2\tSecond with no colon\tX-12 X-99
1\tlinear\t3\tDropped: gone\tX-13\n' > "$_c/priorities.log"
cat > "$PRIO_FAKE" <<X
{"project:abc12345": ["X-50 started me t", "X-51 started - not mine"],
 "label:x": ["X-14 started me t", "X-70 started me t"],
 "parent:AB-1": [],
 "issues": {"X-60": {"x": 1}, "X-14": {"x": 1}, "X-70": {"x": 1}}}
X

_check "seed: first run makes topics from prio's ranked outcomes" \
  'test "$(topic)" = "$(printf "Ship it         label:x\nSecond with no")" \
    && test "$(cut -f1,2 "$_c/topics" | tr "\t\n" ":;")" = \
      "t1:Ship it;t2:Second with no;"'
_check "seed: tickets prio tied to them, a dropped outcome's left out" \
  'test "$(tr "\t\n" ":;" < "$_c/topics.tickets")" = \
    "X-12:t2;X-14:t1;X-99:t2;" && test "$(_of fix/x-13)" = -'
_check "seed: only once (a later prio outcome is not a topic)" \
  'printf "Third: new\n" >> "$_c/priorities" && topic >/dev/null \
    && test "$(wc -l < "$_c/topics")" -eq 2'
_check "of: a branch naming a ticket is in its topic" \
  'test "$(_of fix/x-12)" = "Second with no"'
_check "mv: only the name changes, membership follows at once" \
  'topic mv second "Later stuff" \
    && grep -qx "t2	Later stuff	" "$_c/topics" \
    && test "$(_of fix/x-12)" = "Later stuff"'
_check "mv: refuses a taken name, an unknown one lists the names" \
  '! topic mv later "ship it" 2>/dev/null \
    && topic mv nope x 2>&1 | grep -q "topics: Ship it, Later stuff"'
_check "link: a project URL; ls shows its URL, tickets join, old ones go" \
  'topic link later https://linear.app/w/project/ux-ws-abc12345/overview \
    && topic | grep -Eqx "Later stuff +https://linear.app/w/project/ux-ws-abc12345" \
    && test "$(_of fix/x-50)" = "Later stuff" \
    && test "$(_of fix/x-51)" = - && test "$(_of fix/x-12)" = -'
_check "link: an unknown name makes the topic; a bad link is refused" \
  'topic link Parented AB-1 && topic | grep -Eqx "Parented +AB-1" \
    && ! topic link Parented "not a link" 2>/dev/null'
_check "add: a local topic; a taken name is refused" \
  'topic add Local && topic | grep -qx Local \
    && ! topic add local 2>/dev/null'
_check "sync: linked topics gain their new tickets, keep the rest" \
  'topic sync && test "$(_of fix/x-70)" = "Ship it" \
    && test "$(_of fix/x-50)" = "Later stuff"'
_check "set: unlinked topic writes a local override, which wins" \
  'topic set local fix/x-14 >/dev/null && test "$(_of fix/x-14)" = Local \
    && topic set local feat/no-ticket >/dev/null \
    && test "$(_of feat/no-ticket)" = Local'
_check "set: linked topic moves the ticket in Linear, drops the override" \
  'topic set later fix/x-14 >/dev/null \
    && grep -q "update id-X-14 {\"projectId\": \"proj-abc12345\"}" \
      "$PRIO_FAKE.calls" \
    && test "$(_of fix/x-14)" = "Later stuff" \
    && ! grep -q "^X-14	" "$_c/topics.members"'
_check "sync: a ticket in two linked topics stays where set put it" \
  'printf "{\"project:abc12345\": [\"X-14 started me t\"], \"label:x\": [\"X-14 started me t\"], \"parent:AB-1\": []}" \
    > "$_t/two.json" && PRIO_FAKE="$_t/two.json" topic sync \
    && test "$(_of fix/x-14)" = "Later stuff"'
_check "set: an unknown topic lists the names, changes nothing" \
  'cp "$_c/topics.members" "$_t/m" \
    && topic set zzz fix/x-60 2>&1 | grep -q "names no topic" \
    && cmp -s "$_c/topics.members" "$_t/m"'

_check "merge: B unlinked takes A's branches as overrides; N keeps A" \
  'echo n | topic merge local parented | grep -q "Local kept" \
    && test "$(_of feat/no-ticket)" = Parented && topic | grep -qx Local'
_check "merge: B linked takes A's tickets in Linear; y deletes A" \
  'echo y | topic merge "ship it" later | grep -q "Ship it deleted" \
    && grep -q "update id-X-70 {\"projectId\": \"proj-abc12345\"}" \
      "$PRIO_FAKE.calls" \
    && test "$(_of fix/x-70)" = "Later stuff" \
    && ! topic | grep -q "^Ship it" && ! grep -q "	t1$" "$_c/topics.tickets"'
_check "merge: a topic into itself is refused" \
  '! topic merge later later 2>/dev/null'

# wt settopic: the pane's worktree's branch, target only.
_r="$_t/r"
git init -q -b main "$_r"
git -C "$_r" -c user.name=t -c user.email=t@t commit -q --allow-empty -m 0
git -C "$_r" worktree add -q -b fix/x-60 "$_r/.worktrees/x-60"
_check "wt settopic: moves this worktree's ticket; one argument only" \
  '(cd "$_r/.worktrees/x-60" && wt settopic later >/dev/null 2>&1) \
    && test "$(_of fix/x-60)" = "Later stuff" \
    && ! (cd "$_r/.worktrees/x-60" && wt settopic later x 2>/dev/null)'

echo "$_pass passed, $_fail failed"
test "$_fail" -eq 0
