#!/bin/sh
#
# tests/wd-stray.sh — bin/wd-stray (`wd stray`) with the real notify,
# notif and notif-ls on a temp $LOCAL_CONFIG, and fakes that log what
# they get: `wt`, `wt-tell`, `lin`, the toast, and Linear's GraphQL
# (PRIO_LINEAR_CMD; team ABC exists, no other). Nothing real is
# touched or posted.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_t="$(mktemp -d /tmp/wdstray.XXXX)"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
unset TMUX TMUX_PANE STRAY_TEAM WT_PROMPT_EXTRA
mkdir -p "$_t/bin" "$_t/cfg" "$_t/home/.config" "$_t/s"
export PATH="$_t/bin:$_root/bin:$PATH" LOG="$_t/log" HOME="$_t/home" \
  LOCAL_CONFIG="$_t/cfg" TMUX_TMPDIR="$_t/s" T="$_t" \
  PRIO_LINEAR_CMD="$_t/bin/linear"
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
_add() { printf '%s' "$1" | wd stray add; }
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
    && notif-ls --view class:stray | grep -q "stray    stray:abc-3-fix" \
    && notif-ls --wc --tsv | grep -qx "pending	class	stray	3"'
_check "nls piped: a stray row pipes its stray ref" \
  'notif-ls class:stray | grep -qx "stray:watch:w1"'
_check "ls: ref and a one-line summary each" \
  'test "$(wd stray ls | wc -l)" -eq 3 \
    && wd stray ls | grep -q \
      "^stray:slack:C1:1.5	Ann: Any news?  \[was ABC-3\] (2 replies)$"'
_check "show: replies and thread" \
  'wd stray show stray:slack:C1:1.5 | grep -q "^  me: Fixed it$"'

: > "$LOG"
wd stray new -n stray:watch:w1 > "$_t/out" 2>&1
_check "new -n: says what it would do, does nothing" \
  'grep -q "^would create a ABC ticket .Bo: Can we add CSV?." "$_t/out" \
    && test ! -s "$LOG" && test ! -e "$_t/gql"'

echo stray:watch:w1 | wd stray new > "$_t/out" 2>&1
_check "new: ticket in the old team, related, wt feat in repo, dropped" \
  'grep -q "teamId.*t1.*assigneeId.*me.*Bo: Can we add CSV?" "$_t/gql" \
    && grep -q "Follows ABC-4" "$_t/gql" \
    && grep -q "issueRelationCreate.*\"a\": \"i8\", \"b\": \"ABC-4\"" \
      "$_t/gql" \
    && grep -qx "wt feat https://linear.app/w/issue/ABC-8/x @r extra=" "$LOG" \
    && grep -qx "lin state In Progress ABC-8" "$LOG" \
    && test ! -e "$LOCAL_CONFIG/strays/watch_w1.json" \
    && ! grep -q "stray:watch:w1" "$_inbox"'

wd stray new stray:watch:w2 > "$_t/out" 2>&1
_rc=$?
_check "new: no old ticket, no STRAY_TEAM: its error, exit 1, kept" \
  'test "$_rc" -eq 1 && grep -q "stray:watch:w2: no team" "$_t/out" \
    && test -e "$LOCAL_CONFIG/strays/watch_w2.json"'
STRAY_TEAM=ZZZ wd stray new stray:watch:w2 > "$_t/out" 2>&1
_check "new: a team Linear doesn't know is that stray's error" \
  'grep -q "no Linear team ZZZ" "$_t/out"'

: > "$LOG"
wd stray resume -n stray:slack:C1:1.5 > "$_t/out" 2>&1
_check "resume -n: would resume and tell, changes nothing" \
  'grep -q "^would wt resume abc-3-fix in " "$_t/out" \
    && test ! -s "$LOG"'
printf 'stray:slack:C1:1.5\tAnn\nstray:nope\n' | wd stray resume \
  > "$_t/out" 2>&1
_rc=$?
_check "resume: wt resume, told the latest reply, dropped; bad ref exit 1" \
  'test "$_rc" -eq 1 && grep -q "stray:nope: no such stray" "$_t/out" \
    && grep -qx "wt resume abc-3-fix @r extra=" "$LOG" \
    && grep -q "^tell abc-3-fix wd-stray:.*:slack:C1:1.5 wd stray (jrb)$" \
      "$LOG" \
    && grep -q "^Ann: Still$" "$_t/told.abc-3-fix" \
    && grep -q "^Ann: Any news?$" "$_t/told.abc-3-fix" \
    && grep -q "^- me: Fixed it$" "$_t/told.abc-3-fix" \
    && test ! -e "$LOCAL_CONFIG/strays/slack_C1_1.5.json"'
wd stray resume stray:watch:w2 > "$_t/out" 2>&1
_check "resume: no old worktree is its error" \
  'grep -q "no old worktree" "$_t/out"'

wd stray drop stray:watch:w2 > "$_t/out" 2>&1
_check "drop: row and payload gone" \
  'test ! -e "$LOCAL_CONFIG/strays/watch_w2.json" \
    && ! grep -q "	stray	" "$_inbox" && test -z "$(wd stray ls)"'
_check "wd lists it" 'wd | grep -q "^  stray "'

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
\"text\":\"Three\",\"who\":\"Di\"}' | wd stray add" \
  wd stray resume stray:watch:w3 > "$_t/out" 2>&1
_check "resume: a reply landing meanwhile keeps the stray and its row" \
  'grep -q "stray:watch:w3: 1 new reply since, kept" "$_t/out" \
    && test "$(jq -c "[.replies[].text]" "$_j")" = "[\"One\",\"Three\"]" \
    && test "$(grep -c "stray:watch:w3" "$_inbox")" -eq 1'
ls "$LOCAL_CONFIG/strays" > "$_t/out"
_check "no temp or lock files left in the payload dir" \
  '! grep -qv "\.json$" "$_t/out"'
wd stray drop stray:watch:w3 2>/dev/null

_add '{"ref":"watch:w5","title":"Watch: Ed","text":"Retry me","who":"Ed",
"ticket":"XYZ-1","repo":"'"$_t/r"'"}'
: > "$LOG"
WT_PARTIAL=1 STRAY_TEAM=ABC wd stray new stray:watch:w5 > "$_t/out" 2>&1
_rc=$?
_check "new: old team unknown, STRAY_TEAM's; wt feat half done: kept" \
  'test "$_rc" -eq 1 && grep -q "wt feat failed" "$_t/out" \
    && grep -q "teams.*XYZ" "$_t/gql" && grep -q "teamId.*t1.*Retry me" \
      "$_t/gql" \
    && test "$(jq -r .started.repo \
      "$LOCAL_CONFIG/strays/watch_w5.json")" = "$(cd "$_t/r" && pwd -P)"'
_n="$(jq -r .issue_id "$LOCAL_CONFIG/strays/watch_w5.json")"
: > "$LOG"
STRAY_TEAM=ABC wd stray new stray:watch:w5 > "$_t/out" 2>&1
_check "new retry: worktree there, no second wt feat or ticket; dropped" \
  '! grep -q "^wt feat" "$LOG" && grep -qx "lin state In Progress $_n" "$LOG" \
    && test "$(grep -c "issueCreate" "$_t/gql")" -eq 2 \
    && test ! -e "$LOCAL_CONFIG/strays/watch_w5.json"'

echo "$_pass passed, $_fail failed"
test "$_fail" -eq 0
