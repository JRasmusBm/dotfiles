#!/bin/sh
#
# tests/wd-head.sh — `wd head` per unit: a non-child joins the default
# head (`wt parent`), a refusal tells its agent to rebase and join, a
# head is skipped, each head autolands once before anyone is told, a
# landed child says so, a conflicted one's agent is told now. wt,
# wt-tell and head-status faked; one temp LOCAL_CONFIG.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_t="$(mktemp -d /tmp/wdh.XXXX)"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
export LOCAL_CONFIG="$_t/cfg" FAKE="$_t/fake"
mkdir -p "$LOCAL_CONFIG/worktrees" "$FAKE/bin"
export PATH="$FAKE/bin:$PATH"
_fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; _fail=1; fi; }

_w="$_t/app/.worktrees"
for s in h abc-1-new abc-2-on abc-3-bad abc-5-old; do mkdir -p "$_w/$s"; done
printf 'h\n' > "$LOCAL_CONFIG/worktrees/app.heads"
row() { printf '%s\tidle\t%s\tapp\tb\ta\t1h\tIP\t%s\t-\t-\t%s\n' "$1" "$2" "$3" \
  "$_w/$2"; }
{ row r1 abc-1-new -; row r2 abc-2-on child:h; row r3 abc-3-bad child:h
  row r4 h head; row r5 abc-5-old -; } > "$FAKE/rows"
cat > "$FAKE/bin/wt" <<'EOS'
#!/bin/sh
case "$1" in
  ref) grep -F -f - "$FAKE/rows" ;;
  parent) echo "$(basename "$PWD") $2" >> "$FAKE/parent"
    test "$(basename "$PWD")" != abc-5-old || {
      echo "wt: abc-5-old holds head's own commits" >&2; exit 1; } ;;
esac
EOS
cat > "$FAKE/bin/head-status" <<'EOS'
#!/bin/sh
case "$1" in
  autoland) basename "$PWD" >> "$FAKE/autoland"; touch "$FAKE/landed" ;;
  dim) while read -r r _; do
      case "$r" in
        r1) test -f "$FAKE/landed" && s=on || s=pending ;;
        r2) s=on ;;
        r3) s=conflict ;;
        *) continue ;;
      esac
      printf '%s\t{"head": "h", "state": "%s", "why": "w-%s"}\n' "$r" "$s" "$r"
    done ;;
esac
EOS
cat > "$FAKE/bin/wt-tell" <<'EOS'
#!/bin/sh
printf '%s|' "$CLAUDE_MSG_FROM" "$@" >> "$FAKE/tell"; echo >> "$FAKE/tell"
echo told
EOS
chmod +x "$FAKE/bin/"*

printf 'r1\nr2\nr3\nr4\nr5\n' | "$_root/bin/wd-head" > "$_t/out" 2>&1
_rc=$?
check 'a non-child joins the default head, then lands with it' \
  'grep -qx "abc-1-new h" "$FAKE/parent" && grep -qx "abc-1-new: joined h" \
     "$_t/out" && grep -qx "abc-1-new: on h" "$_t/out"'
check 'a refused join tells its agent to rebase onto base and join' \
  'grep -q "^abc-5-old: not joined (abc-5-old holds head.s own commits): \
told" "$_t/out" && grep -q "|$_w/abc-5-old|wd-head:.*Rebase onto base" \
     "$FAKE/tell"'
check 'a head is skipped' 'grep -qx "h: is a head, skipped" "$_t/out"'
check 'each head autolands once, in its worktree' \
  'test "$(cat "$FAKE/autoland")" = h'
check 'a landed child says so, nobody told' \
  'grep -qx "abc-2-on: on h" "$_t/out" && ! grep -q abc-2-on "$FAKE/tell"'
check 'a conflicted one: its agent told now, from wd head, keyed per tip' \
  'grep -qx "abc-3-bad: conflict (w-r3): told" "$_t/out" &&
   grep -q "^wd head (jrb)|$_w/abc-3-bad|wd-head:[0-9-]*:none||Rasmus \
wants your branch on head h now (wd head), and it is not on it: w-r3" \
     "$FAKE/tell"'
check 'all told: exit 0, one line per unit' \
  'test "$_rc" = 0 && test "$(wc -l < "$_t/out" | tr -d " ")" = 6'
check 'no refs: its help' \
  '"$_root/bin/wd-head" < /dev/null | grep -q "^wd head \[REF...\]"'
exit "$_fail"
