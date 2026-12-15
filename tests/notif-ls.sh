#!/bin/sh
#
# tests/notif-ls.sh — scenarios for bin/notif-ls (`notif ls` / `notif
# wc`) against a temp repo with worktrees, a board, an inbox and a
# recent file, and a throwaway tmux server. Nothing real is touched.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_t="$(mktemp -d /tmp/nls.XXXX)"
unset TMUX TMUX_PANE
export TMUX_TMPDIR="$_t/s" LOCAL_CONFIG="$_t/cfg" HOME="$_t/home" \
  CLAUDE_CONFIG_DIR="$_t/cc" SHELL=/bin/sh ENV= GIT_CONFIG_NOSYSTEM=1 \
  RUN_SLOTS="$_t/rs"
test -n "${KEEP:-}" || trap 'tmux kill-server 2>/dev/null; rm -rf "$_t"' EXIT
mkdir -p "$TMUX_TMPDIR" "$HOME/.config" "$LOCAL_CONFIG/worktrees" \
  "$LOCAL_CONFIG/wt-ls.prs" "$CLAUDE_CONFIG_DIR/sessions"
export PATH="$_root/bin:$PATH"

_pass=0 _fail=0
_ok() { _pass=$((_pass + 1)); echo "ok   $1"; }
_no() { _fail=$((_fail + 1)); echo "FAIL $1"; }
_check() { if eval "$2"; then _ok "$1"; else _no "$1"; fi; }

# The repo `r`: main checkout plus worktrees x-10, x-11.
_r="$_t/r"
git init -q -b main "$_r"
git -C "$_r" -c user.name=t -c user.email=t@t commit -q --allow-empty -m 0
for _n in 10 11; do
  git -C "$_r" worktree add -q -b "fix/x-$_n" "$_r/.worktrees/x-$_n"
done
echo "$_r" > "$HOME/.config/wt-sync-repos"
printf '# IN PROGRESS\nfix/x-10\n# NEEDS FOCUS\nfix/x-11\n' \
  > "$LOCAL_CONFIG/worktrees/r"
tmux -f /dev/null new-session -d -s x-10 -c "$_r/.worktrees/x-10" \
  'sleep 600'
_p10="$(tmux display-message -p -t '=x-10:' '#{pane_id}')"

# Private source rules, the overlay's seam: a title or a ref.
printf '^RAS-[0-9]+$\tlinear\n^paper:|Paper thread\tpaper\n' \
  > "$LOCAL_CONFIG/notif-sources"

# Pending: x-10 by its live pane (keyed @default, ctx naming another
# session), x-11 by its ctx, the main checkout by its path (no Claude
# there: no unit), one with no unit, a junk line. Recent: cleared
# epoch first, then the row.
_n="$(date +%s)"
_a() { echo $((_n - $1)); }
{
  printf '%s\tother:cli.0\tCI\tred\t/x\t%s@default\t\tfail\t\t\tgithub\n' \
    "$(_a 60)" "$_p10"
  printf '%s\tx-11:cli.0\tClaude\tasks\t/x\t%%999\tsticky\tblocked\ts1\n' \
    "$(_a 7200)"
  printf '%s\tr\tbuild\tdone\t%s\t\t\t\t\n' "$(_a 30)" "$_r"
  printf '%s\tlinear-listener\tRAS-1\tbacklog\t/\t\t\tfail\t\n' \
    "$(_a 172800)"
  printf 'a message split by\traw newlines\n'
} > "$LOCAL_CONFIG/notifications"
{
  printf '%s\t%s\tx-10:cli.0\tdone\tok\t/x\t%s\tsticky\tfyi\ts2\n' \
    "$(_a 5)" "$(_a 600)" "$_p10"
  printf '%s\t%s\tx-11:cli.0\tPR\tmerged\t/x\t\t\tmerge\t\n' \
    "$(_a 5)" "$(_a 300)"
} > "$LOCAL_CONFIG/notifications.recent"

_ls() { notif-ls --view -a "$@" 2>&1; }
_col() { _c="$1"; shift; _ls --tsv "$@" | cut -f"$_c" | tr '\n' ' '; }

_check "ls: pending only by default; -a, all or a state filter: recent too" \
  'test "$(notif-ls --tsv | cut -f13 | tr "\n" " ")" \
    = "build CI Claude RAS-1 " \
    && test "$(notif-ls --tsv all | wc -l | tr -d " ")" = 6 \
    && test "$(notif-ls --tsv --all | wc -l | tr -d " ")" = 6 \
    && test "$(notif-ls --tsv recent | cut -f13 | tr "\n" " ")" = "PR done " \
    && test "$(notif-ls --tsv -pending | cut -f13 | tr "\n" " ")" \
    = "PR done " \
    && test "$(notif-ls --wc --view | tr -s " " | cut -d" " -f1-2 \
    | grep -v "^ " | tr "\n" ,)" = "pending 4," \
    && notif-ls --wc --view -a | grep -q "^recent  2"'
_check "ls: -a pending then recent, newest first; a junk line skipped" \
  'test "$(_col 3 | cut -c1-2)" = "- " \
    && test "$(_col 13)" = "build CI Claude RAS-1 PR done "'
_check "ls: a row's unit by its live pane, its ctx; a bare main: none" \
  'test "$(_col 8)" = "r x-10 x-11 linear-listener x-11 x-10 " \
    && test "$(_col 9 | cut -d" " -f1-3)" = "- wt1:r/x-10 wt1:r/x-11"'
_check "ls: repo and board from the unit; none without one" \
  'test "$(_col 6)" = "r r r none r r " \
    && test "$(_ls --tsv | cut -f7 | tr "\n" ,)" \
    = "none,IN PROGRESS,NEEDS FOCUS,none,NEEDS FOCUS,IN PROGRESS,"'
_check "ls: no class is unset, no mode -" \
  'test "$(_col 4 | cut -d" " -f1)" = unset \
    && test "$(_col 5 | cut -d" " -f1)" = -'
_check "view: grouped by state with counts" \
  '_ls | grep -qx "# PENDING (4)" && _ls | grep -qx "# RECENT (2)" \
    && _ls | grep -q "^  1m  github   x-10 .* CI — red$"'

_check "filter: a state, a class by prefix, sticky" \
  'test "$(_col 13 recent)" = "PR done " \
    && test "$(_col 13 bl)" = "Claude " \
    && test "$(_col 13 sticky)" = "Claude done "'
_check "filter: one kind widens, kinds narrow" \
  'test "$(_col 13 fail merge)" = "CI RAS-1 PR " \
    && test "$(_col 13 fail pending)" = "CI RAS-1 "'
_check "filter: class:, c: loose (letters in order), unset" \
  'test "$(_col 13 c:mrg)" = "PR " && test "$(_col 13 class:unset)" = "build "'
_check "filter: repo, repo:none, board by initials, board:none" \
  'test "$(_col 13 repo:none)" = "RAS-1 " \
    && test "$(_col 13 nf)" = "Claude PR " \
    && test "$(_col 13 b:none)" = "build RAS-1 " \
    && test "$(_ls --tsv r | wc -l | tr -d " ")" = 5'
_check "filter: age:>1h older, age:<2m newer, a bare amount older" \
  'test "$(_col 13 "age:>1h")" = "Claude RAS-1 " \
    && test "$(_col 13 "age:<2m")" = "build CI " \
    && test "$(_col 13 a:1d)" = "RAS-1 "'
_check "filter: day: a date prefix, mode:, state:" \
  'test "$(_ls --tsv "day:$(date +%Y)" | wc -l | tr -d " ")" = 6 \
    && test "$(_col 13 m:st st:rec)" = "done "'
_check "filter: a session glob" \
  'test "$(_col 13 "x-1*")" = "CI Claude PR done "'
_check "filter: -FILTER excludes what it alone picks" \
  'test "$(_col 13 -recent -fail)" = "build Claude " \
    && test "$(_col 13 -age:\>1h pending)" = "build CI "'
_check "filter: an unknown dim and a bad age are refused" \
  '! notif-ls zz:1 2>/dev/null && ! notif-ls "age:soon" 2>/dev/null \
    && notif-ls zz:1 2>&1 | grep -q "filter by source:, class:"'
_check "filter: a class naming nothing lists the classes" \
  '_ls c:zzz | grep -q "no class; classes: blocked, check, env"'

_check "source: stored, else a rule, else derived; the view's column" \
  'test "$(_col 18)" = "other github agent linear other other " \
    && test "$(_col 13 s:a)" = "Claude " \
    && test "$(_col 13 so:lin s:gh)" = "CI RAS-1 " \
    && test "$(_col 13 -s:other)" = "CI Claude RAS-1 " \
    && _ls | grep -q "^  2d  linear   linear-listener  RAS-1"'
_check "wc: per state its total, per repo, then source and board" \
  'test "$(_ls --wc | head -1)" = "pending 4  (r 3, none 1)" \
    && _ls --wc | grep -qx "  source  agent 1, github 1, linear 1, other 1" \
    && _ls --wc --by class | grep -qx "  class  fail 2, blocked 1, unset 1" \
    && _ls --wc | grep -qx "  board  none 2, IN PROGRESS 1, NEEDS FOCUS 1"'
_check "wc: a filter narrows what is counted" \
  'test "$(_ls --wc fail | head -1)" = "pending 2  (none 1, r 1)"'
_check "wc: --tsv is state dim value count" \
  '_ls --wc --tsv | grep -qx "recent	source	other	2" \
    && ! _ls --wc --tsv | grep -q "	0$"'
_check "wc: --by day counts per arrival date; --by rejects others" \
  '_ls --wc --by day pending "age:<1m" \
    | grep -qx "  day  $(date +%Y-%m-%d) 1" \
    && ! notif-ls --wc --by topic 2>/dev/null'

_ids() { notif-ls --tsv "$@" | cut -f17 | sort | tr '\n' ' '; }
_same() { test "$(_ids "$@")" = "$(notif-ls "$@" | notif-ls --tsv \
  | cut -f17 | sort | tr '\n' ' ')" \
  && test "$(_ids "$@")" = "$(notif-ls --wc "$@" | notif-ls --tsv \
  | cut -f17 | sort | tr '\n' ' ')"; }
_check "refs: piped, a line per row: its unit once, then its id" \
  'test "$(notif-ls -a | cut -f1 | tr "\n" " ")" \
    = " wt1:r/x-10 wt1:r/x-11    " \
    && test "$(notif-ls -a | cut -f2 | tr "\n" " ")" = "$(_col 17)" \
    && test "$(notif-ls --wc -a merge | cut -f1)" = "wt1:r/x-11"'
_check "refs: nls F | nls and nlc F | nls are nls F" \
  '_same && _same fail && _same r && _same recent && _same "age:>1h" \
    && _same b:none'
_check "refs: an id names its row, a recent one too" \
  'test "$(notif-ls pending r | notif-ls --tsv recent | wc -l)" -eq 0 \
    && test "$(notif-ls recent | notif-ls --tsv | cut -f13 | tr "\n" " ")" \
    = "PR done "'
notif-ls -a > "$_t/ids1"
cp "$LOCAL_CONFIG/notifications" "$_t/inbox1"
printf '%s\tz\tnew\trow\t/\t\t\tfyi\t\n' "$(date +%s)" \
  >> "$LOCAL_CONFIG/notifications"
_check "refs: ids stay put while rows come" \
  'test "$(notif-ls < "$_t/ids1" | cut -f2)" = "$(cut -f2 "$_t/ids1")" \
    && test "$(notif-ls -a | wc -l | tr -d " ")" = 7'
cp "$_t/inbox1" "$LOCAL_CONFIG/notifications"
_check "refs piped in: only rows of those units, pending ones by default" \
  'test "$(echo wt1:r/x-10 | notif-ls --tsv | cut -f13)" = CI \
    && test "$(echo wt1:r/x-10 | notif-ls -a --tsv | cut -f13 | tr "\n" " ")" \
    = "CI done "'
_check "refs: nlc | wls lists those units" \
  'test "$(notif-ls fail | wt-ls --offline --tsv | cut -f2)" = x-10'
_check "notif: ls and wc dispatch to notif-ls" \
  'test "$(notif ls -a --tsv | wc -l | tr -d " ")" = 6 \
    && notif wc --view | head -1 | grep -q "^pending 4"'

# A reply to a `wd tmsend` post: its ctx names the doc and its units,
# Done ones (no worktree) too.
printf '%s\t%s\tSlack: J in #s\thi L\t%s\t\t\tslack\t\tslack:C1:1.2\n' \
  "$(_a 10)" "tm:threads wt1:r/x-10 wt1:r/gone" "$_r" \
  >> "$LOCAL_CONFIG/notifications"
_check "tm: a reply row's session, units and ref from its ctx" \
  'test "$(_col 8 tm)" = "tm:threads " \
    && test "$(_col 9 tm)" = "wt1:r/x-10 " \
    && test "$(_col 16 tm)" = "slack:C1:1.2 " \
    && test "$(_col 13 tm:threads)" = "Slack: J in #s " \
    && test -z "$(_col 13 tm:other)"'
_check "tm: piped, every unit of the row, a Done one too" \
  'test "$(notif-ls tm:threads | cut -f1 | tr "\n" " ")" \
    = "wt1:r/x-10 wt1:r/gone " && _same tm \
    && test "$(echo wt1:r/gone | notif-ls --tsv | cut -f13)" \
    = "Slack: J in #s"'

# A reply whose worktree is gone: no unit, its own ref.
printf '%s\t%s\tWatch: Bo\tCSV?\t%s\t\t\tstray\t\tstray:watch:w1\n' \
  "$(_a 5)" "stray:old-slug" "$_r" >> "$LOCAL_CONFIG/notifications"
_check "stray: its session the ctx, no unit; piped its id, no ref" \
  'test "$(_col 8 class:stray)" = "stray:old-slug " \
    && test "$(_col 9 class:stray)" = "- " \
    && test "$(notif-ls class:stray | cut -f1)" = "" \
    && test "$(notif-ls class:stray | cut -f2)" = "$(_col 17 class:stray \
      | tr -d " ")" \
    && _same class:stray && _same \
    && test -z "$(notif-ls class:stray | wt-ls --offline --tsv)" \
    && test "$(_col 18 class:stray)" = "watch "'

# A product's watcher reply, its source by a private rule; s: picks it
# as source, not state.
printf '%s\t%s\tPeople replied in Paper thread T\thi\t%s\t\t\tstray\t\t%s\n' \
  "$(_a 4)" "stray:p-1" "$_r" "stray:paper:t1" >> "$LOCAL_CONFIG/notifications"
_check "source: s:p is the rule's source; piped, nlc s:p | nls = nls s:p" \
  'test "$(_col 13 s:p)" = "People replied in Paper thread T " \
    && test "$(_col 13 s:p)" = "$(_col 13 source:paper)" \
    && _same s:p && _same s:sl && _same -s:p'

# An env row whose message is a long command: wrapped on a terminal,
# $HOME as ~; one line in a pipe.
_m="until you run: dev trust $HOME/projects/far/away/x"
printf '%s\tenvy\tTrust\t%s\t/\t\t\tenv\t\n' "$(_a 1)" "$_m" >> "$LOCAL_CONFIG/notifications"
_tty() { python3 -c 'import os, pty, sys
pid, fd = pty.fork()
if not pid:
    os.execvp(sys.argv[1], sys.argv[1:])
out = b""
while True:
    try:
        b = os.read(fd, 65536)
    except OSError:
        break
    if not b:
        break
    out += b
sys.stdout.write(out.decode().replace("\r", ""))' "$@"; }
COLUMNS=50 _tty notif-ls env > "$_t/tty"
_check "tty: a long message wraps under the title, ~ for \$HOME" \
  'test "$(sed 1d "$_t/tty" | grep -c "^ \{24\}[^ ]")" -eq 2 \
    && grep -q "^  0m  env      envy     Trust — until you run: dev$" \
      "$_t/tty" \
    && grep -qx " \{24\}~/projects/far/away/x" "$_t/tty" \
    && ! grep -q "$HOME" "$_t/tty" \
    && test -z "$(LC_ALL=en_US.UTF-8 gawk "length > 50" "$_t/tty")"'
_check "pipe: --view one line per row, cut at the width" \
  'test "$(COLUMNS=50 notif-ls --view env | grep -c "envy")" -eq 1'


echo "$_pass passed, $_fail failed"
test "$_fail" -eq 0
