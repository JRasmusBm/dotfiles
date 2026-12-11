#!/bin/sh
#
# tests/wt-sync-w8.sh [BIN] — scenarios for the overdue `wt w8` tells in
# bin/wt-sync and the told-key check in bin/wt-tell (RAS-27: every
# overdue w8 not yet told is told, old ones too; only a deadline since
# the last run triggers the wt-cold --overdue ping; RAS-158: a `wt w8
# --on <event>:#N` row lapses only at its ceiling, 3x the event's p90;
# RAS-179: a `merge` or `deploy` one has none: never told, WAITING).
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
queuedo() { grep -c "	w8over:$1:" "$_ub" 2>/dev/null || true; }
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
check 'one past its ceiling: told' 'test "$(queuedo crup)" = 1'
check 'it names the ceiling, not a guessed time' \
  'grep -q "w8over:crup:700	.*(ceiling .*--on cr:#8 hit its ceiling" "$_ub"'

echo '# RAS-158: wt w8 --on writes the event and its ceiling'
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath \
  GIT_CONFIG_VALUE_0=/dev/null
git init -q "$_t/wr" && git -C "$_t/wr" commit -q --allow-empty -m init
git -C "$_t/wr" worktree add -q -b fix/w "$_t/wr/.worktrees/w"
printf '#!/bin/sh\nexit 1\n' > "$FAKE/bin/pr-push-check"
chmod +x "$FAKE/bin/pr-push-check"
_wf="$_w8/wr.waiting"
# ci and cr are waited on only while shipping.
printf '%s\n' '# SHIPPING' w > "$_w8/wr"
(cd "$_t/wr/.worktrees/w" && PATH="$_path" "$_bin/wt" w8 --on ci:7) 2>/dev/null
check 'the row carries its event, #-normalised' \
  'awk -F "\t" '"'"'$1 == "w" && $7 == "ci:#7" && $4 == "CI on #7"'"'"' \
    "$_wf" | grep -q .'
check 'its deadline is the 55 min cap (3x the CI p90 is 66)' \
  '_d="$(cut -f3 "$_wf")"
   test "$_d" = "$(date -v+55M +%FT%H:%M)" \
     || test "$_d" = "$(date -v+54M +%FT%H:%M)"'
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
echo '# the same --on event again keeps its start and deadline'
_wt8 --on cr:#7
_old_dl="$(_ago 2H)"
awk -F '\t' -v OFS='\t' -v d="$_old_dl" '{ $3 = d; $5 = 111 } 1' "$_wf" \
  > "$_wf.new" && mv "$_wf.new" "$_wf"
_out="$(_wt8 --on cr:7)"
check 'start and deadline kept' \
  'test "$(wc -l < "$_wf" | tr -d " ")" = 1 \
    && awk -F "\t" -v d="$_old_dl" '"'"'$3 == d && $5 == 111'"'"' "$_wf" \
      | grep -q .'
check 'overdue: says so on stdout' \
  'printf "%s" "$_out" | grep -q "still overdue since .*Rasmus is pinged"'
_wt8 --on ci:#7
check 'a different event replaces it' \
  'awk -F "\t" '"'"'$7 == "ci:#7" && $5 != 111'"'"' "$_wf" | grep -q .'
_wt8 --on ci:#9
check 'another PR replaces it' \
  'awk -F "\t" '"'"'$7 == "ci:#9"'"'"' "$_wf" | grep -q .'
rm -f "$_wf"

echo '# RAS-179: a merge or deploy wait has no deadline: never told'
_wt8 --on deploy:#7
check 'deploy: empty deadline, its event kept' \
  'awk -F "\t" '"'"'$1 == "w" && $3 == "" && $7 == "deploy:#7"'"'"' \
    "$_wf" | grep -q .'
_row nodl "" 950 | sed 's/$/	merge:#7/' > "$_w8/ice.waiting"
_ago 10H > "$LOCAL_CONFIG/wt-w8-stamp"; : > "$_ub"
sync
check 'wt-sync tells neither' \
  'test "$(queued nodl)$(queuedo nodl)$(queued w)$(queuedo w)" = 0000'
check 'and pings no overdue' '! cold'
rm -f "$_wf" "$_w8/ice.waiting"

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

echo '# an overdue --on tell marks the row told; the event ends it'
_r="$_t/r/ice/.worktrees/cr1"
_run() { PATH="$FAKE/bin:$_bin:$PATH" "$_bin/wt-tell" "$@"; }
: > "$LOCAL_CONFIG/wt-told"; : > "$FAKE/calls"; : > "$_ub"
{ _row cr1 "$(_ago 2H)" 800 | sed 's/$/\tcr:#9/'
  _row tm1 "$(_ago 2H)" 801 | sed 's/$/\t/'; } > "$_w8/ice.waiting"
_ago 10H > "$LOCAL_CONFIG/wt-w8-stamp"
# the overdue tell (as wt-sync queues it) lands in a chat that exists
printf '#!/bin/sh\nexit 0\n' > "$FAKE/bin/claude-msg"
chmod +x "$FAKE/bin/claude-msg"
_ts="$(awk -F '\t' '$1 == "cr1"' "$_w8/ice.waiting" | cut -f5)"
sync
check 'wt-sync queues the --on row once as w8over' \
  'test "$(queuedo cr1)" = 1 && test "$(queued cr1)" = 0'
check 'a timed row keeps its plain w8 key' 'test "$(queued tm1)" = 1'
# wt-tell with the key wt-sync queued, already told (delivery is not
# under test)
echo "$_r	w8over:cr1:800" >> "$LOCAL_CONFIG/wt-told"
_run "$_r" w8over:cr1:800 m p >/dev/null 2>&1
check 'told: the row stays, marked told (8th column)' \
  'awk -F "\t" '"'"'$1 == "cr1" && $5 == 800 && $8 == "told"'"'"' \
    "$_w8/ice.waiting" | grep -q .'
check 'its start and deadline are unchanged' \
  'awk -F "\t" '"'"'$1 == "cr1" && $5 == 800 && $7 == "cr:#9"'"'"' \
    "$_w8/ice.waiting" | grep -q .'
: > "$_ub"; sync
check 'wt-sync does not tell a told row again' \
  'test "$(queuedo cr1)" = 0 && test "$(queued cr1)" = 0'
echo '# ... a same-event re-run keeps the told row as is'
cp "$_w8/ice.waiting" "$_t/before"
git -C "$_t/wr" worktree remove --force "$_t/wr/.worktrees/w" 2>/dev/null
git -C "$_t/wr" worktree add -q -b fix/w2 "$_t/wr/.worktrees/w" 2>/dev/null
rm -f "$_wf"
_wt8 --on cr:#9
_old_dl="$(_ago 2H)"
awk -F '\t' -v OFS='\t' -v d="$_old_dl" '{ $3 = d; $5 = 222; $8 = "told" } 1' \
  "$_wf" > "$_wf.new" && mv "$_wf.new" "$_wf"
_out="$(_wt8 --on cr:9)"
check 're-run: row kept as is, still told, same start' \
  'awk -F "\t" '"'"'$1 == "w" && $5 == 222 && $8 == "told"'"'"' "$_wf" \
    | grep -q . && test "$(wc -l < "$_wf" | tr -d " ")" = 1'
check 're-run says it is still overdue' \
  'printf "%s" "$_out" | grep -q "still overdue since"'
_wt8 --on ci:#9
check 'a different event replaces the told row' \
  'awk -F "\t" '"'"'$7 == "ci:#9" && $8 == ""'"'"' "$_wf" | grep -q .'
rm -f "$_wf"

echo '# wt-cold keeps the told row STALLED from its original start'
printf 'cr1\tb/cr1\t%s\twhat cr1\t800\t\tcr:#9\ttold\n' "$(_ago 2H)" \
  > "$_w8/ice.waiting"
BIN="$_bin" WF="$_w8/ice.waiting" python3 - <<'PY' || _fail=1
import importlib.machinery, importlib.util, os, sys
loader = importlib.machinery.SourceFileLoader(
    'wt_cold', os.path.join(os.environ['BIN'], 'wt-cold'))
spec = importlib.util.spec_from_loader('wt_cold', loader)
w = importlib.util.module_from_spec(spec)
loader.exec_module(w)
b = w.Board.__new__(w.Board)
b.repo, b.root = 'r', '/'
b.snoozed, b.focus, b.claude, b.inbox = {}, {}, [], []
b.prs, b.open, b.blocked, b.slug_of = {}, [], {}, {'b/cr1': 'cr1'}
b.waiting = {r[0]: r for r in w.tsv(os.environ['WF'])}
it = dict(repo='r', root='/', sec='IN PROGRESS', branch='b/cr1',
          slug='cr1', path='/')
b.items = {'cr1': it}
w.judge(b, it, {})
dl = w.parse_when(b.waiting['cr1'][2])
ok = it['state'] == 'STALLED' and it.get('since') == dl \
    and 'overdue' in it['why']
print(('ok   ' if ok else 'FAIL ') + 'told row: STALLED, original start')
sys.exit(not ok)
PY
echo '# RAS-179: wt-cold counts a wait with no deadline WAITING'
printf 'nodl\tb/nodl\t\twhat nodl\t950\t\tdeploy:#9\n' \
  > "$_t/nodl.waiting"
BIN="$_bin" WF="$_t/nodl.waiting" python3 - <<'PY' || _fail=1
import importlib.machinery, importlib.util, os, sys
loader = importlib.machinery.SourceFileLoader(
    'wt_cold', os.path.join(os.environ['BIN'], 'wt-cold'))
spec = importlib.util.spec_from_loader('wt_cold', loader)
w = importlib.util.module_from_spec(spec)
loader.exec_module(w)
b = w.Board.__new__(w.Board)
b.repo, b.root = 'r', '/'
b.snoozed, b.focus, b.claude, b.inbox = {}, {}, [], []
b.prs, b.open, b.blocked, b.slug_of = {}, [], {}, {'b/nodl': 'nodl'}
b.waiting = {r[0]: r for r in w.tsv(os.environ['WF'])}
it = dict(repo='r', root='/', sec='SHIPPING', branch='b/nodl',
          slug='nodl', path='/')
b.items = {'nodl': it}
w.judge(b, it, {})
ok = it['state'] == 'WAITING' and 'overdue' not in it['why'] \
    and not it.get('w8')
print(('ok   ' if ok else 'FAIL ') + 'no deadline: WAITING, never overdue')
sys.exit(not ok)
PY

echo '# the event'"'"'s ending tell (w8: key) removes the told row'
echo "$_r	w8:cr1:800" >> "$LOCAL_CONFIG/wt-told"
_run "$_r" w8:cr1:800 m p >/dev/null 2>&1
check 'the ending tell ends it' '! grep -q "^cr1	" "$_w8/ice.waiting"'
_row tm2 "$(_ago 2H)" 900 > "$_w8/ice.waiting"
echo "$_r	w8:tm2:900" >> "$LOCAL_CONFIG/wt-told"
_run "$_t/r/ice/.worktrees/tm2" w8:tm2:900 m p >/dev/null 2>&1
check 'timed row: told = done, as before' '! grep -q "^tm2	" "$_w8/ice.waiting"'

exit "$_fail"
