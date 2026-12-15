#!/bin/sh
#
# tests/wd-doing.sh — scenarios for `wd doing`, against fake ps, lsof,
# tmux and wt, synthetic Claude sessions, transcripts and pool state.
# Nothing real is touched.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_t="$(mktemp -d /tmp/wdo.XXXX)"
export LOCAL_CONFIG="$_t/cfg" HOME="$_t/home" CLAUDE_CONFIG_DIR="$_t/cc" \
  FAKE="$_t/fake"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
mkdir -p "$FAKE/bin" "$HOME" "$LOCAL_CONFIG/pool" "$CLAUDE_CONFIG_DIR/sessions"
export PATH="$FAKE/bin:$PATH"

_pass=0 _fail=0
_check() {
  if eval "$2"; then _pass=$((_pass + 1)); echo "ok   $1"
  else _fail=$((_fail + 1)); echo "FAIL $1"; fi
}

cat > "$FAKE/bin/wt" <<'X'
#!/bin/sh
case "$1" in
  ref) shift
    { test $# -gt 0 && printf '%s\n' "$@" || cat; } | while read -r r; do
      l=$(awk -F'\t' -v r="$r" '$1 == r' "$FAKE/units" | head -1)
      if test -n "$l"; then printf '%s\n' "$l" | cut -f2-
      else echo "wt ref: $r: no such unit" >&2; fi
    done ;;
  ls) cut -f1 "$FAKE/units" ;;
esac
X
printf '#!/bin/sh\ncat "$FAKE/ps"\n' > "$FAKE/bin/ps"
printf '#!/bin/sh\ncat "$FAKE/lsof"\n' > "$FAKE/bin/lsof"
printf '#!/bin/sh\ncat "$FAKE/panes"\n' > "$FAKE/bin/tmux"
chmod +x "$FAKE/bin/"*

_r="$_t/r"
_p1="$_r/.worktrees/x-1"
: > "$FAKE/units"
_unit() {  # slug status path [hold]
  printf 'ref-%s\t%s\t%s\tr\tfix/%s\t-\t5m\tIN PROGRESS\t-\t-\t-\t%s\t-\t%s\n' \
    "$1" "$2" "$1" "$1" "$3" "${4:--}" >> "$FAKE/units"
}
_unit x-1 working "$_p1"
_unit x-2 idle "$_r/.worktrees/x-2" "prompt not empty"
_unit x-3 dormant "$_r/.worktrees/x-3"
_unit r idle "$_r"

_snap='\012cd sub && yarn test src/foo.test.ts'
cat > "$FAKE/ps" <<X
  100     1 01:00:00   0.0  2000 -zsh
  101   100    50:00   0.0 60000 nvim foo
  102   100    50:00   1.0 10000 redis-server *:6000
  200     1    20:00   2.0 300000 /x/bin/claude --settings {}
  201   200    20:00   0.0 50000 node /x/mcp.js
  202   200    00:07   0.0  2000 /bin/zsh -c source /h/.claude/shell-snapshots/s.sh && eval 'pool take heavy \$\$ 2 || exit 75$_snap' < /dev/null && pwd -P >| /tmp/c
  203   202    00:06  40.0 500000 node $_p1/node_modules/.bin/vitest run src/foo.test.ts
  300     1  1-02:00:00   0.0 40000 caddy run --config Caddyfile
  301     1    10:00   0.0   200 sleep 600
  400     1    10:00   0.0 90000 /Applications/X.app/Contents/MacOS/X
  500     1    30:00   0.0 300000 /x/bin/claude
  601     1    00:30  90.0 100000 make all
X
printf 'p300\nn%s\np301\nn%s\np400\nn%s\np601\nn%s\n' \
  "$_p1" "$_p1" "$_p1" "$_p1/deep" > "$FAKE/lsof"
printf '100\tx-1\n' > "$FAKE/panes"
printf '{"sessionId":"s1","cwd":"%s","status":"busy","tmux":"x-1:@1.%%1"}' \
  "$_p1" > "$CLAUDE_CONFIG_DIR/sessions/200.json"
printf '{"sessionId":"s2","cwd":"%s","status":"idle","tmux":"x-2:@2.%%2"}' \
  "$_r/.worktrees/x-2" > "$CLAUDE_CONFIG_DIR/sessions/500.json"
_d="$CLAUDE_CONFIG_DIR/projects/$(printf %s "$_p1" | sed 's/[^A-Za-z0-9]/-/g')"
mkdir -p "$_d/s1/subagents"
cat > "$_d/s1.jsonl" <<'X'
{"type":"assistant","message":{"role":"assistant","content":[{"type":"text","text":"On it.\n\nStatus: testing foo"}]}}
{"type":"assistant","message":{"role":"assistant","stop_reason":"tool_use","content":[{"type":"tool_use","id":"t1","name":"Read","input":{"file_path":"/a/b.ts"}}]}}
{"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t1","content":"x"}]}}
{"type":"assistant","message":{"role":"assistant","stop_reason":"tool_use","content":[{"type":"tool_use","id":"t2","name":"Bash","input":{"command":"cd sub && yarn test src/foo.test.ts","description":"Run foo tests"}}]}}
X
cat > "$_d/s1/subagents/agent-abc.jsonl" <<'X'
{"type":"assistant","message":{"role":"assistant","stop_reason":"tool_use","content":[{"type":"tool_use","id":"u1","name":"Edit","input":{"file_path":"/a/c.py"}}]}}
X
printf '{"description":"Fix c"}' > "$_d/s1/subagents/agent-abc.meta.json"
cat > "$_d/s1/subagents/agent-old.jsonl" <<'X'
{"type":"assistant","message":{"role":"assistant","stop_reason":"end_turn","content":[{"type":"text","text":"done"}]}}
X
printf '{"description":"Old one"}' > "$_d/s1/subagents/agent-old.meta.json"
cat > "$_d/s1/subagents/agent-back.jsonl" <<'X'
{"type":"assistant","message":{"role":"assistant","stop_reason":"tool_use","content":[{"type":"tool_use","id":"h1","name":"SubagentHandback","input":{"message":"r"}}]}}
{"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"h1","content":"Report delivered to your caller"}]}}
X
printf '{"description":"Handed back"}' > "$_d/s1/subagents/agent-back.meta.json"
_d2="$CLAUDE_CONFIG_DIR/projects/$(printf %s "$_r/.worktrees/x-2" | sed 's/[^A-Za-z0-9]/-/g')"
mkdir -p "$_d2"
_at="$(date -u -r $(($(date +%s) - 43200)) +%Y-%m-%dT%H:%M:%S)"
printf '%s\n' "{\"type\":\"assistant\",\"timestamp\":\"$_at.000Z\",$(
  )\"message\":{\"content\":[{\"type\":\"text\",$(
  )\"text\":\"Status: CI running\"}]}}" > "$_d2/s2.jsonl"
cat > "$LOCAL_CONFIG/pool/state.json" <<X
{"holders":[{"kind":"stack","owner":"x-1","units":4,"since":$(date +%s)}],
"queue":[{"kind":"heavy","owner":"other","at":$(date +%s)},
{"kind":"heavy","owner":"x-2","at":$(date +%s)}],"behind":[]}
X

_run() { "$_root/bin/wd" doing "$@" 2> "$_t/err" < /dev/null; }
_one() { _run --tsv "ref-$1" | tr '\t' '\n'; }

_check "the agent: busy, up, its in-flight Bash by description" \
  '_one x-1 | grep -qx "agent: busy 20m up (2%, 292M): Bash: Run foo tests"'
_check "a running subagent and its in-flight edit; a finished one not" \
  '_one x-1 | grep -qx "sub: \"Fix c\": editing c.py" &&
   ! _one x-1 | grep -q "Old one"'
_check "a tool call by what runs in it, its targets and description" \
  '_one x-1 | grep -qx "tests: running tests: foo — Run foo tests (7s, 40%, 490M)"'
_check "the dev stack: a pane job and an orphan by cwd, grouped" \
  '_one x-1 | grep -q "^dev: caddy run --config Caddyfile, redis-server \*:6000 (1d2h"'
_check "editors, MCP servers, stray sleeps and apps are not shown" \
  '! _one x-1 | grep -Eq "nvim|mcp|sleep|X.app"'
_check "a process under a worktree is its unit, not the main checkout" \
  '_one x-1 | grep -q "^build: building: make all" &&
   ! _one r | grep -q make'
_check "a pool lease held" \
  '_one x-1 | grep -Eqx "pool: holds a stack slot \\(4u, [0-9]*s\\)"'
_check "a heavy job queued in the pool, with its place" \
  '_one x-2 | grep -Eqx "pool: heavy job queued, #2 of 2 \\([0-9]*s\\)"'
_check "a subagent that handed its report back is not running" \
  '! _one x-1 | grep -q "Handed back"'
_check "an idle agent: run-slot's keep reason" \
  '_one x-2 | grep -qx "agent: idle 30m up (0%, 292M): kept: prompt not empty"'
_check "said: how long ago, so an old status reads stale" \
  '_run ref-x-2 | grep -q "said      12h00m ago: CI running"'
_check "an idle agent alone, with nothing else, reads idle" \
  '_one x-3 | grep -qx "idle: nothing running"'
_check "the block view: Status: line as said, under 80 columns" \
  '_run ref-x-1 > "$_t/out" && grep -q "said      testing foo" "$_t/out" &&
   test "$(awk "length > 80" "$_t/out" | wc -l)" -eq 0'
_check "no args: only units with something running" \
  'test "$(_run --tsv | cut -f1 | tr "\n" " ")" = "ref-x-1 ref-x-2 "'
_check "an unknown ref is its stderr line and exit 1" \
  '! _run nope && grep -q "nope" "$_t/err"'

echo "$_pass passed, $_fail failed"
test "$_fail" -eq 0
