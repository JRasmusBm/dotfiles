#!/bin/sh
#
# tests/wd-qf.sh — scenarios for `wd qf` against a fake `wt` (units in
# $FAKE/units: ref, then its --tsv row), a fake tmux (sessions up in
# $FAKE/up), tmux-attach-to-session and hs (down while $FAKE/nohs
# exists); each jump and message lands in $LOG.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_t="$(mktemp -d /tmp/wdqf.XXXX)"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
export FAKE="$_t/fake" LOG="$_t/log" WD_QF_DIR="$_t/state" HOME="$_t/home"
mkdir -p "$FAKE/bin" "$HOME"
export PATH="$FAKE/bin:$_root/bin:$PATH"

cat > "$FAKE/bin/wt" <<'X'
#!/bin/sh
case "$1" in
  ref) shift 2
    { test $# -gt 0 && printf '%s\n' "$@" || cat; } | while read -r r; do
      l=$(awk -F'\t' -v r="$r" '$1 == r' "$FAKE/units" | head -1)
      if test -n "$l"; then printf '%s\n' "$l"
      else echo "wt ref: $r: no such unit" >&2; fi
    done ;;
  open) echo "open $2 $(pwd)" >> "$LOG" ;;
esac
X
cat > "$FAKE/bin/tmux" <<'X'
#!/bin/sh
case "$1" in
  has-session) grep -qx "${3#=}" "$FAKE/up" ;;
  display-message) echo "msg $2" >> "$LOG" ;;
esac
X
cat > "$FAKE/bin/hs" <<'X'
#!/bin/sh
test ! -e "$FAKE/nohs" || exit 1
shift 5; test "$1" = -- && shift
echo "hud $1" >> "$LOG"
X
printf '#!/bin/sh\necho "go $1" >> "$LOG"\n' \
  > "$FAKE/bin/tmux-attach-to-session"
chmod +x "$FAKE/bin/"*

_row() {  # ref session path
  printf '%s\tidle\t%s\tr\tb\ta\t1m\tIN PROGRESS\t-\t-\t-\t%s\t1m\n' "$@"
}
_r="$(cd "$_t" && pwd -P)/r"
mkdir -p "$_r/.worktrees/a" "$_r/.worktrees/b" "$_r/.worktrees/c"
{ _row u:a a "$_r/.worktrees/a"; _row u:b b "$_r/.worktrees/b"
  _row u:c c "$_r/.worktrees/c"; _row u:root root "$_r"; } > "$FAKE/units"
printf 'a\nb\nroot\n' > "$FAKE/up"

_pass=0 _fail=0
_check() {
  if eval "$2"; then _pass=$((_pass + 1)); echo "ok   $1"
  else _fail=$((_fail + 1)); echo "FAIL $1"; fi
}
_last() { tail -1 "$LOG"; }
: > "$LOG"

printf 'u:a\tx\nu:b\nu:c\n' | wd qf 2>/dev/null
_check "piped refs: a new list, at its first unit" \
  'test "$(_last)" = "go a"'
wd qf next 2>/dev/null
_check "next: the second unit's session" 'test "$(_last)" = "go b"'
wd qf next 2>/dev/null
_check "a unit whose session is down: wt open in its worktree" \
  'test "$(_last)" = "open c $_r/.worktrees/c"'
: > "$LOG"
wd qf -m next
_check "at the end: stops, the hud says so" \
  'test "$(cat "$LOG")" = "hud 3/3 end"'
: > "$LOG"
touch "$FAKE/nohs"
wd qf -m next
rm "$FAKE/nohs"
_check "no hs: tmux's status line instead" \
  'test "$(cat "$LOG")" = "msg wd qf: 3/3 end"'
wd qf prev 2>/dev/null
_check "prev: back one" 'test "$(_last)" = "go b"'
_check "ls: the list, > at its unit" \
  'wd qf ls | grep -q "^>  2  idle     b "'

grep -v '^u:a' "$FAKE/units" > "$FAKE/u2" && mv "$FAKE/u2" "$FAKE/units"
: > "$LOG"
wd qf prev 2>/dev/null
_check "a gone unit: prev steps past it, stops at the start" \
  'test "$(cat "$LOG")" = "" && wd qf ls | grep -q "^   1  gone     u:a"'

wd qf u:c u:root 2>/dev/null
_check "refs as args: a second list" \
  'test "$(_last)" = "open c $_r/.worktrees/c"'
wd qf next 2>/dev/null
_check "a repo root that is up: its session" 'test "$(_last)" = "go root"'
: > "$LOG"
wd qf -m older
_check "older: the first list, at its unit, the hud counts both" \
  'test "$(cat "$LOG")" = "go b
hud list 1/2 · 2/3"'
: > "$LOG"
wd qf -m older
_check "older at the oldest: stays, says so" \
  'test "$(cat "$LOG")" = "hud list 1/2 oldest"'
_check "hist: both lists, > at the first" \
  'test "$(wd qf hist | cut -c1-14)" = ">  1   3 units
   2   2 units"'
wd qf newer 2>/dev/null
_check "newer: the second list, at its unit" 'test "$(_last)" = "go root"'
wd qf 1 2>/dev/null
_check "a number: that unit" 'test "$(_last)" = "open c $_r/.worktrees/c"'

wd qf older 2>/dev/null
wd qf u:b 2>/dev/null
_check "a new list after older drops the newer ones, as vim" \
  'test "$(wd qf hist | wc -l | tr -d " ")" = 2'

sed -i '' '/^root$/d' "$FAKE/up"
: > "$LOG"
wd qf -m u:root
_check "a repo root that is down: says so, no wt open" \
  'test "$(cat "$LOG")" = "hud root is down (wt ls root --revive)"'

printf 'b\n' > "$FAKE/up"
wd qf u:b u:root u:c 2>/dev/null
wd qf next 2>/dev/null
: > "$LOG"
wd qf next 2>/dev/null
_check "a down unit: the next key moves past it" \
  'test "$(_last)" = "open c $_r/.worktrees/c"'
_check "a number with a leading zero: refused" '! wd qf 02 2>/dev/null'
_check "a down unit by number: exit 1" '! wd qf 2 2>/dev/null'
_n="$(wd qf hist | wc -l)"
_check "refs no unit matches: no list" \
  '! wd qf u:nope 2>/dev/null && test "$(wd qf hist | wc -l)" = "$_n"'

for i in 1 2 3 4 5 6 7 8 9 10 11 12; do wd qf u:b 2>/dev/null; done
_check "only the last 10 lists are kept" \
  'test "$(wd qf hist | wc -l | tr -d " ")" = 10'

rm -rf "$WD_QF_DIR"
_check "no list yet: says so, exit 1" \
  '! wd qf next 2>/dev/null && wd qf next 2>&1 | grep -q "no list"'

echo "$_pass passed, $_fail failed"
test "$_fail" -eq 0
