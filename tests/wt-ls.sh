#!/bin/sh
#
# tests/wt-ls.sh — scenarios for bin/wt-ls (`wt ls`) against a temp
# repo with worktrees, a board, heads, Claude session files, a saved
# list and a throwaway tmux server. tmux-revive, wt and run-slot are
# fakes that log what they get. Nothing real is touched.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_t="$(mktemp -d /tmp/wls.XXXX)"
unset TMUX TMUX_PANE
export TMUX_TMPDIR="$_t/s" LOCAL_CONFIG="$_t/cfg" HOME="$_t/home" \
  CLAUDE_CONFIG_DIR="$_t/cc" FAKE="$_t/fake" SHELL=/bin/sh ENV= \
  GIT_CONFIG_NOSYSTEM=1
test -n "${KEEP:-}" || trap 'tmux kill-server 2>/dev/null; rm -rf "$_t"' EXIT
mkdir -p "$TMUX_TMPDIR" "$FAKE/bin" "$HOME/.config" \
  "$LOCAL_CONFIG/worktrees" "$LOCAL_CONFIG/wt-ls.prs" \
  "$CLAUDE_CONFIG_DIR/sessions"
export PATH="$FAKE/bin:$_root/bin:$PATH"
for _c in tmux-revive wt run-slot; do
  printf '#!/bin/sh\necho "%s $*" >> "$FAKE/log"\n' "$_c" > "$FAKE/bin/$_c"
done
# tmux-revive start: log its rows too.
cat > "$FAKE/bin/tmux-revive" <<'X'
#!/bin/sh
echo "tmux-revive $*" >> "$FAKE/log"
test "$1" != start || sed 's/^/row /' >> "$FAKE/log"
X
# wt stall prints its move, as the real one does.
cat > "$FAKE/bin/wt" <<'X'
#!/bin/sh
echo "wt $*" >> "$FAKE/log"
test "$1" != stall || echo "wt: $2 → # moved" >&2
X
chmod +x "$FAKE/bin/"*

_pass=0 _fail=0
_ok() { _pass=$((_pass + 1)); echo "ok   $1"; }
_no() { _fail=$((_fail + 1)); echo "FAIL $1"; }
_check() { if eval "$2"; then _ok "$1"; else _no "$1"; fi; }

# The repo `r`: main checkout plus worktrees x-10 .. x-14.
_r="$_t/r"
git init -q -b main "$_r"
git -C "$_r" -c user.name=t -c user.email=t@t commit -q --allow-empty -m 0
for _n in 10 11 12 13 14; do
  git -C "$_r" worktree add -q -b "fix/x-$_n" "$_r/.worktrees/x-$_n"
done
# Claude subagent worktrees: one live, one whose dir is gone.
for _a in live gone; do
  git -C "$_r" worktree add -q --lock --detach \
    "$_r/.claude/worktrees/agent-$_a"
done
rm -rf "$_r/.claude/worktrees/agent-gone"
echo "$_r" > "$HOME/.config/wt-sync-repos"
# Board: x-14 in P0, moved there from IN PROGRESS (r.p0); the rest
# IN PROGRESS, x-12 merged under SHIPPING.
cat > "$LOCAL_CONFIG/worktrees/r" <<X
# P0
fix/x-14
# IN PROGRESS
fix/x-11
fix/x-10
fix/x-13
# SHIPPING
fix/x-12
X
printf 'fix/x-14\tIN PROGRESS\n' > "$LOCAL_CONFIG/worktrees/r.p0"
echo x-10 > "$LOCAL_CONFIG/worktrees/r.head"
printf 'x-11\n' > "$LOCAL_CONFIG/worktrees/r.children"
printf '{"fix/x-13": [7, "MERGED"], "fix/x-12": [6, "MERGED"]}' \
  > "$LOCAL_CONFIG/wt-ls.prs/r"

# Live: x-10 a working Claude, x-11 an idle one, r a session only (no
# Claude: not a unit).
tmux -f /dev/null new-session -d -s x-10 -c "$_r/.worktrees/x-10" \
  'sleep 600'
tmux new-session -d -s x-11 -c "$_r/.worktrees/x-11" 'sleep 600'
tmux new-session -d -s r -c "$_r" /bin/sh
_claude() {
  _p="$(tmux display-message -p -t "=$1:" '#{window_id}.#{pane_id}')"
  sleep 600 & _pid=$!
  printf '{"sessionId":"%s","cwd":"%s","tmux":"%s:%s","status":"%s",
"statusUpdatedAt":%s}\n' "s$1" "$_r/.worktrees/$1" "$1" "$_p" "$2" \
    "$(( ($(date +%s) - 600) * 1000 ))" \
    > "$CLAUDE_CONFIG_DIR/sessions/$_pid.json"
}
_claude x-10 busy
_claude x-11 idle
# Saved from a dead server: x-12's chat, a gone worktree's chat.
printf 'x-12\tcli\t%s\tsx12\t1\t1\ngone-1\tcli\t%s\tsg\t-\t1\n' \
  "$_r/.worktrees/x-12" "$_r/.worktrees/gone-1" \
  > "$LOCAL_CONFIG/tmux-revive.saved"

_ls() { wt-ls --offline --view "$@" 2>&1; }
_st() { _ls --tsv | awk -F '\t' -v s="$1" '$2 == s { print $1 }'; }

_check "status: working and idle from the session files" \
  'test "$(_st x-10)" = working && test "$(_st x-11)" = idle'
_rsd="$LOCAL_CONFIG/run-slots"
mkdir -p "$_rsd"
printf '%s\tnew:x-14\t1\n' "$(( $(date +%s) + 300 ))" > "$_rsd/reserved"
printf '%s\tstart\tnew:x-13\t[]\n' "$(date +%s)" > "$_rsd/queue"
_slot() { _ls "slot:$1" --tsv | cut -f2 | sort | tr "\n" " "; }
_check "slot: run-slot's view per session (busy, idle, starting, queued)" \
  'test "$(_slot busy)" = "x-10 " && test "$(_slot idle)" = "x-11 " \
    && test "$(_slot starting)" = "x-14 " && test "$(_slot q)" = "x-13 "'
_check "status: a start run-slot admitted counts as working" \
  'test "$(_st x-14)" = working'
_check "wc: the room line first, run-slot's verdict for a new start" \
  '_ls --wc | head -1 | grep -q "^# room: \(open\|blocked\): .* GB free$"'
_check "wc: a failed slot read says so in the room line, not nothing" \
  'RUN_SLOTS=x _ls --wc | head -1 \
    | grep -q "^# room: unknown, slots not read (ValueError: "'
rm -f "$_rsd/reserved" "$_rsd/queue"
_check "status: idle says for how long" \
  '_ls --tsv | grep -q "^idle	x-11	r	fix/x-11	sx-11	10m	"'
_check "main checkout: no Claude in it, not a unit (not listed or counted)" \
  'test -z "$(_st r)" && ! _ls --wc --tsv | grep -q "	r	.*	r$"'
git init -q -b main "$_t/sm"
git -C "$_t/sm" -c user.name=t -c user.email=t@t commit -q --allow-empty -m 0
git init -q -b main "$_t/sup"
git -C "$_t/sup" -c protocol.file.allow=always submodule -q add "$_t/sm" sm
tmux new-session -d -s sm -c "$_t/sup/sm" /bin/sh
_check "main checkout: a submodule's, no Claude in it, is not a unit" \
  'test -z "$(_st sm)"'
tmux kill-session -t =sm
sleep 600 & _mpid=$!
printf '{"sessionId":"sr","cwd":"%s","tmux":"r:%s","status":"idle",
"statusUpdatedAt":%s}\n' "$_r" \
  "$(tmux display-message -p -t "=r:" '#{window_id}.#{pane_id}')" \
  "$(( ($(date +%s) - 600) * 1000 ))" \
  > "$CLAUDE_CONFIG_DIR/sessions/$_mpid.json"
_check "main checkout: a Claude running in it lists it" \
  'test -n "$(_st r)" && test "$(_st r)" != dormant'
kill $_mpid; wait $_mpid 2>/dev/null
rm "$CLAUDE_CONFIG_DIR/sessions/$_mpid.json"
tmux new-session -d -s x-14 -c "$_r/.worktrees/x-14" /bin/sh
: > "$FAKE/log"
_check "status: a worktree's session up with no Claude is dormant" \
  'test "$(_st x-14)" = dormant'
_check "revive: a dormant unit whose session is up is not respawned" \
  '_ls x-14 --revive | grep -q "^live	x-14	session up" \
    && ! grep -q "^row" "$FAKE/log"'
tmux kill-session -t =x-14
_check "status: a saved or session-less worktree is dormant" \
  'test "$(_st x-12)" = dormant && test "$(_st x-14)" = dormant'
_check "status: merged PR is stale, but not under SHIPPING" \
  'test "$(_st x-13)" = stale && test "$(_st x-12)" = dormant'
_check "status: a gone worktree is stale" \
  'test "$(_st gone-1)" = stale \
    && _ls --tsv | grep -q "^stale	gone-1	.*worktree gone"'
_check "agents: subagent worktrees, live or gone, are not listed" \
  '! _ls all --tsv | grep -q agent- && ! _ls --wc | grep -q agent-'
_check "status: head and child shown" \
  '_ls --tsv | grep -q "^working	x-10	.*	head	" \
    && _ls --tsv | grep -q "^idle	x-11	.*	child:x-10	"'
_check "view: grouped in status order with counts" \
  'test "$(_ls | grep "^#" | tr "\n" ";")" = \
    "# WORKING (1);# IDLE (1);# DORMANT (2);# STALE (2);"'
_check "view: within a status, board order, then ticket number" \
  'test "$(_ls dormant --tsv | cut -f2 | tr "\n" " ")" = "x-14 x-12 "'
_check "filter: a session glob, a repo, a head" \
  'test "$(_ls "x-1[01]" --tsv | wc -l)" -eq 2 \
    && test "$(_ls r --tsv | wc -l)" -eq 6 \
    && test "$(_ls head:x-10 --tsv | cut -f2 | tr "\n" " ")" = "x-10 x-11 "'
_check "filter: a Linear team prefix picks its tickets, any case" \
  'test "$(_ls x --tsv | wc -l)" -eq "$(_ls "x-*" --tsv | wc -l)" \
    && test "$(_ls X --tsv | wc -l)" -eq "$(_ls x --tsv | wc -l)" \
    && test "$(_ls gone --tsv | cut -f2)" = gone-1'
_check "filter: kinds narrow (status and repo)" \
  'test "$(_ls r idle --tsv | cut -f2)" = x-11'
_wc="working 1 [slot 1]  (r 1 [slot 1]);warm    0;idle    1  (r 1);  why  no turn yet 1;"
_wc="${_wc}dormant 2  (r 2);stale   2  (r 2);unstarted 0;"
_check "wc: --by repo is one count line per status, per repo, its why" \
  'test "$(_ls --wc --by repo | grep -v "^#" | tr "\n" ";")" = "$_wc"'
_check "wc: a filter narrows what is counted" \
  'test "$(_ls --wc idle --by repo | grep -c " 0$")" -eq 5'
# x-11 holds a pool stack lease and a docker-slot check-in, waits
# for a heavy job; x-12's check-in expired.
mkdir -p "$LOCAL_CONFIG/pool" "$LOCAL_CONFIG/docker-slot/in"
# Pool's reap would drop x-12's idle lease and dead heavy job.
printf '{"holders": [{"kind": "stack", "owner": "x-11", "units": 4,
"since": %s, "seen": %s}, {"kind": "browser", "owner": "x-12",
"since": 0, "seen": 0}, {"kind": "heavy", "owner": "x-12", "pid": 1999999,
"since": 0}], "queue": [{"kind": "heavy", "owner": "x-11",
"units": 4, "at": 0, "waiter": %s}]}' "$(( $(date +%s) - 3 * 86400 ))" \
  "$(date +%s)" "$$" > "$LOCAL_CONFIG/pool/state.json"
echo "$(( $(date +%s) + 600 ))" > "$LOCAL_CONFIG/docker-slot/in/x-11"
echo "$(( $(date +%s) - 600 ))" > "$LOCAL_CONFIG/docker-slot/in/x-12"
_check "highlight: a unit marks the slots it holds and waits for" \
  '_ls x-11 | grep -q "  slot:pool:stack 3d,docker  queued:pool:heavy  " \
    && ! _ls x-12 | grep -q "slot:"'
_check "highlight: wc marks the entries with such units, no own lines" \
  '_ls --wc idle | grep -qx \
    "idle    1 \[slot 1, queued 1\]  (r 1 \[slot 1, queued 1\])" \
    && _ls --wc | grep -qx \
      "  board  IN PROGRESS 1 \[slot 1, queued 1\]" \
    && _ls --wc dormant | grep -qx "  board  IN PROGRESS 1, SHIPPING 1" \
    && ! _ls --wc | grep -q "^slot\|^queued" \
    && _ls --wc --tsv | grep -qx "idle	board	IN PROGRESS	1	1	1	0"'
_check "filter: a highlight picks its units, narrowing an entry" \
  'test "$(_ls slot --tsv | cut -f2 | tr "\n" " ")" = "x-10 x-11 " \
    && test "$(_ls ip queued --tsv | cut -f2)" = x-11 \
    && test "$(_ls slot -queued --tsv | cut -f2)" = x-10'
_tty() { script -q /dev/null wt-ls --offline "$@" 2>&1 </dev/null \
  | tr -d "\r"; }
_esc="$(printf "\033")"
_check "highlight: color and a legend on a tty only, never piped" \
  '_tty --wc | head -1 | grep -q "# legend: ${_esc}\[36mslot" \
    && _tty --wc | grep -q "IN PROGRESS 1 \[${_esc}\[36mslot 1${_esc}" \
    && test -z "$(_tty --wc | sed "s/${_esc}\[[0-9;]*m//g" \
      | grep -v "# " | grep -E "^.{81}")" \
    && _tty x-11 | grep -q "${_esc}\[33mqueued:pool:heavy" \
    && ! _ls --wc | grep -q "legend\|$_esc" \
    && ! _ls x-11 | grep -q "legend\|$_esc" \
    && ! _ls --wc --tsv | grep -q "$_esc" \
    && ! NO_COLOR=1 _tty --wc | grep -q "legend\\|$_esc"'
rm -rf "$LOCAL_CONFIG/pool" "$LOCAL_CONFIG/docker-slot"
# x-11 (idle) and x-12 (dormant, SHIPPING) on an open w8, x-10 mid-turn
# with one, x-13 and x-14 past theirs (untold, told).
_w8="$LOCAL_CONFIG/worktrees/r.waiting"
{
  printf 'x-11\tfix/x-11\t2099-01-01T15:40\tci\t1\t%s\n' "$_r"
  printf 'x-12\tfix/x-12\t\t#6 merged\t1\t%s\tmerge:#6\n' "$_r"
  printf 'x-10\tfix/x-10\t2099-01-01T15:40\tci\t1\t%s\n' "$_r"
  printf 'x-13\tfix/x-13\t2000-01-01T00:00\tci\t1\t%s\n' "$_r"
  printf 'x-14\tfix/x-14\t2000-01-01T00:00\tci\t1\t%s\t\ttold\n' "$_r"
} > "$_w8"
_check "waiting: marks a unit stopped on an open w8, with its deadline" \
  '_ls x-11 | grep -q "  waiting:15:40  " \
    && _ls x-12 | grep -q "  waiting:merge:#6  "'
_check "waiting: the filter leaves out mid-turn and overdue ones" \
  'test "$(_ls waiting --tsv | cut -f2 | tr "\n" " ")" = "x-11 x-12 " \
    && test "$(_ls ip waiting --tsv | cut -f2)" = x-11'
_check "waiting: wc counts it on the board section, which stays" \
  '_ls --wc idle | grep -qx "  board  IN PROGRESS 1 \[waiting 1\]" \
    && _ls --wc --tsv | grep -qx "idle	board	IN PROGRESS	1	0	0	1"'
_check "waiting: in color with its legend on a tty" \
  '_tty --wc | head -1 | grep -q "38;5;74mwaiting"'
# x-10 mid-turn, its one tool call only waiting: parked.
_psf="$(grep -l '"sessionId":"sx-10"' "$CLAUDE_CONFIG_DIR"/sessions/*)"
sh -c 'sh -c "sleep 600; : shell-snapshots/" & wait' & _pk=$!
mv "$_psf" "$CLAUDE_CONFIG_DIR/sessions/$_pk.json"
sleep 1
_check "waiting: not a parked unit, still mid-turn" \
  '_ls x-10 | grep -q "kept: parked" \
    && test "$(_ls waiting --tsv | cut -f2 | tr "\n" " ")" = "x-11 x-12 "'
mv "$CLAUDE_CONFIG_DIR/sessions/$_pk.json" "$_psf"
pkill -P "$(pgrep -P "$_pk")"; kill "$_pk" 2>/dev/null
rm -f "$_w8"
_check "wc: --by rejects an unknown dimension" \
  '! _ls --wc --by repo,nope >/dev/null'

# x-11's chat: its turn ended $1 minutes ago, saying $2.
_turn() {
  _d="$CLAUDE_CONFIG_DIR/projects/$(printf %s "$_r/.worktrees/x-11" \
    | tr -c 'A-Za-z0-9\n' -)"
  mkdir -p "$_d"
  printf '{"type":"assistant","timestamp":"%s","message":{"content":[{"type":"text","text":"%s"}]}}\n' \
    "$(date -u -r $(( $(date +%s) - $1 * 60 )) +%FT%T)" "$2" \
    > "$_d/sx-11.jsonl"
}
_turn 10 "Done."
_close="$(date -r $(( $(date +%s) + 50 * 60 )) +%H:%M)"
_check "warm: idle under the close age, with when it may close" \
  'test "$(_st x-11)" = warm \
    && _ls --tsv | grep -q "^warm	x-11	.*	$_close	-	-	?\$" \
    && _ls warm | grep -q "^x-11 .*  closes $_close"'
_check "warm: a filter of its own; idle no longer picks it" \
  'test "$(_ls warm --tsv | cut -f2)" = x-11 \
    && ! _ls idle --tsv | grep -q "	x-11	"'
_check "wc: warm counts, with the earliest close" \
  '_ls --wc warm | grep -A1 "^warm" | tail -1 \
    | grep -q "^  closes $_close earliest$"'
_turn 70 "Want me to merge it?"
_check "idle: past the close age, held by a keep reason" \
  'test "$(_st x-11)" = idle \
    && _ls --tsv | grep -q "^idle	x-11	.*	asked me	-	-	?\$" \
    && _ls idle | grep -q "^x-11 .*  kept: asked me"'
_check "wc: idle's why line counts the keep reasons" \
  '_ls --wc idle | grep -A1 "^idle" | tail -1 | grep -q "^  why  asked me 1$"'
_check "wd park: its default takes warm and idle units" \
  'grep -q "wt ls --refs warm idle" "$_root/bin/wd-park"'
rm -rf "$CLAUDE_CONFIG_DIR/projects"

# Topics: x-14 and x-12 in one each through the ticket cache; x-13's
# id names no topic (other).
printf 't1\tShip it\tlabel:x\nt2\tSecond with no\t\n' \
  > "$LOCAL_CONFIG/topics"
printf 'X-12\tt2\nX-13\tt9\nX-14\tt1\n' > "$LOCAL_CONFIG/topics.tickets"
_dorm="dormant 2  (r 2);  board  IN PROGRESS 1, SHIPPING 1;"
_dorm="${_dorm}  topic  Second with no 1, Ship it 1;"
_check "wc: each status has board and topic lines under it" \
  'test "$(_ls --wc dormant | grep -A2 "^dormant" | tr "\n" ";")" = "$_dorm"'
_check "view: a moved row shows its origin section, then its topic" \
  '_ls dormant | grep -Eq "^x-14 +[0-9]+m  r  IN PROGRESS  Ship it"'
_gd="$_r/.git/worktrees"
_check "age: every row, the later of git and the live chat; - unknown" \
  'touch -t 202001010000 "$_gd/x-11/index" "$_gd/x-11/HEAD" \
    && _ls | grep -Eq "^x-11 +10m  r  " \
    && test "$(_ls --tsv | cut -f2,12 | grep -Ev "	[0-9]+[mhd]$")" \
      = "gone-1	-" \
    && ! _ls | grep -q "idle 10m"; _rc=$?
  touch "$_gd/x-11/index" "$_gd/x-11/HEAD"; test $_rc -eq 0'
_check "age: untouched 14 days is stale, its age in the age column" \
  'touch -t 202001010000 "$_gd/x-14/index" "$_gd/x-14/HEAD" \
    && _ls stale | grep -Eq "^x-14 +[0-9]{4}d  r  .*untouched$"; _rc=$?
  touch "$_gd/x-14/index" "$_gd/x-14/HEAD"; test $_rc -eq 0'
_check "view: a moved row with no origin shows IN PROGRESS, never P0" \
  'mv "$LOCAL_CONFIG/worktrees/r.p0" "$_t/p0" \
    && _ls --tsv | grep -q "^dormant	x-14	.*	IN PROGRESS	" \
    && ! _ls --tsv | grep -q "	P0	"; _rc=$?
  mv "$_t/p0" "$LOCAL_CONFIG/worktrees/r.p0"; test $_rc -eq 0'
_check "wc: no board row is none, no priority is other" \
  '_ls --wc stale | grep -qx "  board  IN PROGRESS 1, none 1" \
    && _ls --wc stale | grep -qx "  topic  other 2"'
_check "wc: --by picks the breakdowns" \
  'test "$(_ls --wc dormant --by=topic | grep -A1 "^dormant" | tr "\n" ";")" = \
    "dormant 2;  topic  Second with no 1, Ship it 1;"'
_check "wc: --tsv is status dim value count" \
  '_ls --wc --tsv | grep -qx "dormant	repo	r	2	0	0	0" \
    && _ls --wc --tsv | grep -qx "dormant	board	IN PROGRESS	1	0	0	0" \
    && _ls --wc --tsv | grep -qx "stale	topic	other	2	0	0	0" \
    && _ls --wc --tsv | grep -qx "idle	why	no turn yet	1	0	0	0" \
    && test "$(_ls --wc --tsv --by repo | wc -l)" -eq 5'

_check "filter: board:value, any case, - or _ for space" \
  'test "$(_ls dormant board:SHIPPING --tsv | cut -f2)" = x-12 \
    && test "$(_ls board:in-progress --tsv | wc -l)" -eq \
      "$(_ls "board:IN PROGRESS" --tsv | wc -l)" \
    && test "$(_ls board:in_progress stale --tsv | cut -f2)" = x-13'
_check "filter: board: prefix or initials (ship, ip)" \
  'test "$(_ls dormant board:ship --tsv | cut -f2)" = x-12 \
    && test "$(_ls board:ip --tsv | wc -l)" -eq \
      "$(_ls board:in-progress --tsv | wc -l)" \
    && test "$(_ls dormant ship --tsv | cut -f2)" = x-12'
_check "filter: board:none, repo:, head:" \
  'test "$(_ls stale board:none --tsv | cut -f2)" = gone-1 \
    && test "$(_ls repo:R --tsv | wc -l)" -eq 6 \
    && test "$(_ls head:X-10 --tsv | cut -f2 | tr "\n" " ")" = "x-10 x-11 "'
_check "filter: pr: state prefix, none, number" \
  'test "$(_ls pr:merged --tsv | cut -f2 | sort | tr "\n" " ")" \
      = "x-12 x-13 " \
    && test "$(_ls pr:m stale --tsv | cut -f2)" = x-13 \
    && test "$(_ls pr:#7 --tsv | cut -f2)" = x-13 \
    && test "$(_ls pr:6 --tsv | cut -f2)" = x-12 \
    && test "$(_ls pr:open --tsv | wc -l)" -eq 0 \
    && test "$(_ls pr:none --tsv | wc -l)" -eq \
      "$(($(_ls all --tsv | wc -l) - 2))"'
_check "filter: topic:, and dims narrow each other" \
  'test "$(_ls topic:ship-it --tsv | cut -f2)" = x-14 \
    && test "$(_ls topic:ship-it board:shipping --tsv | wc -l)" -eq 0'
_check "filter: a dim prefix spells it (t:, b:)" \
  'test "$(_ls t:ship-it --tsv | cut -f2)" = x-14 \
    && test "$(_ls dormant b:ship --tsv | cut -f2)" = x-12'
_check "filter: topic: fuzzy (prefix, word, letters in order), bare too" \
  'test "$(_ls t:ship --tsv | cut -f2)" = x-14 \
    && test "$(_ls t:with --tsv | cut -f2)" = x-12 \
    && test "$(_ls t:shpit --tsv | cut -f2)" = x-14 \
    && test "$(_ls second --tsv | cut -f2)" = x-12'
_check "filter: a dim: value naming nothing lists the names" \
  '_ls t:zzz --tsv | grep -q "topics: other"'
_check "filter: wc and actions take the same grammar" \
  '_ls --wc board:shipping --by repo | grep -qx "dormant 1  (r 1)"'
_check "filter: -FILTER excludes what it alone picks (status, repo, dim)" \
  'test "$(_ls all -stale --tsv | wc -l)" -eq 4 \
    && test "$(_ls dormant -x-12 --tsv | cut -f2)" = x-14 \
    && test -z "$(_ls -r --tsv)" \
    && test "$(_ls dormant -t:ship-it --tsv | cut -f2)" = x-12 \
    && test "$(_ls --wc -stale --tsv | cut -f1 | sort -u | tr "\n" " ")" \
      = "dormant idle working "'
_check "filter: an exclude counts as an action's filter" \
  '_ls -r --clean >/dev/null && ! grep -qs "wt done" "$FAKE/log"'
_check "filter: an unknown dim is refused" \
  '! _ls nope:x >/dev/null'

# Names: x-11's doc header, x-13's PR title, x-12's last commit,
# gone-1 (no worktree) its session.
mkdir -p "$_r/.worktrees/x-11/.jrb"
printf '# X-11: Drag the whole row with a ghost\nNow: x\n' \
  > "$_r/.worktrees/x-11/.jrb/doc.md"
_prs="$(cat "$LOCAL_CONFIG/wt-ls.prs/r")"
printf '{"fix/x-13": [7, "MERGED", "", "[X] Polish the flux (X-13)"], "fix/x-12": [6, "MERGED"]}' \
  > "$LOCAL_CONFIG/wt-ls.prs/r"
git -C "$_r/.worktrees/x-12" -c user.name=t -c user.email=t@t \
  commit -q --allow-empty -m "Teach the cat to fly"
_nm() { _ls "$@" --tsv | cut -f2 | sort | tr "\n" " "; }
_check "filter: name: the doc header, PR title, last commit, session" \
  'test "$(_nm n:ghost)" = "x-11 " && test "$(_nm name:flux)" = "x-13 " \
    && test "$(_nm n:cat)" = "x-12 " && test "$(_nm n:gone)" = "gone-1 " \
    && test -z "$(_nm n:X-13)"'
_check "filter: name: fuzzy, every word of a value, excluded with -" \
  'test "$(_nm n:polish-the)" = "x-13 " && test "$(_nm "n:drag ghost")" = "x-11 " \
    && test -z "$(_nm "n:drag cat")" && test "$(_nm n:pltf)" = "x-13 " \
    && test "$(_nm stale -n:flux)" = "gone-1 "'
_check "filter: id: session, ticket, its number, PR number" \
  'test "$(_nm i:x-13)" = "x-13 " && test "$(_nm id:13)" = "x-13 " \
    && test "$(_nm i:7)" = "x-13 " && test "$(_nm i:X-11)" = "x-11 " \
    && test "$(_nm i:gone)" = "gone-1 "'
printf '%s' "$_prs" > "$LOCAL_CONFIG/wt-ls.prs/r"

# Extension dims: wt-dim-fake in the private bin logs the refs it
# gets; wt-dim-evil on PATH only is never run.
mkdir -p "$HOME/.private/bin"
cat > "$HOME/.private/bin/wt-dim-fake" <<'X'
#!/bin/sh
cat >> "$FAKE/dim"
cut -f1,3 "$WT_REF_ROWS" >> "$FAKE/rows"
printf 'wt1:r/x-12\t{"title":"Ship ✅","n":{"a":[1,2]},"o":null}\n'
printf 'wt1:r/x-14\thello there\n'
test -z "${DIM_FAIL:-}" || exit 3
X
printf '#!/bin/sh\necho evil >> "$FAKE/log"\n' > "$FAKE/bin/wt-dim-evil"
chmod +x "$HOME/.private/bin/wt-dim-fake" "$FAKE/bin/wt-dim-evil"
: > "$FAKE/dim"
_ls --tsv >/dev/null
_check "dim ext: no such filter, no call" '! test -s "$FAKE/dim"'
_check "dim ext: NAME.path:VALUE, case-insensitive regex on the field" \
  'test "$(_ls fake.title:"SHIP ✅$" --tsv | cut -f2)" = x-12 \
    && test -z "$(_ls fake.title:hello --tsv)"'
_check "dim ext: NAME:VALUE on a string value, JSON stringified" \
  'test "$(_ls fake:hello --tsv | cut -f2)" = x-14 \
    && test "$(_ls fake.n:"\"a\":\[1,2" --tsv | cut -f2)" = x-12 \
    && test "$(_ls fake.n.a.1:2 --tsv | cut -f2)" = x-12'
_check "dim ext: a bad regex is a substring; null or missing is empty" \
  'test "$(_ls "fake:hello th(" --tsv | wc -l)" -eq 0 \
    && test "$(_ls "fake:o th" --tsv | cut -f2)" = x-14 \
    && test -z "$(_ls fake.o:. --tsv)" && test -z "$(_ls fake.z:. --tsv)"'
: > "$FAKE/dim"; : > "$FAKE/rows"
_check "dim ext: one call, on the units the built-ins kept only" \
  'test "$(_ls dormant fake:. --tsv | cut -f2 \
      | tr "\n" " ")" = "x-14 x-12 " \
    && test "$(tr "\n" " " < "$FAKE/dim")" = "wt1:r/x-14 wt1:r/x-12 "'
_check "dim ext: \$WT_REF_ROWS holds their keyed wt ref rows" \
  'test "$(tr "\t\n" ": " < "$FAKE/rows")" = "wt1:r/x-14:x-14 wt1:r/x-12:x-12 "'
_check "dim ext: one NAME.path widens, different ones narrow" \
  'test "$(_ls fake:hello fake:ship --tsv | wc -l)" -eq 2 \
    && test "$(_ls fake:hello fake.title:ship --tsv | wc -l)" -eq 0'
_check "dim ext: -NAME:VALUE drops what that dim alone keeps" \
  'test "$(_ls dormant -fake:hello --tsv | cut -f2)" = x-12'
_check "dim ext: wc counts what it keeps" \
  '_ls --wc fake.title:✅ --by repo | grep -qx "dormant 1  (r 1)"'
_check "dim ext: never from PATH; an unknown dim lists the ext ones" \
  '! _ls evil:x >/dev/null && ! grep -qs evil "$FAKE/log" \
    && _ls nope:x | grep -q "pr:, slot:, linear:, name:, id:, fake:"'
_check "dim ext: a failing dim warns, exits 1, keeps what it printed" \
  '_o="$(DIM_FAIL=1 wt-ls --offline --tsv fake:hello 2>&1)"; _rc=$?
   test $_rc = 1 && printf "%s\n" "$_o" | grep -q "wt-dim-fake exited 3" \
     && printf "%s\n" "$_o" | grep -q "	x-14	"'

_check "refs: piped, one ref per unit, sorted as the view" \
  'test "$(wt-ls --offline dormant | tr "\n" " ")" = "wt1:r/x-14 wt1:r/x-12 " \
    && test "$(wt-ls --offline --refs working)" = "wt1:r/x-10"'
_check "wc piped: the refs it counts, as ls piped" \
  'test "$(wt-ls --offline --wc dormant)" = "$(wt-ls --offline dormant)"'
_check "ls piped into: only those refs, then the filters (wlc | wls)" \
  'test "$(wt-ls --offline --wc dormant | wt-ls --offline --tsv \
      | cut -f2 | tr "\n" " ")" = "x-14 x-12 " \
    && test "$(wt-ls --offline dormant | wt-ls --offline --tsv x-12 \
      | cut -f2)" = x-12 \
    && test -z "$(: | wt-ls --offline --tsv)"'
_check "ref: refs back to their --tsv rows, in order, args or stdin" \
  'test "$(wt-ls --offline --resolve wt1:r/x-14 wt1:r/x-12 \
    | cut -f2 | tr "\n" " ")" = "x-14 x-12 " \
    && test "$(wt-ls --offline idle | wt-ls --offline --resolve | cut -f1,2)" \
      = "idle	x-11"'
_check "ref: a piped line's first TAB field is its ref" \
  'test "$(printf "wt1:r/x-12\t{\"a\":1}\n" \
    | wt-ls --offline --resolve --keyed | cut -f1,3)" = "wt1:r/x-12	x-12"'
_check "ref: --field prints one column" \
  'wt-ls --offline --resolve --field path wt1:r/x-12 \
    | grep -qx "/.*/r/.worktrees/x-12"'
_check "ref: an unknown ref fails on stderr, the rest still resolve" \
  '! wt-ls --offline --resolve wt1:r/nope x-11 wt1:r/x-11 >/dev/null 2>&1 \
    && test "$(wt-ls --offline --resolve wt1:q/x-11 wt1:r/x-11 2>&1 \
      | cut -f2 | tr "\n" ";")" = "wt ref: wt1:q/x-11: no such unit;x-11;"'

# A stale PR cache is served at once; a slow gh refreshes it behind.
cat > "$FAKE/bin/gh" <<'X'
#!/bin/sh
sleep 2
echo '[{"number":9,"state":"OPEN","headRefName":"fix/x-14"},
{"number":8,"state":"MERGED","headRefName":"fix/x-15",
"mergeCommit":{"oid":"abc"},"title":"T"}]'
X
chmod +x "$FAKE/bin/gh"
touch -t 202001010000 "$LOCAL_CONFIG/wt-ls.prs/r"
_s="$(date +%s)"
_out="$(wt-ls --tsv 2>&1)"
_check "prs: a stale cache is served, gh not waited on" \
  'test $(($(date +%s) - _s)) -le 1 \
    && printf "%s\n" "$_out" | grep -q "^stale	x-13	.*#7:merged"'
for _i in 1 2 3 4 5 6 7 8; do
  grep -q x-14 "$LOCAL_CONFIG/wt-ls.prs/r" && break; sleep 0.5
done
_check "prs: then refreshed in the background" \
  'grep -q "\"fix/x-14\": \[9, \"OPEN\", \"\", \"\"]" "$LOCAL_CONFIG/wt-ls.prs/r"'
_check "prs: a merged one keeps its merge commit; its title kept" \
  'grep -q "\"fix/x-15\": \[8, \"MERGED\", \"abc\", \"T\"]" \
    "$LOCAL_CONFIG/wt-ls.prs/r"'
printf '{"fix/x-13": [7, "MERGED"], "fix/x-12": [6, "MERGED"]}' \
  > "$LOCAL_CONFIG/wt-ls.prs/r"

_bd="$LOCAL_CONFIG/worktrees/r"
cp "$_bd" "$_t/board"
: > "$FAKE/log"
_out="$(_ls all --stall)"
_check "stall: IN PROGRESS rows nothing moves (idle, stale, dormant P0)" \
  'grep -qx "wt stall fix/x-11 x-11" "$FAKE/log" \
    && grep -qx "wt stall fix/x-13 x-13" "$FAKE/log" \
    && grep -qx "wt stall fix/x-14 x-14" "$FAKE/log" \
    && printf "%s\n" "$_out" | grep -qx "stalled	x-11"'
_check "stall: never a working one, a row off IN PROGRESS or the main" \
  '! grep -q "stall fix/x-10\|stall fix/x-12\|stall main" "$FAKE/log"'
printf 'x-11\tfix/x-11\t2099-01-01T00:00\tci\t\t%s\n' "$_r" \
  > "$_bd.waiting"
: > "$FAKE/log"
_ls x-11 --stall >/dev/null
_check "stall: an open wt w8 moves it" '! test -s "$FAKE/log"'
printf 'x-11\tfix/x-11\t2000-01-01T00:00\tci\t\t%s\t\ttold\n' "$_r" \
  > "$_bd.waiting"
_ls x-11 --stall >/dev/null
_check "stall: an overdue, told w8 doesn't" \
  'grep -qx "wt stall fix/x-11 x-11" "$FAKE/log"'
rm -f "$_bd.waiting"
printf '# STALLED\nfix/x-10\nfix/x-11\n' > "$_bd"
: > "$FAKE/log"
_out="$(_ls all --stall)"
_check "stall: a STALLED row that moves again goes back, idle stays" \
  'grep -qx "wt stall fix/x-10 x-10 back" "$FAKE/log" \
    && ! grep -q "x-11" "$FAKE/log" \
    && printf "%s\n" "$_out" | grep -qx "moving	x-10	mid-turn"'
cp "$_t/board" "$_bd"

: > "$FAKE/log"
_check "action: needs a filter" \
  '! wt-ls --offline --kill 2>/dev/null && ! test -s "$FAKE/log"'
_ls x-12 x-14 --revive >/dev/null
_check "revive: saved chats and bare worktrees go to tmux-revive start" \
  'grep -qx "tmux-revive start" "$FAKE/log" \
    && grep -q "^row x-12	cli	.*	sx12	1$" "$FAKE/log" \
    && grep -q "^row x-14	-	.*/x-14	-	-$" "$FAKE/log"'
: > "$FAKE/log"
_ls x-12 --revive --agents >/dev/null
_check "revive: --agents passes --agent" \
  'grep -qx "tmux-revive start --agent" "$FAKE/log"'
: > "$FAKE/log"
_out="$(_ls x-10 x-13 --revive)"
_check "revive: never a live one, a stale one only with --force" \
  'printf "%s\n" "$_out" | grep -q "^live	x-10" \
    && printf "%s\n" "$_out" | grep -q "^skip	x-13	stale" \
    && ! grep -q "^row" "$FAKE/log"'
_out="$(_ls x-10 --kill)"
_check "kill: refused while its agent works" \
  'printf "%s\n" "$_out" | grep -q "^skip	x-10	agent working" \
    && tmux has-session -t =x-10'
_out="$(_ls x-10 --stop)"
_check "stop: refused while its agent works" \
  'printf "%s\n" "$_out" | grep -q "^skip	x-10	working"'
_ls x-11 --kill >/dev/null
_check "kill: saves the session first, then kills it" \
  'grep -qx "tmux-revive save x-11" "$FAKE/log" \
    && ! tmux has-session -t =x-11'
mkdir -p "$_r/.worktrees/gone-2"
tmux new-session -d -s gone-2 -c "$_r/.worktrees/gone-2" /bin/sh
rmdir "$_r/.worktrees/gone-2"
: > "$FAKE/log"
_ls stale --clean >/dev/null
_check "clean: merged PR is wt done, gone worktree leaves the list" \
  'grep -qx "wt done fix/x-13" "$FAKE/log" \
    && grep -qx "tmux-revive forget gone-1" "$FAKE/log"'
_check "clean: a gone worktree's session still up ends" \
  '! tmux has-session -t =gone-2 2>/dev/null'

# Linear: the fetch through prio's Linear client (a fake paging
# twice, the units' ticket states on its first page), then what wt ls
# makes of the caches. X-10 has a unit.
cat > "$FAKE/linear" <<'X'
#!/bin/sh
_b="$(cat)"
printf '%s\n' "$_b" >> "$FAKE/bodies"
_i() { printf '{"identifier":"%s","title":"t","url":"https://linear.app/w/issue/%s/%s","updatedAt":"2020-01-01T00:00:00.000Z","state":{"name":"%s","type":"%s"},"assignee":%s}' "$@"; }
_s() { printf '{"identifier":"%s","state":{"name":"%s","type":"%s"}}' "$@"; }
if printf '%s' "$_b" | grep -q '"a": null'; then
  printf '{"data":{"t0":{"nodes":[%s,%s,%s,%s]},"issues":{"nodes":[%s,%s],"pageInfo":{"hasNextPage":true,"endCursor":"c"}}}}' \
    "$(_s X-10 Done completed)" "$(_s X-12 Done completed)" \
    "$(_s X-13 Done completed)" "$(_s X-14 Canceled canceled)" \
    "$(_i RAS-7 RAS-7 do-the-thing Todo unstarted '{"name":"me","isMe":true}')" \
    "$(_i X-10 X-10 started Todo unstarted null)"
else
  printf '{"data":{"issues":{"nodes":[%s,%s],"pageInfo":{"hasNextPage":false}}}}' \
    "$(_i RAS-8 RAS-8 later Backlog backlog '{"name":"Kim","isMe":false}')" \
    "$(_i EXP-3 EXP-3 other-team Backlog backlog '{"name":"me","isMe":true}')"
fi
X
chmod +x "$FAKE/linear"
PRIO_LINEAR_CMD="$FAKE/linear" wt-ls --fetch-linear
_check "linear: one query asks for every unit's ticket, its first page" \
  'test "$(wc -l < "$FAKE/bodies")" -eq 2 \
    && head -1 "$FAKE/bodies" | grep -qF "{\"eq\": \"GONE\"}}}, {\"number\": {\"in\": [1]}}" \
    && head -1 "$FAKE/bodies" | grep -qF "{\"number\": {\"in\": [10, 11, 12, 13, 14]}}" \
    && ! tail -1 "$FAKE/bodies" | grep -q "t0"'
_check "linear: each row its ticket state; missing from the cache is ?" \
  '_ls | grep -Eq "^x-12 .*#6:merged  linear:Done" \
    && _ls | grep -Eq "^x-11 .*  linear:\?" \
    && test "$(_ls --tsv | awk -F "\t" "\$2 == \"x-14\" { print \$16 }")" \
      = Canceled \
    && test "$(wt-ls --offline --resolve --field linear \
      "$(wt-ls --offline --refs x-13)")" = Done'
_check "linear: a Done or Canceled ticket, no Claude, is the stale reason" \
  '_ls --tsv | grep -q "^stale	x-13	.*	ticket done	" \
    && _ls --tsv | grep -q "^stale	x-14	.*	ticket canceled	" \
    && ! _ls --tsv | grep -q "	x-13	.*pr merged" \
    && test "$(_st x-10)" = working && test "$(_st x-12)" = dormant'
_check "linear: filter by state prefix or initials, any case; ? and none" \
  'test "$(_ls linear:done --tsv | cut -f2 | sort | tr "\n" " ")" \
      = "x-10 x-12 x-13 " \
    && test "$(_ls l:CAN --tsv | cut -f2)" = x-14 \
    && test "$(_ls l:c --tsv | cut -f2)" = x-14 \
    && test "$(_ls "linear:?" stale --tsv | cut -f2)" = gone-1 \
    && ! _ls linear:none --tsv | grep -q "	"'
_check "linear: wc --by linear counts states" \
  '_ls --wc stale --by linear | grep -qx "  linear  ? 1, Canceled 1, Done 1"'
: > "$FAKE/log"
_ls x-13 x-14 --clean >/dev/null
_check "linear: clean is wt done for a Done ticket, cancel for Canceled" \
  'grep -qx "wt done fix/x-13" "$FAKE/log" \
    && grep -qx "wt cancel fix/x-14" "$FAKE/log"'
printf '#!/bin/sh\nsleep 2\nexec "$FAKE/linear"\n' > "$FAKE/slow"
chmod +x "$FAKE/slow"
echo '{}' > "$LOCAL_CONFIG/wt-ls.linear"
touch -t 202001010000 "$LOCAL_CONFIG/wt-ls.linear"
rm -f "$LOCAL_CONFIG/wt-ls.linear.lock"
_s0="$(date +%s)"
PRIO_LINEAR_CMD="$FAKE/slow" wt-ls --tsv >/dev/null 2>&1
_s1="$(date +%s)"
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
  grep -q Canceled "$LOCAL_CONFIG/wt-ls.linear" && break
  sleep 0.5
done
_check "linear: a stale cache is refreshed in the background, not waited on" \
  'test $((_s1 - _s0)) -lt 2 && grep -q Canceled "$LOCAL_CONFIG/wt-ls.linear"'
_check "unstarted: the fetch pages through Linear into the cache" \
  'test "$(grep -o "\"identifier\"" "$LOCAL_CONFIG/wt-ls.unstarted" \
    | wc -l)" -eq 4'
_check "unstarted: no unit's, by team then Todo first, the team as repo" \
  'test "$(_ls unstarted --tsv | cut -f2 | tr "\n" " ")" \
    = "exp-3-other-team ras-7-do-the-thing ras-8-later " \
    && _ls unstarted | grep -q "^ras-8-later .*RAS  Backlog  for Kim$"'
_check "unstarted: filters by state, team, and -unstarted drops them" \
  'test "$(_ls unstarted todo --tsv | cut -f2)" = ras-7-do-the-thing \
    && test "$(_ls ras --tsv | wc -l)" -eq 2 \
    && test "$(_ls unstarted exp --tsv | cut -f2)" = exp-3-other-team \
    && ! _ls -unstarted --tsv | grep -q "^unstarted"'
_check "unstarted: wc counts them, per team and board" \
  '_ls --wc unstarted | grep -qx "unstarted 3  (RAS 2, EXP 1)" \
    && _ls --wc unstarted | grep -qx "  board  Backlog 2, Todo 1" \
    && _ls --wc unstarted --tsv | grep -qx "unstarted	team	EXP	1	0	0	0"'
_ref="$(wt-ls --offline --refs unstarted todo)"
_check "unstarted: wt ref skips one, naming wd start; --unstarted keeps it" \
  'test "$_ref" = wt1:linear/ras-7-do-the-thing \
    && wt-ls --offline --resolve "$_ref" 2>&1 >/dev/null \
      | grep -qx "wt ref: $_ref: unstarted ticket, no unit yet (wd start $_ref)" \
    && ! wt-ls --offline --resolve "$_ref" 2>/dev/null \
    && wt-ls --offline --resolve --unstarted --field url "$_ref" \
      | grep -qx "https://linear.app/w/issue/RAS-7/do-the-thing"'
: > "$FAKE/log"
_ls unstarted --kill >/dev/null
_ls unstarted --stop >/dev/null
_check "unstarted: actions never touch one" '! test -s "$FAKE/log"'
cat > "$FAKE/bin/wt" <<'X'
#!/bin/sh
test "$1" != ref || { shift; exec wt-ls --offline --resolve "$@"; }
echo "wt $* in $PWD WT_NO_ATTACH=$WT_NO_ATTACH" >> "$FAKE/log"
X
printf '#!/bin/sh\necho "lin $*" >> "$FAKE/log"\n' > "$FAKE/bin/lin"
printf '#!/bin/sh\nexit 0\n' > "$FAKE/bin/wt-quiet"
chmod +x "$FAKE/bin/"*
_check "wd start -n: says what it would run, runs nothing" \
  'echo "$_ref" | wd-start -n --repo "$_r" \
      | grep -q "would start RAS-7: cd .*/r && WT_NO_ATTACH=1 wt feat" \
    && ! grep -q "^wt feat" "$FAKE/log"'
_check "wd start: wt feat in the repo, then the ticket In Progress" \
  'wd-start --repo "$_r" "$_ref" >/dev/null \
    && grep -q "^wt feat https://linear.app/w/issue/RAS-7/do-the-thing in .*/r WT_NO_ATTACH=1$" "$FAKE/log" \
    && grep -qx "lin state In Progress RAS-7" "$FAKE/log"'
_check "wd start: a started unit's ref is its one line, exit 1" \
  '! wd-start -n --repo "$_r" "$(wt-ls --offline --refs x-10)" 2>/dev/null \
    && wd-start -n --repo "$_r" "$(wt-ls --offline --refs x-10)" 2>&1 \
      | grep -q "already a unit"'

# An untrusted repo hook (jrb-hook's state) heads the view.
mkdir -p "$_t/hr/.jrb"
printf '#!/bin/sh\n' > "$_t/hr/.jrb/wt-hook"; chmod +x "$_t/hr/.jrb/wt-hook"
printf '%s\tx\t%s\n' "$_t/hr/.jrb/wt-hook" "$(date +%s)" \
  > "$LOCAL_CONFIG/jrb-hook.untrusted"
_check "untrusted hook: wt ls and wc open on a banner" \
  'wt-ls --offline --view | head -1 | grep -qx "! hr hook untrusted since [0-9:]*: tells and verdicts off (dev trust)" \
    && wt-ls --offline --view --wc | head -1 | grep -q "^! hr hook"'
_check "untrusted hook: refs and --tsv stdout stay clean" \
  '! wt-ls --offline --refs 2>/dev/null | grep -q "^!" \
    && ! wt-ls --offline --tsv 2>/dev/null | grep -q "^!"'
rm -f "$LOCAL_CONFIG/jrb-hook.untrusted"

kill $(jobs -p) 2>/dev/null; wait 2>/dev/null
echo "$_pass passed, $_fail failed"
test "$_fail" = 0
