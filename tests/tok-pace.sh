#!/bin/sh
#
# tests/tok-pace.sh — scenarios for bin/tok-pace against a temp
# LOCAL_CONFIG and CLAUDE_CONFIG_DIR, a fake `cswap` and a fixed clock
# (Tue 2026-12-15 10:00, Europe/Stockholm). Nothing real is touched.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_t="$(mktemp -d /tmp/tok-pace.XXXX)"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
export TZ=Europe/Stockholm LOCAL_CONFIG="$_t/cfg" \
  CLAUDE_CONFIG_DIR="$_t/cc" PATH="$_t/bin:$PATH" \
  TOK_PACE_NOW="$(TZ=Europe/Stockholm date -j -f '%F %T' \
    '2026-12-15 10:00:00' +%s)"
mkdir -p "$_t/bin" "$LOCAL_CONFIG/tok-pace" "$CLAUDE_CONFIG_DIR/projects/-r"

_pass=0 _fail=0
_ok() { _pass=$((_pass + 1)); echo "ok   $1"; }
_no() { _fail=$((_fail + 1)); echo "FAIL $1"; }
_check() { if eval "$2"; then _ok "$1"; else _no "$1"; fi; }
_tp() { "$_root/bin/tok-pace" "$@" 2>&1; }

_acct() { # number pct [disabled]
  printf '{"number": %s, "email": "a%s@x", "disabled": %s, "usage":
{"sevenDay": {"pct": %s, "resetsAt": "2026-12-20T18:00:00+00:00"}}}' \
    "$1" "$1" "${3:-false}" "$2"
}
_cswap() {
  printf '{"accounts": [%s, %s, %s, %s, %s]}' "$(_acct 1 31)" \
    "$(_acct 2 17)" "$(_acct 3 "$1" true)" "$(_acct 4 41)" \
    "$(_acct 5 21)" > "$_t/cswap.json"
}
_cswap 22
printf '#!/bin/sh\ncat "%s"\n' "$_t/cswap.json" > "$_t/bin/cswap"
chmod +x "$_t/bin/cswap"
printf '{"date": "2026-12-15", "start": {"1": 31, "2": 17, "3": 21,
"4": 33, "5": 21}}' > "$LOCAL_CONFIG/tok-pace/day.json"

_out="$(_tp)"
_check "pool: enabled left, today since the day's start, budget/workday" \
  'printf "%s\n" "$_out" | grep -q "^tokens   290/400% left, today 8% of 74%/day, "'
_check "pace: work hours only (Mon 10h + Tue 2h), out before Friday" \
  'printf "%s\n" "$_out" | grep -q "runs out Fri 11:38$"'
_check "ping: yes, with the run-out and the per-workday budget" \
  'test "$(_tp --ping)" = "yes Run out Fri 11:38 at this pace; 74% a workday lasts to Fri 18:00."'
_check "act: a disabled account that rose today, by name" \
  'printf "%s\n" "$_out" | grep -q "^  a3 disabled yet +1% today"'

_cswap 21
_check "act: a disabled account that did not rise: nothing" \
  '! _tp | grep -q disabled'

_check "pace: weekend hours do not count (Mon 08:30: no pace yet)" \
  'TOK_PACE_NOW=$((TOK_PACE_NOW - 86400 - 5400)) _tp | grep -q "no pace yet$"'

_turn() { # id timestamp input_tokens
  printf '{"type": "assistant", "timestamp": "%s", "message": {"id": "%s",
"usage": {"input_tokens": %s}}}\n' "$2" "$1" "$3" | tr -d '\n'
  echo
}
_main="$CLAUDE_CONFIG_DIR/projects/-r/s1.jsonl"
_sub="$CLAUDE_CONFIG_DIR/projects/-r/s1/subagents/agent-a.jsonl"
mkdir -p "$(dirname "$_sub")"
{ echo '{"cwd": "/r/.worktrees/abc-12-thing"}'
  _turn m0 2026-12-14T08:00:00Z 9000000
  _turn m1 2026-12-15T08:30:00Z 2000000
  _turn m1 2026-12-15T08:30:00Z 2000000
  _turn m2 2026-12-15T08:40:00Z 1000000; } > "$_main"
{ echo '{"cwd": "/x"}'; _turn a1 2026-12-15T08:50:00Z 5000000; } > "$_sub"
echo '{"agentType": "builder"}' > "${_sub%.jsonl}.meta.json"
_out="$(_tp)"
_check "burn: today only, a response once, main vs agents by type" \
  'printf "%s\n" "$_out" | grep -q "^         8M today: main 3M, agents 5M: builder 5M$"'
_check "burn: a subagent counts in its parent session's place, by ticket key" \
  'printf "%s\n" "$_out" | grep -q "^         top: abc-12 8M$"'
_check "act: over budget (pace): the agent type burning most, and where" \
  'printf "%s\n" "$_out" | grep -q "^  over pace, runs out Fri 11:38: builder agents 5M, most in abc-12$" \
    && printf "%s\n" "$_out" | grep -q "→ tok-runs --type builder --since today --runs$"'

_turn m3 2026-12-15T08:55:00Z 4000000 >> "$_main"
_check "burn: a refresh reads on from where the last one stopped" \
  '_tp | grep -q "^         12M today: main 7M, agents 5M"'

_check "act: a live chat heavy today with a big context, how to open it" \
  'python3 -c "
import importlib.util, json
from importlib.machinery import SourceFileLoader
ld = SourceFileLoader(\"tp\", \"$_root/bin/tok-pace\")
m = importlib.util.module_from_spec(importlib.util.spec_from_loader(\"tp\", ld))
ld.exec_module(m)
b = dict(agents={}, chats=dict(s1=dict(w=9e6, turns=10, ctx=2e6,
                                       place=\"abc-12-thing\")))
out = m.act(None, b, {\"s1\": \"abc\"})
assert out == [\"heavy chat abc: 9M today, 200k ctx → /clear or close: wt open abc-12-thing\"], out
assert m.act(None, b, {}) == []
"'

_check "every line fits 80 columns" \
  'test "$(_tp | awk "length > 80" | wc -l)" -eq 0'

echo "$_pass passed, $_fail failed"
test "$_fail" = 0
