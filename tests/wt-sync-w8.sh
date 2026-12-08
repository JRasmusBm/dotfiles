#!/bin/sh
#
# tests/wt-sync-w8.sh [BIN] — scenarios for the overdue `wt w8` tells in
# bin/wt-sync and the told-key check in bin/wt-tell (RAS-27: every
# overdue w8 not yet told is told, old ones too; only a deadline since
# the last run triggers the wt-cold --overdue ping; RAS-158: a `wt w8
# --on <event>:#N` row lapses only at its ceiling, 3x the event's p90).
# Nothing real is
# touched: LOCAL_CONFIG and the repos are a temp dir, every command
# they call (tmux and notify too) is a logging fake first on PATH. BIN
# defaults to this checkout's bin/ (point it at another to compare).

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(mktemp -d /tmp/wsw.XXXX)"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
export LOCAL_CONFIG="$_t/cfg" FAKE="$_t/fake"
mkdir -p "$LOCAL_CONFIG/worktrees" "$FAKE/bin" "$_t/r/ice" "$_t/r/dot"
_w8="$LOCAL_CONFIG/worktrees"
_ub="$LOCAL_CONFIG/wt-unblocked"
export WT_SYNC_REPOS="$_t/r/ice $_t/r/dot"

# Every neighbour logs its argv. wt-tell fails (not delivered), so what
# wt-sync queued stays in wt-unblocked to read. route prints nothing:
# not metered. tmux finds no pane: wt-tell revives, through fakes.
for c in tmux-revive run-slot btabs wt wt-cold jrb-hook wt-pr-watch \
  wt-tell route ipconfig notif notify tmux claude-pane claude-pane-idle
do
  printf '#!/bin/sh\necho "%s $*" >> "$FAKE/calls"\n' "$c" \
    > "$FAKE/bin/$c"
  chmod +x "$FAKE/bin/$c"
done
echo 'exit 1' >> "$FAKE/bin/wt-tell"
echo 'exit 1' >> "$FAKE/bin/tmux"
_path="$FAKE/bin:$_bin:$PATH"

_fail=0
ok() { echo "ok   $1"; }
no() { echo "FAIL $1"; _fail=1; }
check() { if eval "$2"; then ok "$1"; else no "$1"; fi; }
# _t0: the minute the run started (it may end in the next one).
sync() {
  : > "$FAKE/calls"; _t0="$(date +%FT%H:%M)"
  PATH="$_path" wt-sync >/dev/null 2>&1
}
queued() { grep -c "	w8:$1:" "$_ub" 2>/dev/null || true; }
cold() { grep -q '^wt-cold --overdue' "$FAKE/calls"; }

_ago() { date -v-"$1" +%FT%H:%M; }
_row() { # slug deadline start [main]
  printf '%s\tb/%s\t%s\twhat %s\t%s\t%s\n' "$1" "$1" "$2" "$1" "$3" \
    "${4:-}"
}

echo '# old + fresh + future + unlisted'
_row old "2026-11-07T08:50" 100 > "$_w8/ice.waiting"
_row fresh "$(_ago 3M)" 200 >> "$_w8/ice.waiting"
_row later "$(date -v+2H +%FT%H:%M)" 300 >> "$_w8/ice.waiting"
_row lost "2026-11-07T08:50" 400 > "$_w8/gone.waiting"
_row ext "$(_ago 3H)" 500 "$_t/r/ext" >> "$_w8/gone.waiting"
_ago 10M > "$LOCAL_CONFIG/wt-w8-stamp"
sync
check 'old (before the stamp) is told' 'test "$(queued old)" = 1'
check 'fresh is told' 'test "$(queued fresh)" = 1'
check 'future deadline is not told' 'test "$(queued later)" = 0'
check 'no main checkout, repo unlisted: skipped' \
  'test "$(queued lost)" = 0'
check 'row carrying its main checkout, unlisted repo: told' \
  'test "$(queued ext)" = 1'
check 'old row resolves through the list' \
  'grep -q "^$_t/r/ice/.worktrees/old	" "$_ub"'
check 'retried each run (wt-tell called)' \
  'grep -q "^wt-tell .*w8:old:100" "$FAKE/calls"'
check 'fresh one pings wt-cold --overdue' cold
check 'stamp moved to now' \
  '_s="$(cat "$LOCAL_CONFIG/wt-w8-stamp")"
   test "$_s" = "$_t0" || test "$_s" = "$(date +%FT%H:%M)"'

echo '# next run: same rows still overdue, none fresh'
sync
check 'queue not duplicated' \
  'test "$(queued old)" = 1 && test "$(queued fresh)" = 1'
check 'no fresh deadline: no wt-cold --overdue' '! cold'

echo '# only old rows: told, no ping'
: > "$_ub"; rm -f "$_w8/gone.waiting"
_row old "2026-11-07T08:50" 100 > "$_w8/ice.waiting"
_ago 1M > "$LOCAL_CONFIG/wt-w8-stamp"
sync
check 'old told' 'test "$(queued old)" = 1'
check 'no wt-cold --overdue' '! cold'

echo '# no stamp yet (first run)'
: > "$_ub"; rm -f "$LOCAL_CONFIG/wt-w8-stamp"
sync
check 'old told on the first run too' 'test "$(queued old)" = 1'
check 'no wt-cold --overdue' '! cold'
check 'stamp written' 'test -s "$LOCAL_CONFIG/wt-w8-stamp"'

echo '# two-line lead (a freeze notice): still told, one queue line'
: > "$_ub"
printf '#!/bin/sh\nprintf "Lead one.\\nFREEZE two.\\n"\n' \
  > "$FAKE/bin/flow-lead"
chmod +x "$FAKE/bin/flow-lead"
sync
rm "$FAKE/bin/flow-lead"
check 'old told' 'test "$(queued old)" = 1'
check 'both lead lines, joined on that one line' \
  'grep -q "	Lead one\. FREEZE two\. Your wt w8" "$_ub"'
check 'no stray line' '! grep -qv "	w8:" "$_ub"'

echo '# RAS-158: --on waits are held until their ceiling'
: > "$_ub"; rm -f "$_w8/gone.waiting"
{ _row cion "$(date -v+40M +%FT%H:%M)" 600 | sed 's/$/	ci:#7/'
  _row crup "$(_ago 2M)" 700 | sed 's/$/	cr:#8/'; } > "$_w8/ice.waiting"
_ago 10M > "$LOCAL_CONFIG/wt-w8-stamp"
sync
check 'a pending --on ci wait, 26 min in: not told' \
  'test "$(queued cion)" = 0'
check 'one past its ceiling: told' 'test "$(queued crup)" = 1'
check 'it names the ceiling, not a guessed time' \
  'grep -q "w8:crup:700	.*(ceiling .*--on cr:#8 hit its ceiling" "$_ub"'

echo '# RAS-158: wt w8 --on writes the event and its ceiling'
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath \
  GIT_CONFIG_VALUE_0=/dev/null
git init -q "$_t/wr" && git -C "$_t/wr" commit -q --allow-empty -m init
git -C "$_t/wr" worktree add -q -b fix/w "$_t/wr/.worktrees/w"
printf '#!/bin/sh\nexit 1\n' > "$FAKE/bin/pr-push-check"
chmod +x "$FAKE/bin/pr-push-check"
_wf="$_w8/wr.waiting"
(cd "$_t/wr/.worktrees/w" && PATH="$_path" "$_bin/wt" w8 --on ci:7) 2>/dev/null
check 'the row carries its event, #-normalised' \
  'awk -F "\t" '"'"'$1 == "w" && $7 == "ci:#7" && $4 == "CI on #7"'"'"' \
    "$_wf" | grep -q .'
check 'its deadline is 3x the CI p90 (66 min) away' \
  '_d="$(cut -f3 "$_wf")"
   test "$_d" = "$(date -v+66M +%FT%H:%M)" \
     || test "$_d" = "$(date -v+65M +%FT%H:%M)"'
(cd "$_t/wr/.worktrees/w" && PATH="$_path" "$_bin/wt" w8 --on cr:#7 "CR, #7") \
  2>/dev/null
check 'a new one replaces it, with its own what' \
  'test "$(wc -l < "$_wf" | tr -d " ")" = 1 \
    && grep -q "	CR, #7	.*	cr:#7$" "$_wf"'
_wt8() { (cd "$_t/wr/.worktrees/w" && PATH="$_path" "$_bin/wt" w8 "$@") \
  2>/dev/null; }
_wt8 --on lint:#7
check 'an unknown event is refused' 'test $? != 0'
_wt8 30m "a reply"
check 'the timed form still works, no event' \
  'awk -F "\t" '"'"'$4 == "a reply" && $7 == ""'"'"' "$_wf" | grep -q .'
rm -f "$_wf"

echo '# wt-tell: a told w8 key whose row lingers'
_r="$_t/r/ice/.worktrees/old"
printf '%s\tw8:old:100\n' "$_r" > "$LOCAL_CONFIG/wt-told"
{ _row old "2026-11-07T08:50" 100; _row other "2026-11-07T08:50" 9; } \
  > "$_w8/ice.waiting"
: > "$FAKE/calls"
PATH="$FAKE/bin:$_bin:$PATH" "$_bin/wt-tell" "$_r" w8:old:100 m p
check 'exits 0 (nothing to retry)' 'test $? = 0'
check 'that w8 row ends' '! grep -q "^old	" "$_w8/ice.waiting"'
check 'other rows kept' 'grep -q "^other	" "$_w8/ice.waiting"'
check 'its overdue inbox row drops' \
  'grep -q "^notif seen-ref ice/old" "$FAKE/calls"'
check 'told once: no second tell' \
  '! grep -qv "^notif seen-ref" "$FAKE/calls"'
printf '%s\tw8:old:100\n' "$_r" > "$LOCAL_CONFIG/wt-told"
_row old "2026-11-07T08:50" 777 > "$_w8/ice.waiting"
: > "$FAKE/calls"
PATH="$FAKE/bin:$_bin:$PATH" "$_bin/wt-tell" "$_r" w8:old:100 m p
check 'a newer w8 of that worktree is kept' \
  'grep -q "^old	.*	777	" "$_w8/ice.waiting"'
check 'and so is its overdue inbox row' '! test -s "$FAKE/calls"'
printf '%s\tci:1:abc\n' "$_r" > "$LOCAL_CONFIG/wt-told"
PATH="$FAKE/bin:$_bin:$PATH" "$_bin/wt-tell" "$_r" ci:1:abc m p
check 'a told non-w8 key leaves the w8 alone' \
  'grep -q "^old	" "$_w8/ice.waiting"'

printf '%s\tping:w8:old:100\n' "$_r" > "$LOCAL_CONFIG/wt-told"
_row old "2026-11-07T08:50" 100 > "$_w8/ice.waiting"
PATH="$FAKE/bin:$_bin:$PATH" "$_bin/wt-tell" "$_r" w8:old:100 m p
check 'a pinged w8 (no session then) ends too, exit 0' \
  'test $? = 0 && ! grep -q "^old	" "$_w8/ice.waiting"'

echo '# wt-tell: the revived chat has the tell pending'
: > "$LOCAL_CONFIG/wt-told"; : > "$FAKE/calls"
mkdir -p "$LOCAL_CONFIG/run-slots" "$_r"
printf '%s\ttell:old:w8:old:100\t[]\n' "$(date +%s)" \
  > "$LOCAL_CONFIG/run-slots/pending"
_row old "2026-11-07T08:50" 100 > "$_w8/ice.waiting"
PATH="$FAKE/bin:$_bin:$PATH" "$_bin/wt-tell" "$_r" w8:old:100 m p
check 'exits 0 and leaves it to the pending run' \
  'test $? = 0 && ! test -s "$FAKE/calls"'
check 'the w8 stays until that run tells it' \
  'grep -q "^old	" "$_w8/ice.waiting"'
: > "$FAKE/calls"
RUN_SLOT_PENDING=1 PATH="$FAKE/bin:$_bin:$PATH" "$_bin/wt-tell" "$_r" \
  w8:old:100 m p
check 'the pending run itself goes on to tell (revives)' \
  'grep -q "^run-slot gate tell revive:old" "$FAKE/calls"'
: > "$FAKE/calls"
printf '1\ttell:old:w8:old:100\t[]\n' > "$LOCAL_CONFIG/run-slots/pending"
PATH="$FAKE/bin:$_bin:$PATH" "$_bin/wt-tell" "$_r" w8:old:100 m p
check 'a pending tell past its TTL no longer holds it back' \
  'grep -q "^run-slot gate tell revive:old" "$FAKE/calls"'

exit "$_fail"
