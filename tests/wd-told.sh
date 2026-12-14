#!/bin/sh
#
# tests/wd-told.sh — scenarios for `wd told`, the follow up on wd tells,
# against temp worktrees, wt-told rows, a registry and synthetic
# transcripts.
# wt (ref, ls) is a fake. Nothing real is touched.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_t="$(mktemp -d /tmp/wdtold.XXXX)"
export LOCAL_CONFIG="$_t/cfg" HOME="$_t/home" CLAUDE_CONFIG_DIR="$_t/cc" \
  FAKE="$_t/fake"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
mkdir -p "$FAKE/bin" "$HOME" "$LOCAL_CONFIG/worktrees"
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
      awk -F'\t' -v r="$r" '$1 == r' "$FAKE/units" | cut -f2-
    done ;;
  ls) cut -f1 "$FAKE/units" ;;
esac
X
chmod +x "$FAKE/bin/wt"

_w="$_t/r/.worktrees"
mkdir -p "$_w/x-1" "$_w/x-2" "$_w/x-3" "$_w/x-4"
: > "$FAKE/units"
_unit() {  # n status board
  printf 'ref-%s\t%s\tx-%s\tr\tfix/x-%s\t-\t5m\t%s\t-\t-\t-\t%s\n' \
    "$1" "$2" "$1" "$1" "$3" "$_w/x-$1" >> "$FAKE/units"
}
_unit 1 idle 'IN PROGRESS'
_unit 2 working 'IN PROGRESS'
_unit 4 dormant 'BLOCKED'
printf 'x-3\tfix/x-3\tabc\t2026-12-14T12:00:00Z\tDone\n' \
  > "$LOCAL_CONFIG/worktrees/r.registry"
_day="$(date +%F)"
for _n in 1 2 3 4; do
  printf '%s\twd-tryresume:%s\n' "$_w/x-$_n" "$_day" \
    >> "$LOCAL_CONFIG/wt-told"
done
printf '%s\twd-tryresume:2000-01-01\n' "$_t/old" >> "$LOCAL_CONFIG/wt-told"
printf '%s\twd-ship:%s\n' "$_w/x-2" "$_day" >> "$LOCAL_CONFIG/wt-told"
printf '%s\tw8:x\n' "$_w/x-2" >> "$LOCAL_CONFIG/wt-told"

_tr() {  # n: its transcript, lines from stdin
  _d="$CLAUDE_CONFIG_DIR/projects/$(printf '%s' "$_w/x-$1" |
    sed 's/[^A-Za-z0-9]/-/g')"
  mkdir -p "$_d" && cat > "$_d/s.jsonl"
}
_m='<cross-session-message from=\"wd tryresume (jrb)\">\nwake up'
_s='<cross-session-message from=\"wd ship (jrb)\">\nship it'
_r='{"type":"user","message":{"role":"user","content":[{"type":'
_r="$_r"'"tool_result","content":"src says from=\"wd ship (jrb)\""}]}}'
_q='{"type":"queue-operation","timestamp":"2026-12-14T12:25:00Z",'
_u='{"type":"user","timestamp":"2026-12-14T12:26:00Z","message":'
_a='{"type":"assistant","message":{"role":"assistant","content":'
_tr 1 <<X
$_a[{"type":"text","text":"before the tell"}]}}
$_q"content":"$_m"}
$_u{"role":"user","content":"$_m"}}
$_a[{"type":"text","text":"Status: say go and I finish it"}]}}
X
_tr 2 <<X
$_q"content":"$_m"}
$_u{"role":"user","content":"$_s"}}
$_r
$_a[{"type":"text","text":"Shipping it now."}]}}
X
_tr 3 <<X
$_u{"role":"user","content":"$_m"}}
$_a[{"type":"text","text":"Merged and checked live.\n\nDone."}]}}
X

_o="$("$_root/bin/wd-tryresume" < /dev/null)"
echo "$_o" | sed 's/^/    /'
_first() { echo "$_o" | head -1; }
_block() {  # n [cmd]
  echo "$_o" | awk -v s="x-$1" -v c="wd ${2:-tryresume}" \
    '$2 == s && index($0, c) {f=1} /^$/ {f=0} f'
}

_check "no refs runs the follow up, tryresume's alone" \
  'echo "$_o" | grep -q "^r x-.* · wd tryresume$" &&
   ! echo "$_o" | grep -q "wd ship"'
_check "idle since the tell with no wait: jrb's, first" \
  'test "$(_first)" = "r x-1 · wd tryresume" &&
   _block 1 | grep -q "jrb: it stopped"'
_check "said: only words after the tell, Status: line" \
  '_block 1 | grep -q "said: say go and I finish it"'
_check "read time from the user line" '_block 1 | grep -q "read 12:26\|read 1[0-9]:26"'
_check "only enqueued: queued in its chat" \
  '_block 2 | grep -q "queued in its chat"'

_o="$("$_root/bin/wd-told")"
echo "$_o" | sed 's/^/    /'
_check "no subcommand: every wd tell, each block names its teller" \
  '_block 2 ship | grep -q "read 1[0-9]:26" &&
   _block 2 | grep -q "queued in its chat"'
_check "a tool result quoting the sender is no tell" \
  '_block 2 ship | grep -q "said: Shipping it now."'
_check "keys outside the convention left out" '! echo "$_o" | grep -q "wd w8"'
_o="$("$_root/bin/wd-told" ship)"
_check "narrowed by name" \
  'test "$(echo "$_o" | grep -c "^r x-")" = 1 && _block 2 ship | grep -q .'
_o="$("$_root/bin/wd-told" tr)"
_check "narrowed by alias" \
  'test "$(echo "$_o" | grep -c "^r x-")" = 4'
_check "an unknown subcommand: exit 2" \
  '"$_root/bin/wd-told" nope 2>/dev/null; test $? = 2'
_check "no transcript: not delivered yet" \
  '_block 4 | grep -q "not delivered yet"'
_check "registry Done: off the board, last" \
  '_block 3 | grep -q "now: done, off the board" &&
   test "$(echo "$_o" | grep "^r x-" | tail -1)" = "r x-3 · wd tryresume"'
_check "older days left out" '! echo "$_o" | grep -q " old$"'

: > "$LOCAL_CONFIG/wt-told"
_check "told nobody: says so" \
  '"$_root/bin/wd-told" | grep -q "told nobody"'

echo "$_pass passed, $_fail failed"
test "$_fail" -eq 0
