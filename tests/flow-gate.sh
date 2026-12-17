#!/bin/sh
#
# tests/flow-gate.sh [BIN] — bin/flow-gate against fake nodes: a mapped
# call delivers its node once per session (blocks, or adds context for
# an Edit in a worktree), a changed node is delivered again, `flow X`
# as a command marks X read, quoted text and heredocs match nothing,
# scratch paths, unmapped calls and junk input pass, parallel calls
# deliver each node once, and SessionStart prints the menu. BIN
# defaults to this checkout's bin/.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_c="${XDG_CACHE_HOME:-$HOME/.cache}"
mkdir -p "$_c"
_t="$(cd "$(mktemp -d "$_c/flow-gate-test.XXXXXX")" && pwd -P)"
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

_run hook s9 Bash '{"command":"git commit -m \"x; wt done\""}'
_want "wt done after a ; inside quotes passes" 0 ""
_run hook s9 Bash "{\"command\":\"cat <<'EOF' > f\\nx\\nwt done\\nEOF\"}"
_want "wt done in a heredoc body passes" 0 ""
_run hook s9 Bash '{"command":"if true; then wt done; fi"}'
_want "wt done after then blocks" 2 "live TEXT"
_run hook s9 Bash '{"command":"{ wt rd; }"}'
_want "wt rd after { blocks" 2 "is-it-good TEXT"

_run read s10 Bash \
  "{\"command\":\"git commit -F- <<'EOF'\\nx\\nflow shipping\\nEOF\"}"
_run read s10 Bash '{"command":"echo \"a; flow shipping\""}'
_run read s10 Bash '{"command":"git log\nflow shipping"}'
_run hook s10 Bash '{"command":"gh pr merge 1"}'
_want "flow X in a heredoc, quote or later line is no read" 2 \
  "shipping TEXT"
_run read s11 Bash '{"command":"true; flow live >/dev/null"}'
_run read s11 Bash '{"command":"false || flow is-it-good"}'
_run hook s11 Bash '{"command":"wt done"}'
_want "flow X after ; with a redirect is a read" 0 ""
_run hook s11 Bash '{"command":"wt rd"}'
_want "flow X after || is a read" 0 ""

export TMPDIR="$_t/tmpd"
_run hook s12 Write "{\"file_path\":\"$_t/tmpd/a\"}"
_want "Write under TMPDIR passes" 0 ""
_run hook s12b Write '{"file_path":"/var/folders/zz/x/T/a"}'
_want "Write under /var/folders passes" 0 ""
_run hook s12c Write "{\"file_path\":\"$HOME/.claude/plans/p.md\"}"
_want "Write to a plan passes" 0 ""
_run hook s12d Write \
  "{\"file_path\":\"$HOME/.claude/projects/-x-y/memory/m.md\"}"
_want "Write to project memory passes" 0 ""
_run hook s12e Edit "{\"file_path\":\"$_t/repo/.claude/worktrees/w/a\"}"
_want "Edit in a harness worktree: building context" 0 \
  '"additionalContext"'

mkdir -p "$_t/conf/flow-gate/stale"
touch -t 202001010000 "$_t/conf/flow-gate/stale"
_run hook s13 Agent '{}'
_want "a prune error still delivers" 2 "starting-new-work TEXT"
rmdir "$_t/conf/flow-gate/stale"

_m="$(jq -r '.hooks.PreToolUse[]
  | select(any(.hooks[]; .command | test("flow-gate hook")))
  | .matcher' "$_root/claude/settings.json")"
_hits="$(printf '%s\n' Agent Edit Write NotebookEdit Bash Artifact \
  mcp__claude_ai_Linear__save_issue TodoWrite MultiEdit ArtifactData \
  BashOutput | grep -E -- "$_m" | tr '\n' ' ')"
if [ "$_hits" = "Agent Edit Write NotebookEdit Bash Artifact \
mcp__claude_ai_Linear__save_issue " ]; then
  ok "the hook matcher is anchored"
else
  no "the hook matcher is anchored" "matches: $_hits"
fi

_race() {
  _sid="$1" _tool="$2" _in="$3" _tag="$4"
  jq -nc --arg s "$_sid" --arg t "$_tool" --argjson i "$_in" \
    '{session_id: $s, tool_name: $t, tool_input: $i}' \
    | "$_bin/flow-gate" hook >/dev/null 2>&1
  echo "$_tag $?" >> "$_t/race"
}
_bad=""
for _r in 1 2 3 4 5 6 7 8; do
  : > "$_t/race"
  for _k in 1 2; do
    _race r$_r Agent '{}' starting-new-work &
    _race r$_r Bash '{"command":"wt rd"}' is-it-good &
    _race r$_r Bash '{"command":"gh pr merge 1"}' shipping &
    _race r$_r Bash '{"command":"wt done"}' live &
  done
  wait
  for _n in starting-new-work is-it-good shipping live; do
    _c="$(grep -c "^$_n 2$" "$_t/race")"
    [ "$_c" = 1 ] || _bad="$_bad round $_r: $_n delivered $_c times;"
  done
  _run hook r$_r Agent '{}'
  [ "$_rc" = 0 ] || _bad="$_bad round $_r: starting-new-work not seen;"
done
if [ -z "$_bad" ]; then
  ok "parallel calls deliver each node exactly once"
else
  no "parallel calls deliver each node exactly once" "$_bad"
fi

[ "$_fail" -eq 0 ] && echo "all ok"
exit "$_fail"
