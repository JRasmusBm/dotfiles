#!/bin/sh
#
# tests/load.sh — scenarios for bin/load against a temp LOCAL_CONFIG
# (run-slot's queue, reservations and pending tells, wt-quiet's held
# rows) and a throwaway tmux server. Free memory and pressure come
# from run-slot's own overrides. Nothing real is touched.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_t="$(mktemp -d /tmp/load.XXXX)"
unset TMUX TMUX_PANE
export TMUX_TMPDIR="$_t/s" LOCAL_CONFIG="$_t/cfg" \
  CLAUDE_CONFIG_DIR="$_t/cc" RUN_SLOT_FREE_GB=20 RUN_SLOT_PRESSURE=1 \
  RUN_SLOTS=2
test -n "${KEEP:-}" || trap 'tmux kill-server 2>/dev/null; kill $_pids 2>/dev/null; rm -rf "$_t"' EXIT
_pids=''
_rs="$LOCAL_CONFIG/run-slots"
mkdir -p "$TMUX_TMPDIR" "$_rs" "$CLAUDE_CONFIG_DIR/sessions" "$_t/bin"
printf '#!/bin/sh\nexit 1\n' > "$_t/bin/cswap"
chmod +x "$_t/bin/cswap"
export PATH="$_t/bin:$PATH"

_pass=0 _fail=0
_ok() { _pass=$((_pass + 1)); echo "ok   $1"; }
_no() { _fail=$((_fail + 1)); echo "FAIL $1"; }
_check() { if eval "$2"; then _ok "$1"; else _no "$1"; fi; }
_load() { "$_root/bin/load" --view 2>&1; }

_now=$(date +%s)
_tell() { printf '["env", "wt-tell", "/r/.worktrees/%s", "%s", "x"]' "$1" "$2"; }

_check "open: no one working, slots and memory over the bar" \
  '_load | head -1 | grep -q "^open: 2 slots, [0-9.]* GB over the bar$"'

printf '%s\tnew:a\t1\n%s\ttell:b:awake:b:1\t1\n' \
  $((_now + 90)) $((_now + 100)) > "$_rs/reserved"
_out="$(_load)"
_check "blocked: run-slot's own why, then busy and starting" \
  'printf "%s\n" "$_out" | head -1 \
    | grep -qx "blocked: 2 working (cap 2): 0 busy, 2 starting"'
_check "slots: each start, its kind and key, held for how long" \
  'printf "%s\n" "$_out" | grep -Eq "^  a \(new\) +starting +[0-9]+s$" \
    && printf "%s\n" "$_out" | grep -Eq "^  b \(tell awake\) +starting +[0-9]+s$"'
_check "act: nothing queued, nothing held: no act section" \
  '! printf "%s\n" "$_out" | grep -q "^act"'

printf '%s\tstart\trevive:c:sid-c\t%s\n%s\ttell\ttell:d:shipp:x\t%s\n' \
  $((_now - 300)) "$(_tell c w8:c:1)" $((_now - 60)) \
  "$(_tell d shipp:x)" > "$_rs/queue"
printf '%s\ttell:e:cr:1\t%s\n' "$_now" "$(_tell e cr:1)" > "$_rs/pending"
_out="$(_load)"
_check "queue: one line, run-slot's order, category and slug, no raw key" \
  'printf "%s\n" "$_out" | grep -qx "queue    2 waiting, 1 tells pending: tell shipp d 1m, revive w8 c 5m"'
_check "act: starts blocked; a long-queued revive has room (no cap)" \
  'printf "%s\n" "$_out" | grep -qx "  starts blocked: 2 working (cap 2) (0 busy, 2 starting)" \
    && printf "%s\n" "$_out" | grep -qx "  queued 5m: revive w8 c: has room → run-slot pump"'
_check "act: an item queued a minute is not listed yet" \
  '! printf "%s\n" "$_out" | grep -q "queued 1m"'

printf '{"t": 1, "root": "/r", "kind": "tell", "key": "shipp:x"}\n{"t": 1, "root": "/r", "kind": "tell", "key": "shipp:y"}\n{"t": 1, "root": "/r", "kind": "tell", "key": "cr:1"}\n' \
  > "$LOCAL_CONFIG/quiet.held"
_check "act: held tells per category, most first, with the send" \
  '_load | grep -qx "  held: 2 shipp, 1 cr → wt quiet send shipp,cr"'
rm -f "$_rs/queue" "$_rs/pending" "$_rs/reserved" "$LOCAL_CONFIG/quiet.held"

tmux -f /dev/null new-session -d -s w -c /r/.worktrees/w 'sleep 600'
tmux new-session -d -s i 'printf "\342\235\257 half a thought\n"; sleep 600'
_claude() {
  _p="$(tmux display-message -p -t "=$1:" '#{window_id}.#{pane_id}')"
  _pid=$(sleep 600 >/dev/null 2>&1 & echo $!) _pids="$_pids $_pid"
  printf '{"sessionId":"s%s","cwd":"%s","tmux":"%s:%s","status":"%s",
"statusUpdatedAt":%s}\n' "$1" "$2" "$1" "$_p" "$3" \
    "$(( (_now - 300) * 1000 ))" > "$CLAUDE_CONFIG_DIR/sessions/$_pid.json"
}
_claude w /r/.worktrees/w busy
_claude i /r idle
sleep 0.3
_out="$(_load)"
_check "slots: a busy chat by its worktree, held since its status" \
  'printf "%s\n" "$_out" | grep -Eq "^  w +busy +5m +[0-9]+% +[0-9.]+G$"'
_check "act: a chat with text in its prompt, and how to get there" \
  'printf "%s\n" "$_out" | grep -q "^  typed, waits for you: i → tmux switch-client -t %"'

_check "import: load imports run-slot and calls through it (wt-ls's way)" \
  'python3 -c "
import importlib.util, sys
from importlib.machinery import SourceFileLoader
ld = SourceFileLoader(\"load\", \"$_root/bin/load\")
m = importlib.util.module_from_spec(importlib.util.spec_from_loader(\"load\", ld))
ld.exec_module(m)
st = m.State()
assert st.slots.get(\"w\") == [\"busy\"], st.slots
m.gate(st), m.screen()
"'

mkdir -p "$LOCAL_CONFIG/tok-pace"
printf '{"accounts": [{"number": 1, "usage": {"sevenDay": {"pct": 50}}}]}' \
  > "$LOCAL_CONFIG/tok-pace/cswap.json"
printf '{"date": "%s", "at": %s, "sum": {"main": 3e6, "sub": 5e6,
"places": {"w": 8e6}, "agents": {"builder": {"w": 5e6}}, "chats": {}}}' \
  "$(date +%F)" "$(date +%s)" > "$LOCAL_CONFIG/tok-pace/burn.json"
_out="$(_load)"
_check "tokens: the pool and today's burn, from tok-pace's caches" \
  'printf "%s\n" "$_out" | grep -q "^tokens   used 50/100%, today 0% of " \
    && printf "%s\n" "$_out" | grep -qx "         8M today: main 3M, agents 5M: builder 5M"'

_check "every line fits 80 columns" \
  'test "$(_load | LC_ALL=en_US.UTF-8 gawk "length > 80" | wc -l)" -eq 0'

echo "$_pass passed, $_fail failed"
test "$_fail" = 0
