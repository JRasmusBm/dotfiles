#!/bin/sh
#
# tests/wd-tm.sh — bin/wd-tm (wd tm / tmgroup / tmsend) and
# bin/wd-reply against a fake `wt` (units exp-1..4 in repo r), fake
# `wt-tell`, `slack-post` and `notif` that log what they get, and a
# temp $LOCAL_CONFIG. Nothing is posted.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_t="$(mktemp -d /tmp/wdtm.XXXX)"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
mkdir -p "$_t/bin" "$_t/cfg/announce" "$_t/home/.config" "$_t/r"
export PATH="$_t/bin:$_root/bin:$PATH" LOG="$_t/log" HOME="$_t/home" \
  LOCAL_CONFIG="$_t/cfg" EDITOR=true T="$_t"
git init -q -b main "$_t/r"
for _n in exp-1-a exp-2-b exp-3-c exp-4-d; do
  mkdir -p "$_t/r/.worktrees/$_n"
done
printf 't1\tThreads\t\n' > "$LOCAL_CONFIG/topics"
printf 'fix/exp-1-a\tt1\n' > "$LOCAL_CONFIG/topics.members"
: > "$LOCAL_CONFIG/topics.tickets"

cat > "$_t/bin/wt" <<'X'
#!/bin/sh
echo "wt $* @$(basename "$PWD")" >> "$LOG"
row() {
  _b='TO ANNOUNCE'
  ! grep -qx "$1" "$T/moved" 2>/dev/null || _b='IN PROGRESS'
  _l='In Progress'
  ! grep -qx "$1" "$T/done" 2>/dev/null || _l=Done
  printf '%s\tidle\t%s\tr\tfix/%s\t-\t-\t%s\t-\t-\t-\t%s\t-\t-\t-\t-\t%s\n' \
    "$1" "${1#wt1:r/}" "${1#wt1:r/}" "$_b" "$T/r/.worktrees/${1#wt1:r/}" "$_l"
}
case "$1 $2" in
  "ls --refs")
    case "$*" in *topic:threads*) echo wt1:r/exp-1-a ;; *) exit 1 ;; esac ;;
  "ref --keyed")
    shift 2
    for r in "$@"; do
      test -d "$T/r/.worktrees/${r#wt1:r/}" && row "$r" \
        || echo "wt ref: $r: no such unit" >&2
    done ;;
  "ref --field")
    r="$4"
    test -d "$T/r/.worktrees/${r#wt1:r/}" || exit 1
    case "$3" in
      path) echo "$T/r/.worktrees/${r#wt1:r/}" ;;
      linear) grep -qx "$r" "$T/done" 2>/dev/null && echo Done \
        || echo "In Progress" ;;
    esac ;;
  "done "*) echo "wt1:r/$(basename "$PWD")" >> "$T/moved" ;;
  "resume "*) mkdir -p "$T/r/.worktrees/$2" ;;
esac
X
cat > "$_t/bin/wt-tell" <<'X'
#!/bin/sh
sleep "${TELL_SLEEP:-0}"
printf 'tell %s %s %s quiet-send=%s\n' "$(basename "$1")" "$2" \
  "$CLAUDE_MSG_FROM" "${WT_QUIET_SEND:-}" >> "$LOG"
printf '%s\n' "$4" > "$T/told.$(basename "$1")"
X
cat > "$_t/bin/slack-post" <<'X'
#!/bin/sh
printf 'post %s|%s|%s|%s\n' "$1" "$2" "$3" "$4" >> "$LOG"
case "$5" in *FAIL*) echo "slack-post: channel_not_found" >&2; exit 1 ;;
esac
echo "https://x.slack.com/archives/C1/p$(wc -l < "$LOG" | tr -d ' ')"
X
cat > "$_t/bin/notif" <<'X'
#!/bin/sh
echo "notif $*" >> "$LOG"
test "$1" = ls && cat "$T/rows" 2>/dev/null
exit 0
X
chmod +x "$_t/bin/"*

_pass=0 _fail=0
_check() {
  if eval "$2"; then _pass=$((_pass + 1)); echo "ok   $1"
  else _fail=$((_fail + 1)); echo "FAIL $1"; fi
}

_a="$LOCAL_CONFIG/announce"
_d="$_a/docs"
cat > "$_a/exp-1-a.md" <<'X'
to: #ship
to: #threads https://x.slack.com/archives/C9/p1700000000000100
line: Threads mute per channel ([EXP-1](https://l/EXP-1))
---
Threads: mute a channel's replies. See [EXP-1](https://l/EXP-1) & <@U1>.
X
cat > "$_a/exp-2-b.md" <<'X'
to: #ship
line: Faster exports
---
Exports are 3x faster.
X
echo 'no post: internal refactor' > "$_a/exp-3-c.md"
_refs="wt1:r/exp-1-a wt1:r/exp-2-b wt1:r/exp-3-c wt1:r/exp-4-d"

_told() { for _i in $(seq 50); do
  test -s "$_t/told.$1" && return 0; sleep 0.1; done; return 1; }
_t0="$(date +%s)"
TELL_SLEEP=3 wd-tm week $_refs >/dev/null 2>"$_t/err" </dev/null
_check "tm: opens without waiting on the ask" \
  'test $(($(date +%s) - _t0)) -lt 3 && test -f "$_d/week.md" \
    && grep -q "asking in the background.*: exp-4$" "$_t/err"'
_told exp-4-d
_check "tm: one block per ship per place, its full post" \
  'test "$(grep -c "^--- to:" "$_d/week.md")" = 3 \
    && grep -qx -- "--- to: #ship  thread: -" "$_d/week.md" \
    && grep -q "^--- to: #threads  thread: https://x.slack.com/archives/C9/" \
      "$_d/week.md" \
    && test "$(grep -c "^Threads: mute" "$_d/week.md")" = 2 \
    && grep -qx "Exports are 3x faster." "$_d/week.md"'
_check "tm: a unit with no draft is told once, then listed; no post too" \
  'grep -q "^tell exp-4-d wd-tm:[0-9-]* wd tm (jrb) quiet-send=1$" "$LOG" \
    && ! grep -q "^tell exp-[123]" "$LOG" \
    && grep -q "into .*announce/exp-4-d.md" "$_t/told.exp-4-d" \
    && grep -q "^exp-4: no draft yet, asked .*wd tm week --rebuild" \
      "$_d/week.md" \
    && grep -qx "exp-3: no post: internal refactor" "$_d/week.md"'

_check "--has: a draft or no-post passes, none or a broken one is named" \
  'wd-tm --has exp-1-a && wd-tm --has exp-3-c \
    && ! wd-tm --has exp-4-d > "$_t/has" \
    && grep -qx "$_a/exp-4-d.md: no draft" "$_t/has" \
    && echo junk > "$_a/exp-9-z.md" && ! wd-tm --has exp-9-z >/dev/null'
printf 'to: #ship\nline: New\n---\nFourth.\n' > "$_a/exp-4-d.md"
wd-tm week --rebuild >/dev/null 2>&1 </dev/null
_check "tm --rebuild, no refs: the same units, the late draft in" \
  'test "$(grep -c "^--- to:" "$_d/week.md")" = 4 \
    && grep -qx "Fourth." "$_d/week.md"'
rm "$_a/exp-4-d.md"
wd-tm week $_refs >/dev/null 2>&1 </dev/null

wd-tmgroup threadsg $_refs >/dev/null 2>&1 </dev/null
_check "tmgroup: one block per place, topic headings, other last" \
  'test "$(grep -c "^--- to:" "$_d/threadsg.md")" = 2 \
    && test "$(sed -n "/^--- to: #ship/,/^--- to/p" "$_d/threadsg.md" \
      | grep -v "^$" | sed -n 2,6p | tr "\n" "|")" \
    = "sources: exp-1 exp-2|*Threads*|• Threads mute per channel \
([EXP-1](https://l/EXP-1))|*other*|• Faster exports|"'
_check "tmgroup: a ship with two places is in both blocks" \
  'test "$(grep -c "^sources: .*exp-1" "$_d/threadsg.md")" = 2'

cp "$_a/exp-2-b.md" "$_t/exp-2-b.md"
cat > "$_a/exp-2-b.md" <<'X'
to: #ship
to: #sales
line: Faster exports
---
Exports are 3x faster.

---
Rule above is part of the post.
---
to: #support https://x.slack.com/archives/C8/p1700000000000200
line: Your slow export is fixed
---
This is fixed, thanks for reporting!
---

to: #ops
---
Export workers can scale down.
X
wd-tm multi wt1:r/exp-2-b >/dev/null 2>&1 </dev/null
_body() { sed -n "/^--- to: #$2 /,/^--- to/p" "$_d/$1.md" \
  | grep -v '^--- to\|^sources:\|^$' | tr '\n' '|'; }
_check "tm: several drafts in one file, each place gets its own text" \
  'test "$(grep -c "^--- to:" "$_d/multi.md")" = 4 \
    && _p="Exports are 3x faster.|---|Rule above is part of the post.|" \
    && test "$(_body multi ship)" = "$_p" \
    && test "$(_body multi sales)" = "$_p" \
    && test "$(_body multi support)" \
      = "This is fixed, thanks for reporting!|" \
    && grep -q "^--- to: #support  thread: https://x.slack.com/archives/C8/" \
      "$_d/multi.md" \
    && test "$(_body multi ops)" = "Export workers can scale down.|"'
wd-tmgroup multig wt1:r/exp-2-b >/dev/null 2>&1 </dev/null
_check "tmgroup: each draft's own line, else the first's" \
  'test "$(_body multig support)" = "*other*|• Your slow export is fixed|" \
    && test "$(_body multig ops)" = "*other*|• Faster exports|"'
printf -- '---\nto: #x\nline: no post here\n' >> "$_a/exp-2-b.md"
_check "--has: one broken draft in the file fails it" \
  '! wd-tm --has exp-2-b >/dev/null'
cat > "$_a/exp-2-b.md" <<'X'
to: #product
line: no post: the parent owns it
---
no post: the parent owns it
---
to: DM Jamie <https://x.slack.com/archives/D04T77SGF/p1700000000000300>
line: Faster exports
---
Live now.
X
wd-tmgroup multin wt1:r/exp-2-b >/dev/null 2>&1 </dev/null
_check "a no-post part is no block, its why listed; a permalink is found" \
  'test "$(grep -c "^--- to:" "$_d/multin.md")" = 1 \
    && grep -qx -- "--- to: D04T77SGF  thread: https://x.slack.com/\
archives/D04T77SGF/p1700000000000300" "$_d/multin.md" \
    && grep -qx "exp-2: no post to #product: the parent owns it" \
      "$_d/multin.md"'
printf 'to: #ship\nline: no post: x\n---\nno post: x\n' > "$_a/exp-2-b.md"
_check "--has: only no-post parts is a no-post verdict" 'wd-tm --has exp-2-b'
for _to in "Jamie, in the thread" "Linear EXP-1, reply" "DM" \
  "https://app.example.com/threads/1" "#ship in the launch thread"; do
  printf 'to: %s\nline: New\n---\nText.\n' "$_to" > "$_a/exp-2-b.md"
  _check "--has: 'to: $_to' is broken" \
    '! wd-tm --has exp-2-b > "$_t/has" && grep -qF "to: $_to" "$_t/has"'
done
printf 'to: #ship\n---\nText.\n' > "$_a/exp-2-b.md"
_check "--has: no line: is broken" \
  '! wd-tm --has exp-2-b > "$_t/has" && grep -q "no .line:" "$_t/has"'
wd-tm multib wt1:r/exp-2-b >/dev/null 2>&1 </dev/null
_told exp-2-b
_check "tm: a broken draft is no block, its agent told what is wrong" \
  'grep -q "broken draft (no .line:" "$_t/told.exp-2-b" \
    && grep -q "^tell exp-2-b wd-tm:[0-9-]*:fix " "$LOG" \
    && grep -q "^exp-2: draft broken" "$_d/multib.md" \
    && ! grep -q "^--- to:" "$_d/multib.md"'
mv "$_t/exp-2-b.md" "$_a/exp-2-b.md"
rm "$_d"/multi*

: > "$LOG"
wd-tm threads >/dev/null 2>&1 </dev/null
_check "tm: no refs takes the topic's TO ANNOUNCE units" \
  'grep -q "^wt ls --refs board:to-announce topic:threads" "$LOG" \
    && test "$(grep -c "^--- to:" "$_d/threads.md")" = 2'
_check "tm: no refs and none in the topic is refused" \
  '! wd-tm nothing </dev/null 2>/dev/null'
_check "tm: no name lists the docs" \
  'wd-tm </dev/null | grep -qx "week  3 posts"'

: > "$LOG"
cp "$_d/week.md" "$_t/week.before"
_out="$(wd-tmsend week --dry-run 2>&1)"
_check "tmsend --dry-run: posts and done-list printed, nothing changes" \
  '! grep -q "^post\|wt done" "$LOG" && cmp -s "$_d/week.md" "$_t/week.before" \
    && echo "$_out" | grep -q "^would wt done exp-1" \
    && echo "$_out" | grep -q "<https://l/EXP-1|EXP-1> &amp; <@U1>\."'

for _bad in "s/^Exports are.*/• no post: not here/" \
  "s/^--- to: #ship  thread: -/--- to: Jamie  thread: -/" \
  "s/^--- to: #threads .*/--- to: DM Jamie  thread: -/"; do
  sed "$_bad" "$_t/week.before" > "$_d/week.md"
  : > "$LOG"
  _check "tmsend: one bad block ($_bad), nothing is posted" \
    '! wd-tmsend week 2>"$_t/err" && ! wd-tmsend week --dry-run 2>/dev/null \
      && ! grep -q "^post\|wt done" "$LOG" \
      && grep -q "nothing sent" "$_t/err"'
done
cp "$_t/week.before" "$_d/week.md"

sed -i.bak 's/^Exports are 3x faster.$/Exports FAIL/' "$_d/week.md"
: > "$LOG"
wd-tmsend week >/dev/null 2>"$_t/err"; _rc=$?
_check "tmsend: posts as me with a tm: ping, thread when set" \
  'grep -q "^post --own|--ping|tm:week wt1:r/exp-1-a|#ship$" "$LOG" \
    && grep -q "^post --own|--ping|tm:week wt1:r/exp-1-a|https://x.slack.com/\
archives/C9/p1700000000000100$" "$LOG"'
_check "tmsend: a failed send stops, it and the rest stay" \
  'test "$_rc" = 1 && test "$(grep -c "^--- to:" "$_d/week.md")" = 1 \
    && grep -q "^Exports FAIL" "$_d/week.md" \
    && grep -q "exp-4: no draft" "$_d/week.md" \
    && ! grep -q "wt done @exp-3-c" "$LOG" && test -f "$_a/exp-3-c.md" \
    && grep -q "exp-2: still in TO ANNOUNCE: not sent yet" "$_t/err" \
    && test "$(grep -c "^sent: https://" "$_a/sent/week-"*.md)" = 2'
_check "tmsend: a unit whose blocks all went is wt done, its draft moved" \
  'grep -q "^wt done @exp-1-a" "$LOG" && ! grep -q "wt done @exp-2-b" "$LOG" \
    && test -f "$_a/sent/exp-1-a.md" && test -f "$_a/exp-2-b.md"'

sed -i.bak 's/^Exports FAIL$/Exports are 3x faster./' "$_d/week.md"
echo wt1:r/exp-2-b > "$_t/done"
: > "$LOG"
wd-tmsend week >/dev/null 2>"$_t/err"
_check "tmsend: the last block sent removes the doc; Done is skipped" \
  'test ! -f "$_d/week.md" && ! grep -q "wt done @exp-2" "$LOG" \
    && grep -q "exp-2: Done already" "$_t/err"'
_check "tmsend: then its no-post units are done, the open ones named" \
  'grep -q "^wt done @exp-3-c" "$LOG" && test -f "$_a/sent/exp-3-c.md" \
    && grep -q "exp-4: still in TO ANNOUNCE: no draft yet" "$_t/err" \
    && test "$(grep -c "still in TO" "$_t/err")" = 1'

_np='no post: internal refactor'
echo "$_np" > "$_a/exp-3-c.md"
echo "$_np" > "$_a/exp-4-d.md"
_np34() { rm -f "$_t/moved"
  wd-tm np wt1:r/exp-3-c wt1:r/exp-4-d >/dev/null 2>&1 </dev/null
  : > "$LOG"; }
_np34
wd-tmsend np --dry-run >"$_t/out" 2>&1
_check "tmsend --dry-run: the no-post units it would close, none closed" \
  'grep -q "^would wt done exp-3 " "$_t/out" && test -f "$_d/np.md" \
    && grep -q "^would wt done exp-4 " "$_t/out" && ! grep -q "wt done" "$LOG"'
sed -i.bak '/^exp-4:/d' "$_d/np.md"
wd-tmsend np 2>"$_t/err"; _rc=$?
_check "tmsend: no blocks, only no-post: closed; a deleted line is kept" \
  'test "$_rc" = 0 && test ! -f "$_d/np.md" \
    && grep -q "^wt done @exp-3-c" "$LOG" && ! grep -q "wt done @exp-4" "$LOG" \
    && grep -q "exp-4: still in TO ANNOUNCE: no post: .*not in the doc" \
      "$_t/err"'
echo "$_np" > "$_a/exp-3-c.md"
_np34
echo wt1:r/exp-3-c > "$_t/moved"
printf 'to: #ship\nline: • New\n---\nFourth.\n' > "$_a/exp-4-d.md"
wd-tmsend np 2>"$_t/err"
_check "tmsend: back in progress, or a real draft since: not closed" \
  '! grep -q "wt done" "$LOG" && ! grep -q "^wd tm: exp-3" "$_t/err" \
    && grep -q "exp-4: still in .*newer than the doc" "$_t/err"'
rm "$_t/moved"
wd-tmgroup bul wt1:r/exp-4-d >/dev/null 2>&1 </dev/null
_check "tmgroup: a line: with its own bullet gets one" \
  'grep -qx "• New" "$_d/bul.md"'
sed -i.bak '/^--- to:/,$d' "$_d/bul.md"
_check "tmsend: nothing to send or close is refused" \
  '! wd-tmsend bul 2>/dev/null'
for _why in "Rasmus announces on demand" "announce is on demand (wt-tell)"; do
  echo "no post: $_why" > "$_a/exp-4-d.md"
  _check "--has: '$_why' is no reason" \
    '! wd-tm --has exp-4-d >/dev/null && ! wd-tm --no-post exp-4-d'
done
_check "--no-post: only a no-post draft" \
  'wd-tm --no-post exp-3-c && ! wd-tm --no-post exp-2-b \
    && ! wd-tm --no-post exp-9-none'
rm -f "$_a/exp-4-d.md" "$_d"/bul*

_f='pending\t1\t-\tslack\t-\tr\tnone\ttm:week\twt1:r/exp-1-a\t%s\t-\t-'
printf "$_f\t%s\t%s\t%s\t%s\n" \
  "tm:week wt1:r/exp-1-a wt1:r/gone-x" "Slack: J in #ship" \
  "Does it cover DMs? https://x/p2" "$_t/r" "slack:C1:2.0" > "$_t/rows"
: > "$LOG"
echo wt1:r/exp-1-a | wd-reply --dry-run >"$_t/out" 2>&1
_check "reply --dry-run: who would be told what, nothing sent" \
  'grep -q "^would tell wt1:r/exp-1-a: .*Does it cover DMs? https://x/p2" \
    "$_t/out" && ! grep -q "^tell\|seen-ref" "$LOG"'
printf 'wt1:r/exp-1-a\nwt1:r/gone-x\n' | wd-reply -wt1:r/exp-1-a \
  >/dev/null 2>&1
_check "reply: a Done unit is resumed, told never to post; row cleared" \
  'grep -q "^wt resume gone-x @r$" "$LOG" \
    && grep -q "^tell gone-x wd-reply:.*:slack:C1:2.0 wd reply (jrb) quiet-send=$" "$LOG" \
    && grep -q "never post it" "$_t/told.gone-x" \
    && ! grep -q "^tell exp-1-a" "$LOG" \
    && grep -q "^notif seen-ref slack:C1:2.0$" "$LOG"'

echo "$_pass passed, $_fail failed"
test "$_fail" -eq 0
