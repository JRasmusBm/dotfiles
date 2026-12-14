#!/bin/sh
#
# tests/wd-whowoke.sh — scenarios for `wd whowoke`, against synthetic
# transcripts and wt-told rows. wt (ref) is a fake. Nothing real is
# touched.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_t="$(mktemp -d /tmp/wdwoke.XXXX)"
export LOCAL_CONFIG="$_t/cfg" HOME="$_t/home" CLAUDE_CONFIG_DIR="$_t/cc" \
  FAKE="$_t/fake" TZ=UTC
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
mkdir -p "$FAKE/bin" "$HOME" "$LOCAL_CONFIG"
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
  ls) cut -f2- "$FAKE/units" ;;
esac
X
chmod +x "$FAKE/bin/wt"

_w="$_t/r/.worktrees"
mkdir -p "$_w/x-1" "$_w/x-2"
: > "$FAKE/units"
_unit() {  # n agent
  printf 'ref-%s\twarm\tx-%s\tr\tfix/x-%s\t%s\t5m\tIN PROGRESS\t-\t-\t-\t%s\n' \
    "$1" "$1" "$1" "$2" "$_w/x-$1" >> "$FAKE/units"
}
_unit 1 sid1
_unit 2 -
_tr() {  # n sid: its transcript, lines from stdin
  _d="$CLAUDE_CONFIG_DIR/projects/$(printf '%s' "$_w/x-$1" |
    sed 's/[^A-Za-z0-9]/-/g')"
  mkdir -p "$_d" && cat > "$_d/$2.jsonl"
}
_u() {  # time extra content
  printf '{"type":"user","timestamp":"2026-12-14T%sZ",%s"message":' "$1" "$2"
  printf '{"role":"user","content":"%s"}}\n' "$3"
}
_a() {  # time
  printf '{"type":"assistant","timestamp":"2026-12-14T%sZ","message":' "$1"
  printf '{"role":"assistant","content":[{"type":"text","text":"ok"}]}}\n'
}
_x='Another Claude session sent a message:\n<cross-session-message'
_tell="$_x from=\\\"wt-tell\\\">\nDraft PR #77 is not ready at abc1234.\n"
_tell="$_tell</cross-session-message>"
_hb='Another Claude session sent a message:\n<agent-message from=\"a1\">\n'
_hb="$_hb[Subagent hand-back] The report follows:\n  done</agent-message>"
_tn='<task-notification>\n<status>stopped</status>\n<summary>2 agents'
_tn="$_tn did not finish before the previous session ended</summary>"
{
  _u 09:00:00 '' 'start the work'
  _a 09:01:00
  _a 11:43:00
  _u 21:04:10 '"origin":{"kind":"task-notification"},' "$_tn"
  _u 21:04:15 '"isMeta":true,"origin":{"kind":"peer"},' "$_tell"
  _u 21:04:20 '"isMeta":true,' '(Re-invocation of /wt — loaded)'
  _a 21:05:00
  _u 11:00:00 '"isCompactSummary":true,' 'This session is being continued'
  _u 21:06:00 '"isMeta":true,"origin":{"kind":"peer"},' "$_hb"
  _a 21:07:00
} | _tr 1 sid1-full
{
  _u 08:00:00 '' 'first words'
  _a 08:10:00
  _u 08:20:00 '"origin":{"kind":"human"},' 'and more'
} | _tr 2 other
printf '%s\tcr:77:6221000493\n' "$_w/x-1" >> "$LOCAL_CONFIG/wt-told"
printf '%s\tready-moves:77:abc1234def\n' "$_w/x-1" >> "$LOCAL_CONFIG/wt-told"
printf '%s\tcr-quiet:77:2026-12-14T21:07:31Z\n' "$_w/x-1" \
  >> "$LOCAL_CONFIG/wt-told"

_o="$("$_root/bin/wd-whowoke" ref-1)"
echo "$_o" | sed 's/^/    /'
_check "idle gap: last activity before it, first entry after" \
  'echo "$_o" | grep -q "idle 11:43Z → 21:04Z (9h21m)"'
_check "waker: the tell, not the stopped agents' notification" \
  'echo "$_o" | grep -q "woke 21:04:15Z (21:04 local) by tell from wt-tell"'
_check "its wt-told key: the one whose ids it names" \
  'echo "$_o" | grep -q "^    key ready-moves:77:abc1234$"'
_check "its text" 'echo "$_o" | grep -q "Draft PR #77 is not ready"'
_check "noise before it: skipped" \
  'echo "$_o" | grep -q "skipped: 21:04 stopped agents of the last session"'
_check "after it: counted, the compaction too" \
  'echo "$_o" | grep -q "since: .*1 subagent hand-back" &&
   echo "$_o" | grep -q "1 compaction" && echo "$_o" | grep -q "1 skill"'
_check "told: its last keys" \
  'echo "$_o" | grep -q "told: cr:77:6221000493 ready-moves:77:abc1234"'

_o="$(echo ref-2 | "$_root/bin/wd-whowoke")"
echo "$_o" | sed 's/^/    /'
_check "piped ref; no gap: the chat's start, typed" \
  'echo "$_o" | grep -q "no idle gap" &&
   echo "$_o" | grep -q "by typed (jrb)" &&
   echo "$_o" | grep -q "first words"'

_o="$("$_root/bin/wd-whowoke" < /dev/null)"
_check "no refs: every working or warm unit" \
  'test "$(echo "$_o" | grep -c "^r x-")" = 2'
_check "lines under 80 columns" \
  'test -z "$(echo "$_o" | python3 -c "import sys; [print(l) for l in
    sys.stdin if len(l.rstrip(chr(10))) > 80]")"'

echo "$_pass passed, $_fail failed"
test "$_fail" -eq 0
