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
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
_rs="$LOCAL_CONFIG/run-slots"
mkdir -p "$TMUX_TMPDIR" "$_rs" "$CLAUDE_CONFIG_DIR/sessions"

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
_check "slots: each start with its key and seconds left" \
  'printf "%s\n" "$_out" | grep -q "^  start  a  .*  [89][0-9]s$" \
    && printf "%s\n" "$_out" | grep -q "^  start  b  .*awake .* [19][0-9]*s$"'

printf '%s\tstart\trevive:c:sid-c\t%s\n%s\ttell\ttell:d:shipp:x\t%s\n' \
  $((_now - 120)) "$(_tell c w8:c:1)" $((_now - 60)) \
  "$(_tell d shipp:x)" > "$_rs/queue"
printf '%s\ttell:c:awake:c:2\t%s\n%s\ttell:e:cr:1\t%s\n' \
  "$_now" "$(_tell c awake:c:2)" "$_now" "$(_tell e cr:1)" \
  > "$_rs/pending"
_out="$(_load)"
_check "queue: in run-slot's order; a revive and its pending tell one row" \
  'printf "%s\n" "$_out" | grep -Eq "^   2 revive +c +w8,awake +2m$" \
    && printf "%s\n" "$_out" | grep -Eq "^   1 tell +d +shipp +1m$"'
_check "queue: a pending tell for no queued chat is counted" \
  'printf "%s\n" "$_out" | grep -qx "queue    2 waiting; 1 tells pending delivery"'

_check "held: nothing held, no line" \
  '! printf "%s\n" "$_out" | grep -q "^held"'
printf '{"t": 1, "root": "/r", "kind": "tell", "key": "shipp:x"}\n{"t": 1, "root": "/r", "kind": "tell", "key": "shipp:y"}\n{"t": 1, "root": "/r", "kind": "tell", "key": "cr:1"}\n' \
  > "$LOCAL_CONFIG/quiet.held"
_check "held: counts per category, most first" \
  '_load | grep -q "^held     2 shipp, 1 cr (quiet"'

_check "every line fits 80 columns" \
  'test "$(_load | awk "length > 80" | wc -l)" -eq 0'

echo "$_pass passed, $_fail failed"
test "$_fail" = 0
