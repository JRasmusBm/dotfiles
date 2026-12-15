#!/bin/sh
#
# tests/nld.sh — bin/nld (notif do) with the real notify,
# notif and notif-ls on a temp $LOCAL_CONFIG, and fakes that log what
# they get: `wt`, `wt-tell`, `lin`, the toast, and Linear's GraphQL
# (PRIO_LINEAR_CMD; team ABC exists, no other). Nothing real is
# touched or posted.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_t="$(mktemp -d /tmp/nld.XXXX)"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
unset TMUX TMUX_PANE STRAY_TEAM WT_PROMPT_EXTRA
mkdir -p "$_t/bin" "$_t/cfg" "$_t/home/.config" "$_t/s"
export PATH="$_t/bin:$_root/bin:$PATH" LOG="$_t/log" HOME="$_t/home" \
  LOCAL_CONFIG="$_t/cfg" TMUX_TMPDIR="$_t/s" T="$_t" \
  PRIO_LINEAR_CMD="$_t/bin/linear" NLD_FG=1
git init -q -b main "$_t/r"
git -C "$_t/r" -c user.name=t -c user.email=t@t commit -q --allow-empty -m i

for c in hs osascript afplay focus-log; do
  printf '#!/bin/sh\nexit 1\n' > "$_t/bin/$c"
done
cat > "$_t/bin/wt" <<'X'
#!/bin/sh
echo "wt $* @$(basename "$PWD") extra=${WT_PROMPT_EXTRA:-}" >> "$LOG"
case "$1" in
  resume) mkdir -p "$PWD/.worktrees/$2" ;;
  feat)
    test -z "${WT_PARTIAL:-}" && exit 0
    id="$(printf '%s' "$2" | sed -E 's#.*/issue/([^/]+).*#\1#' \
      | tr '[:upper:]' '[:lower:]')"
    git worktree add -q -b "feat/jrb/$id-x" "$PWD/.worktrees/$id-x"
    exit 1 ;;
esac
X
cat > "$_t/bin/wt-tell" <<'X'
#!/bin/sh
printf 'tell %s %s %s\n' "$(basename "$1")" "$2" "$CLAUDE_MSG_FROM" >> "$LOG"
printf '%s\n' "$4" > "$T/told.$(basename "$1")"
test -z "${TELL_ERR:-}" || echo "$TELL_ERR" >&2
test -z "${ON_TELL:-}" || sh -c "$ON_TELL"
X
cat > "$_t/bin/lin" <<'X'
#!/bin/sh
echo "lin $*" >> "$LOG"
X
cat > "$_t/bin/linear" <<'X'
#!/bin/sh
q="$(cat)"
printf '%s\n' "$q" >> "$T/gql"
case "$q" in
  *teams*ABC*) echo '{"data":{"teams":{"nodes":[{"id":"t1"}]},
    "viewer":{"id":"me"}}}' ;;
  *teams*) echo '{"data":{"teams":{"nodes":[]},"viewer":{"id":"me"}}}' ;;
  *issueCreate*)
    n=$(($(grep -c issueCreate "$T/gql") + 7))
    printf '{"data":{"issueCreate":{"issue":{"id":"i%s","identifier":"ABC-%s",
      "url":"https://linear.app/w/issue/ABC-%s/x"}}}}\n' "$n" "$n" "$n" ;;
  *issueRelationCreate*)
    echo '{"data":{"issueRelationCreate":{"success":true}}}' ;;
esac
X
chmod +x "$_t/bin/"*

_pass=0 _fail=0
_check() {
  if eval "$2"; then _pass=$((_pass + 1)); echo "ok   $1"
  else _fail=$((_fail + 1)); echo "FAIL $1"; fi
}
_add() { printf '%s' "$1" | nld add; }
_inbox="$LOCAL_CONFIG/notifications"

_add '{"ref":"slack:C1:1.5","title":"Slack: Ann in #ops",
"text":"Still\nbroken on mobile","url":"https://x/p1","who":"Ann",
"ticket":"ABC-3",
"slug":"abc-3-fix","repo":"'"$_t/r"'","thread":[{"who":"me",
"text":"Fixed it"}]}'
_check "add: one stray row, class, ref, ctx naming the old slug" \
  'test "$(wc -l < "$_inbox")" -eq 1 \
    && test "$(cut -f2,8,10 "$_inbox")" \
      = "stray:abc-3-fix	stray	stray:slack:C1:1.5" \
    && grep -q "Still · broken on mobile https://x/p1 (was ABC-3)" "$_inbox"'
_add '{"ref":"slack:C1:1.5","title":"Slack: Ann in #ops","text":"Any news?",
"who":"Ann"}'
_check "add again: replies kept, the row replaced, not stacked" \
  'test "$(grep -c "	stray	" "$_inbox")" -eq 1 \
    && grep -q "Any news?" "$_inbox" \
    && test "$(jq -c "[.replies[].text]" \
      "$LOCAL_CONFIG/strays/slack_C1_1.5.json")" \
      = "[\"Still\\nbroken on mobile\",\"Any news?\"]" \
    && test "$(jq -r .slug "$LOCAL_CONFIG/strays/slack_C1_1.5.json")" \
      = abc-3-fix'
_check "add: a payload missing text is refused" \
  '! _add "{\"ref\":\"x\",\"title\":\"t\"}" 2>/dev/null'

_add '{"ref":"watch:w1","title":"Watch: Bo","text":"Can we add CSV?",
"who":"Bo","ticket":"ABC-4","repo":"'"$_t/r"'"}'
_add '{"ref":"watch:w2","title":"Watch: Cy","text":"Hello","who":"Cy"}'
_check "nls class:stray: its rows, session the ctx; nlc counts them" \
  'test "$(notif-ls pending class:stray --tsv | wc -l)" -eq 3 \
    && notif-ls --view class:stray | grep -q "slack    stray:abc-3-fix" \
    && notif-ls --wc --tsv --by class | grep -qx "pending	class	stray	3"'
_check "add: the row's source its ref's first segment, stored" \
  'test "$(notif-ls --tsv pending class:stray | cut -f18 | sort \
      | tr "\n" " ")" = "slack watch watch " \
    && test "$(grep "	stray	" "$_inbox" | cut -f11 | sort -u \
      | tr "\n" " ")" = "slack watch "'
_check "nls piped: a stray row's id, no unit ref" \
  'test "$(notif-ls pending class:stray | wc -l | tr -d " ")" = 3 \
    && test -z "$(notif-ls class:stray | cut -f1 | tr -d "\n")"'
_check "ls: ref and a one-line summary each" \
  'test "$(nld ls | wc -l)" -eq 3 \
    && nld ls | grep -q \
      "^stray:slack:C1:1.5	Ann: Any news?  \[was ABC-3\] (2 replies)$"'
_check "show: replies and thread" \
  'nld show stray:slack:C1:1.5 | grep -q "^  me: Fixed it$"'

: > "$LOG"
nld tasks -n stray:watch:w1 > "$_t/out" 2>&1
_check "tasks -n: says what it would do, does nothing" \
  'grep -q "^would create a ABC ticket .Bo: Can we add CSV?." "$_t/out" \
    && test ! -s "$LOG" && test ! -e "$_t/gql"'

echo stray:watch:w1 | nld tasks > "$_t/out" 2>&1
_check "tasks: ticket in the old team, related, wt feat in repo, dropped" \
  'grep -q "teamId.*t1.*assigneeId.*me.*Bo: Can we add CSV?" "$_t/gql" \
    && grep -q "Follows ABC-4" "$_t/gql" \
    && grep -q "issueRelationCreate.*\"a\": \"i8\", \"b\": \"ABC-4\"" \
      "$_t/gql" \
    && grep -qx "wt feat https://linear.app/w/issue/ABC-8/x @r extra=" "$LOG" \
    && grep -qx "lin state In Progress ABC-8" "$LOG" \
    && test ! -e "$LOCAL_CONFIG/strays/watch_w1.json" \
    && ! grep -q "stray:watch:w1" "$_inbox"'

nld tasks stray:watch:w2 > "$_t/out" 2>&1
_rc=$?
_check "tasks: no old ticket, no STRAY_TEAM: its error, exit 1, kept" \
  'test "$_rc" -eq 1 && grep -q "stray:watch:w2: no team" "$_t/out" \
    && test -e "$LOCAL_CONFIG/strays/watch_w2.json"'
STRAY_TEAM=ZZZ nld tasks stray:watch:w2 > "$_t/out" 2>&1
_check "tasks: a team Linear doesn't know is that stray's error" \
  'grep -q "no Linear team ZZZ" "$_t/out"'

: > "$LOG"
nld resume -n stray:slack:C1:1.5 > "$_t/out" 2>&1
_check "resume -n: would resume and tell, changes nothing" \
  'grep -q "^would wt resume abc-3-fix in " "$_t/out" \
    && test ! -s "$LOG"'
printf 'stray:slack:C1:1.5\tAnn\nstray:nope\n' | nld resume \
  > "$_t/out" 2>&1
_rc=$?
_check "resume: wt resume, told the latest reply, dropped; bad ref exit 1" \
  'test "$_rc" -eq 1 && grep -q "stray:nope: no such stray" "$_t/out" \
    && grep -qx "wt resume abc-3-fix @r extra=" "$LOG" \
    && grep -q "^tell abc-3-fix nld:.*:slack:C1:1.5 nld (jrb)$" \
      "$LOG" \
    && grep -q "^Ann: Still$" "$_t/told.abc-3-fix" \
    && grep -q "^Ann: Any news?$" "$_t/told.abc-3-fix" \
    && grep -q "^- me: Fixed it$" "$_t/told.abc-3-fix" \
    && test ! -e "$LOCAL_CONFIG/strays/slack_C1_1.5.json"'
nld resume stray:watch:w2 > "$_t/out" 2>&1
_check "resume: no old worktree is its error" \
  'grep -q "no old worktree" "$_t/out"'

notif-ls pending class:stray | nld clear > "$_t/out" 2>&1
_check "clear, piped from nls: row and payload gone" \
  'test ! -e "$LOCAL_CONFIG/strays/watch_w2.json" \
    && ! grep -q "	stray	" "$_inbox" && test -z "$(nld ls)"'
_check "wd no longer lists it" '! wd | grep -q "^  stray "'

NOTIFY_CLASS=check NOTIFY_REF=chk:r1 notify "FYI" "read me" 2>/dev/null
NOTIFY_CLASS=check NOTIFY_REF=chk:r2 notify "FYI 2" "and me" 2>/dev/null
notify "plain" "no ref" 2>/dev/null
notif-ls class:check | nld resume > "$_t/out" 2>&1
_rc=$?
_check "resume on piped non-stray rows: skipped, kept" \
  'test "$_rc" -eq 0 && test ! -s "$_t/out" \
    && test "$(grep -c "	check	" "$_inbox")" -eq 2'
STRAY_TEAM=ABC nld tasks -n chk:r1 > "$_t/out" 2>&1
_check "tasks -n on a non-stray ref: its row's ticket" \
  'grep -q "^would create a ABC ticket .FYI: read me., then" "$_t/out" \
    && grep -q "; clear FYI — read me$" "$_t/out"'
nld tasks chk:none > "$_t/out" 2>&1
_rc=$?
_check "tasks on a ref no row or stray has: its stderr line, exit 1" \
  'test "$_rc" -eq 1 \
    && grep -q "^nld: chk:none: no such stray or pending row" "$_t/out"'
nld clear -n chk:r1 > "$_t/out" 2>&1
_check "clear -n on a ref: says so, keeps it" \
  'grep -qx "would clear chk:r1" "$_t/out" \
    && test "$(grep -c "	check	" "$_inbox")" -eq 2'
notif-ls class:check "age:<1h" | head -1 | nld clear -n > "$_t/out" 2>&1
_check "clear -n piped: names the row, keeps it" \
  'test "$(wc -l < "$_t/out" | tr -d " ")" = 1 \
    && grep -q "^would clear FYI" "$_t/out" \
    && test "$(grep -c "	check	" "$_inbox")" -eq 2'
notif-ls class:check unset | nld clear > "$_t/out" 2>&1
_check "clear piped: exactly those rows, any class, ref or none" \
  '! grep -q "	check	" "$_inbox" && ! grep -q "	plain	" "$_inbox" \
    && test "$(notif-ls --tsv recent class:check | wc -l | tr -d " ")" = 2'
nld clear stray:watch:w2 > "$_t/out" 2>&1

mkdir -p "$_t/nobin"
printf '#!/bin/sh\nexit 1\n' > "$_t/nobin/notify"
chmod +x "$_t/nobin/notify"
_add '{"ref":"watch:w3","title":"Watch: Di","text":"One","who":"Di",
"ticket":"ABC-5","slug":"abc-5-y","repo":"'"$_t/r"'"}'
_j="$LOCAL_CONFIG/strays/watch_w3.json"
(PATH="$_t/nobin:$PATH"; _add '{"ref":"watch:w3","title":"Watch: Di",
"text":"Two","who":"Di"}' ) 2> "$_t/out"
_rc=$?
_check "add, notify failing: exit 1, payload and old row as they were" \
  'test "$_rc" -eq 1 && grep -q "notify failed" "$_t/out" \
    && test "$(jq -c "[.replies[].text]" "$_j")" = "[\"One\"]" \
    && test "$(grep -c "stray:watch:w3" "$_inbox")" -eq 1'
(PATH="$_t/nobin:$PATH"; _add '{"ref":"watch:w4","title":"t","text":"x"}' \
  2>/dev/null)
_check "add a new one, notify failing: no payload left" \
  'test ! -e "$LOCAL_CONFIG/strays/watch_w4.json"'
ON_TELL="printf %s '{\"ref\":\"watch:w3\",\"title\":\"Watch: Di\",
\"text\":\"Three\",\"who\":\"Di\"}' | nld add" \
  nld resume stray:watch:w3 > "$_t/out" 2>&1
_check "resume: a reply landing meanwhile keeps the stray and its row" \
  'grep -q "stray:watch:w3: 1 new reply since, kept" "$_t/out" \
    && test "$(jq -c "[.replies[].text]" "$_j")" = "[\"One\",\"Three\"]" \
    && test "$(grep -c "stray:watch:w3" "$_inbox")" -eq 1'
ls "$LOCAL_CONFIG/strays" > "$_t/out"
_check "no temp or lock files left in the payload dir" \
  '! grep -qv "\.json$" "$_t/out"'
nld clear stray:watch:w3 2>/dev/null

_add '{"ref":"watch:w5","title":"Watch: Ed","text":"Retry me","who":"Ed",
"ticket":"XYZ-1","repo":"'"$_t/r"'"}'
: > "$LOG"
WT_PARTIAL=1 STRAY_TEAM=ABC nld tasks stray:watch:w5 > "$_t/out" 2>&1
_rc=$?
_check "tasks: old team unknown, STRAY_TEAM's; wt feat half done: kept" \
  'test "$_rc" -eq 1 && grep -q "wt feat failed" "$_t/out" \
    && grep -q "teams.*XYZ" "$_t/gql" && grep -q "teamId.*t1.*Retry me" \
      "$_t/gql" \
    && test "$(jq -r .started.repo \
      "$LOCAL_CONFIG/strays/watch_w5.json")" = "$(cd "$_t/r" && pwd -P)"'
_n="$(jq -r .issue_id "$LOCAL_CONFIG/strays/watch_w5.json")"
: > "$LOG"
STRAY_TEAM=ABC nld tasks stray:watch:w5 > "$_t/out" 2>&1
_check "tasks retry: worktree there, no second wt feat or ticket; dropped" \
  '! grep -q "^wt feat" "$LOG" && grep -qx "lin state In Progress $_n" "$LOG" \
    && test "$(grep -c "issueCreate" "$_t/gql")" -eq 2 \
    && test ! -e "$LOCAL_CONFIG/strays/watch_w5.json"'

(cd "$_t/r" && NOTIFY_CLASS=fail notify "CI red" "build https://ci/1" \
  && NOTIFY_CLASS=fail notify "Lint red" "eslint") 2>/dev/null
: > "$LOG"
_n0="$(grep -c issueCreate "$_t/gql")"
notif-ls class:fail | STRAY_TEAM=ABC nld task > "$_t/out" 2>&1
_check "task: one ticket for all rows, both texts and the link; started" \
  'test "$(grep -c issueCreate "$_t/gql")" -eq $((_n0 + 1)) \
    && tail -1 "$_t/gql" | grep -q "title.*Lint red: eslint" \
    && tail -1 "$_t/gql" | grep -q "title.*CI red: build" \
    && tail -1 "$_t/gql" | grep -q "\*\*CI red\*\* (\[link\](https://ci/1))" \
    && test "$(grep -c "^wt feat" "$LOG")" -eq 1 \
    && grep -q "^wt feat .* @r " "$LOG" \
    && grep -q "^lin state In Progress ABC-" "$LOG" \
    && ! grep -q "	fail	" "$_inbox"'
(cd "$_t/r" && NOTIFY_CLASS=fail notify "Bg" "detach me") 2>/dev/null
: > "$LOG"
_s0="$(date +%s)"
notif-ls class:fail | NLD_FG= STRAY_TEAM=ABC nld task > "$_t/out" 2>&1
_s1="$(date +%s)"
for _i in $(seq 50); do grep -q "nld task" \
  "$LOCAL_CONFIG/notifications.recent" 2>/dev/null && break; sleep 0.1; done
_check "task: says it started, the rest in the background; notify tells" \
  'test $((_s1 - _s0)) -le 1 \
    && grep -q "^starting 1 ticket in the background" "$_t/out" \
    && grep -q "nld task: ok in .*started ABC-[0-9]* in r" \
      "$LOCAL_CONFIG/nld.log" \
    && grep -q "^lin state In Progress ABC-" "$LOG" \
    && ! grep -q "	fail	" "$_inbox" \
    && grep -q "nld task.*started ABC-" "$LOCAL_CONFIG/notifications.recent"'
NOTIFY_CLASS=check NOTIFY_REF=chk:bg notify "Yo" "y" 2>/dev/null
NLD_FG= STRAY_TEAM=QQQ nld tasks chk:bg > "$_t/out" 2>&1
for _i in $(seq 50); do grep -q "nld tasks failed" "$_inbox" && break
  sleep 0.1; done
_check "tasks in the background failing: a fail row with its error, kept" \
  'grep -q "nld tasks failed.*no Linear team QQQ" "$_inbox" \
    && grep -q "	check	.*chk:bg" "$_inbox"'
notif-ls pending fail check | nld clear 2>/dev/null
(cd "$_t/r" && NOTIFY_CLASS=fail notify "A" "one" \
  && NOTIFY_CLASS=fail notify "B" "two") 2>/dev/null
notif-ls class:fail | STRAY_TEAM=ABC nld tasks -n > "$_t/out" 2>&1
_check "tasks -n: a ticket per row" \
  'test "$(grep -c "^would create a ABC ticket" "$_t/out")" -eq 2'

notif-ls class:fail > "$_t/piped"
FZF_DEFAULT_OPTS="--exact --filter=one" nld sel < "$_t/piped" \
  > "$_t/out" 2>&1
_check "sel, no verb: the picked row, as nls pipes it" \
  'test "$(cat "$_t/out")" = "$(grep "$(notif-ls --tsv class:fail \
      | awk -F"\t" "\$14 == \"one\" { print \$17 }")" "$_t/piped")"'
FZF_DEFAULT_OPTS=--filter=other nld sel clear -n < "$_t/piped" \
  > "$_t/out" 2>&1
_check "sel VERB: nld VERB gets the picks" \
  'test "$(grep -c "^would clear [AB] — " "$_t/out")" -eq 2'
FZF_DEFAULT_OPTS=--filter=zzz nld sel clear < "$_t/piped" > "$_t/out" 2>&1
_check "sel, nothing picked: exit 130, nothing runs" \
  'test $? -eq 130 && test "$(grep -c "	fail	" "$_inbox")" -eq 2'
FZF_DEFAULT_OPTS=--filter=two nld sel < /dev/null > "$_t/out" 2>&1
_check "sel, none piped: every pending row" \
  'test "$(wc -l < "$_t/out" | tr -d " ")" -eq 1'

cat > "$_t/bin/notif" <<X
#!/bin/sh
test "\$1" = go || exec "$_root/bin/notif" "\$@"
echo "notif \$*" >> "\$LOG"
X
chmod +x "$_t/bin/notif"
(cd "$_t/r" && TMUX_PANE=%7 NOTIFY_CLASS=step notify "P1" "x" \
  && TMUX_PANE=%8 NOTIFY_CLASS=step notify "P2" "y") 2>/dev/null
: > "$LOG"
notif-ls pending fail step | nld open > "$_t/out" 2>&1
_check "open: each link-only row, the last placed one only; rows stay" \
  'test "$(grep -c "^notif go  " "$LOG")" -eq 2 \
    && test "$(grep -c "^notif go %" "$LOG")" -eq 1 \
    && grep -q "2 rows with a place, jumping to the last only" "$_t/out" \
    && test "$(grep -c "	step	" "$_inbox")" -eq 2'
rm "$_t/bin/notif"

_add '{"ref":"watch:w6","title":"t","text":"Bot: Bot says hi","who":"Bot"}'
_add '{"ref":"watch:w7","title":"t","text":"anon"}'
_check "ls: no who prefix twice, none when who is unknown" \
  'nld ls | grep -q "^stray:watch:w6	Bot: Bot says hi$" \
    && nld ls | grep -q "^stray:watch:w7	anon$"'

git -C "$_t/r" worktree add -q -b feat/abc-99-thread-head \
  "$_t/r/.worktrees/abc-99-thread-head"
printf '%s\n' "$_t/r" > "$HOME/.config/wt-sync-repos"
_pend() { notif-ls --tsv pending class:check | wc -l | tr -d " "; }
NOTIFY_CLASS=check notify "Deploy" "broke https://ci/9" 2>/dev/null
NOTIFY_CLASS=check notify "Ask" "why?" 2>/dev/null
: > "$LOG"
notif-ls pending class:check | nld forward -n thr-head > "$_t/out" 2>&1
_check "forward -n: would tell the target each row, changes nothing" \
  'test "$(grep -c "^would tell abc-99-thread-head (nld:fwd:n1:" \
      "$_t/out")" -eq 2 && grep -q "^Deploy: broke https://ci/9" "$_t/out" \
    && test ! -s "$LOG" && test "$(_pend)" -eq 2'
notif-ls pending class:check | TELL_ERR="not sent: used" nld forward abc-99 \
  > "$_t/out" 2>&1
_rc=$?
_check "forward, wt-tell not sent: exit 1, rows kept" \
  'test "$_rc" -eq 1 && grep -q "not told abc-99-thread-head" "$_t/out" \
    && test "$(_pend)" -eq 2'
: > "$LOG"
notif-ls pending class:check | nld forward ABC-99 > "$_t/out" 2>&1
_check "forward by ticket: a tell per row, its key and text; cleared" \
  'test "$(grep -c "^tell abc-99-thread-head nld:fwd:n1:.* nld forward" \
      "$LOG")" -eq 2 && grep -q "^Ask: why?$" "$_t/told.abc-99-thread-head" \
    && test "$(_pend)" -eq 0'
_add '{"ref":"watch:f1","title":"Watch: Fy","text":"Ping","who":"Fy",
"ticket":"ABC-99","thread":[{"who":"me","text":"Hi"}]}'
: > "$LOG"
(cd "$_t/r/.worktrees/abc-99-thread-head" && nld forward . stray:watch:f1) \
  > "$_t/out" 2>&1
_check "forward . a stray: its replies and thread, key by count; dropped" \
  'grep -q "^tell abc-99-thread-head nld:fwd:stray:watch:f1:1 " "$LOG" \
    && grep -q "about ABC-99" "$_t/told.abc-99-thread-head" \
    && grep -q "^- me: Hi$" "$_t/told.abc-99-thread-head" \
    && test ! -e "$LOCAL_CONFIG/strays/watch_f1.json"'
NOTIFY_CLASS=check notify "Late" "x" 2>/dev/null
notif-ls pending class:check | nld forward nope > "$_t/out" 2>&1
_rc=$?
_check "forward to no worktree: its candidates, exit 1, row kept" \
  'test "$_rc" -eq 1 && grep -q "matches no worktree" "$_t/out" \
    && grep -q "^  abc-99-thread-head$" "$_t/out" \
    && test "$(_pend)" -eq 1'

echo "$_pass passed, $_fail failed"
test "$_fail" -eq 0
