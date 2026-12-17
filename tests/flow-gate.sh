#!/bin/sh
#
# tests/flow-gate.sh [BIN] — bin/flow-gate against fake nodes: a mapped
# call delivers its node once per session (blocks, or adds context for
# an Edit in a worktree), a changed node is delivered again, `flow X`
# in Bash marks X read, unmapped calls and junk input pass, and
# SessionStart prints the menu. BIN defaults to this checkout's bin/.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$_t"' EXIT

mkdir -p "$_t/pub" "$_t/conf" "$_t/repo/.worktrees/x"
for _n in starting-new-work asked-for-a-change building shipping \
  is-it-good live drafting-a-ticket artifacts; do
  printf '# When %s\n%s TEXT\n' "$_n" "$_n" > "$_t/pub/$_n.md"
done
export FLOW_NODES="$_t/pub" LOCAL_CONFIG="$_t/conf"

_fail=0
ok() { echo "ok   $1"; }
no() { echo "FAIL $1: $2"; _fail=1; }

_run() {
  _sub="$1" _sid="$2" _tool="$3" _in="$4"
  jq -nc --arg s "$_sid" --arg t "$_tool" --argjson i "$_in" \
    --arg c "$_t/repo" \
    '{session_id: $s, tool_name: $t, tool_input: $i, cwd: $c}' \
    | "$_bin/flow-gate" "$_sub" >"$_t/out" 2>"$_t/err"
  _rc=$?
}

_want() {
  _name="$1" _rc_want="$2" _grep="$3"
  if [ "$_rc" != "$_rc_want" ]; then
    no "$_name" "exit $_rc, err: $(cat "$_t/err")"
  elif [ -n "$_grep" ] && ! grep -qF -- "$_grep" "$_t/out" "$_t/err"; then
    no "$_name" "no '$_grep' in: $(cat "$_t/out" "$_t/err")"
  else
    ok "$_name"
  fi
}

_run hook s1 Agent '{"prompt":"x"}'
_want "first Agent call blocks with its node" 2 "starting-new-work TEXT"
_run hook s1 Agent '{"prompt":"x"}'
_want "second Agent call passes" 0 ""
_run hook s2 Agent '{"prompt":"x"}'
_want "another session is blocked again" 2 "starting-new-work TEXT"

echo 'a new line' >> "$_t/pub/starting-new-work.md"
_run hook s1 Agent '{"prompt":"x"}'
_want "a changed node blocks again" 2 "changed since you read it"
_run hook s1 Agent '{"prompt":"x"}'
_want "and passes after" 0 ""

_run read s3 Bash '{"command":"cd /x && flow shipping | head"}'
_want "flow read hook exits 0" 0 ""
_run hook s3 Bash '{"command":"gh pr merge 12 --squash"}'
_want "a node read with flow never blocks" 0 ""
_run hook s3 Bash '{"command":"wt done"}'
_want "an unread node still blocks" 2 "live TEXT"
_run read s3 Bash '{"command":"flow -e building"}'
_run hook s3 Edit "{\"file_path\":\"$_t/repo/.worktrees/x/a\"}"
_want "flow -e is not a read" 0 "building TEXT"

_run hook s4 Edit "{\"file_path\":\"$_t/repo/.worktrees/x/a\"}"
_want "Edit in a worktree: context, not a block" 0 \
  '"additionalContext"'
_run hook s4 Edit "{\"file_path\":\"$_t/repo/a\"}"
_want "Edit outside a worktree blocks" 2 "asked-for-a-change TEXT"
_run hook s4 Write '{"file_path":"/tmp/scratch.txt"}'
_want "Write to a temp dir passes" 0 ""

_run hook s5 Bash '{"command":"wt fix \"thing\""}'
_want "wt fix blocks" 2 "starting-new-work TEXT"
_run hook s5 Bash '{"command":"git -C . status && wt rd"}'
_want "wt rd after && blocks" 2 "is-it-good TEXT"
_run hook s5 Bash '{"command":"git commit -m \"wt done now\""}'
_want "wt done inside a quote passes" 0 ""
_run hook s5 mcp__claude_ai_Linear__save_issue '{"title":"x"}'
_want "Linear save_issue blocks" 2 "drafting-a-ticket TEXT"
_run hook s5 Artifact '{"action":"list"}'
_want "Artifact list passes" 0 ""
_run hook s5 Artifact '{"file_path":"x.html"}'
_want "Artifact publish blocks" 2 "artifacts TEXT"

_run hook s6 Read '{"file_path":"/x"}'
_want "an unmapped tool passes" 0 ""
_run hook s6 Bash '{"command":"ls"}'
_want "an unmapped command passes" 0 ""
echo 'not json' | "$_bin/flow-gate" hook >/dev/null 2>&1
_rc=$?
_want "junk input passes" 0 ""
FLOW_NODES="$_t/none"
_run hook s6 Agent '{}'
_want "a missing node passes" 0 ""
FLOW_NODES="$_t/pub"

_run hook s7 Agent '{}'
printf '{"session_id":"s7","source":"compact"}' \
  | "$_bin/flow-gate" start >"$_t/out"
_rc=$?
_want "start prints the menu" 0 "shipping"
_run hook s7 Agent '{}'
_want "after compaction the node is delivered again" 2 \
  "starting-new-work TEXT"

jq -nc '{session_id:"s8",agent_id:"a1",tool_name:"Agent",tool_input:{}}' \
  | "$_bin/flow-gate" hook >/dev/null 2>&1
_run hook s8 Agent '{}'
_want "a subagent's read leaves its parent unread" 2 \
  "starting-new-work TEXT"

[ "$_fail" -eq 0 ] && echo "all ok"
exit "$_fail"
