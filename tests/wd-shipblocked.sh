#!/bin/sh
#
# tests/wd-shipblocked.sh — scenarios for `wd shipblocked` and wd's
# dispatch, against a temp repo with worktrees, synthetic Claude
# transcripts and board files. wt (ref, ls) and gh are fakes. Nothing real is touched.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_t="$(mktemp -d /tmp/wsh.XXXX)"
export LOCAL_CONFIG="$_t/cfg" HOME="$_t/home" CLAUDE_CONFIG_DIR="$_t/cc" \
  FAKE="$_t/fake" GIT_CONFIG_NOSYSTEM=1 XDG_CACHE_HOME="$_t/cache"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
mkdir -p "$FAKE/bin" "$HOME" "$LOCAL_CONFIG/worktrees"
export PATH="$FAKE/bin:$PATH"

_pass=0 _fail=0
_ok() { _pass=$((_pass + 1)); echo "ok   $1"; }
_no() { _fail=$((_fail + 1)); echo "FAIL $1"; }
_check() { if eval "$2"; then _ok "$1"; else _no "$1"; fi; }

# wt ref: rows from $FAKE/units (ref TAB row); wt ls: the SHIPPING refs.
cat > "$FAKE/bin/wt" <<'X'
#!/bin/sh
case "$1" in
  ref) rc=0
    while read -r r; do
      l=$(grep -F "$r	" "$FAKE/units" | head -1)
      if test -n "$l"; then printf '%s\n' "$l" | cut -f2-
      else echo "wt ref: $r: no such unit" >&2; rc=1; fi
    done
    exit $rc ;;
  ls) awk -F'\t' '$8 == "SHIPPING" {print $1}' "$FAKE/units" ;;
esac
X
# gh: every PR the query asks for by number is $FAKE/pr.json; no
# branch has one; a search for my open PRs finds just it.
cat > "$FAKE/bin/gh" <<'X'
#!/bin/sh
echo "gh $*" >> "$FAKE/log"
for a; do case "$a" in query=*) q="$a" ;; esac; done
python3 -c '
import json, re, sys
pr = json.load(open(sys.argv[1]))
q = sys.argv[2]
if "search(" in q:
    print(json.dumps({"data": {"viewer": {"login": "me"},
                               "search": {"nodes": [pr]}}}))
    sys.exit()
repo = {a: pr for a in re.findall(r"(u\d+):pullRequest\(", q)}
repo.update({a: {"nodes": []}
             for a in re.findall(r"(u\d+):pullRequests\(", q)})
print(json.dumps({"data": {"viewer": {"login": "me"},
                           "repository": repo}}))' "$FAKE/pr.json" "$q"
X
# jrb-hook verdict <pr>: $FAKE/verdict-<pr>, none without one.
cat > "$FAKE/bin/jrb-hook" <<'X'
#!/bin/sh
test "$2" = verdict && cat "$FAKE/verdict-$3" 2>/dev/null
exit 0
X
chmod +x "$FAKE/bin/"*

_r="$_t/r"
git init -q -b main "$_r"
git -C "$_r" -c user.name=t -c user.email=t@t commit -q --allow-empty -m 0
for _n in 1 2 3 4 5 6 9 head; do
  git -C "$_r" worktree add -q -b "fix/x-$_n" "$_r/.worktrees/x-$_n"
done
: > "$FAKE/units"
_unit() {  # slug status board head pr why
  printf 'ref-%s\t%s\tx-%s\tr\tfix/x-%s\t-\t5m\t%s\t%s\t%s\t%s\t%s\n' \
    "$1" "$2" "$1" "$1" "$3" "$4" "$5" "$6" "$_r/.worktrees/x-$1" \
    >> "$FAKE/units"
}
_unit 1 idle SHIPPING - '#11:merged' -
_unit 2 dormant SHIPPING - '#12:merged' -
_unit 3 dormant 'P0' child:x-head '#13:merged' -
_unit 4 dormant 'P0' - '#14:merged' -
_unit 5 working 'P0' - '#15:open' -
_unit 6 dormant 'P0' - - quiet

_tx() {  # slug: stdin jsonl becomes that worktree's transcript
  _d="$CLAUDE_CONFIG_DIR/projects/$(printf %s "$_r/.worktrees/x-$1" |
    sed 's/[^A-Za-z0-9]/-/g')"
  mkdir -p "$_d"
  cat > "$_d/s.jsonl"
}
_human() {  # time text
  printf '{"type":"user","timestamp":"2026-12-0%sT10:00:00Z","origin":{"kind":"human"},"message":{"role":"user","content":"%s"}}\n' "$1" "$2"
}
_tell() {  # time body
  printf '{"type":"user","timestamp":"2026-12-0%sT10:00:00Z","origin":{"kind":"peer"},"message":{"role":"user","content":"Another Claude session sent a message:\\n<cross-session-message from=\\"wt-tell\\">\\n%s\\n</cross-session-message>"}}\n' "$1" "$2"
}
_tool() {  # time name input-json
  printf '{"type":"assistant","timestamp":"2026-12-0%sT10:00:00Z","message":{"role":"assistant","content":[{"type":"tool_use","name":"%s","input":%s}]}}\n' "$1" "$2" "$3"
}

{ _human 1 'Please pick up X-1 and see it through to live.'
  _human 2 '<command-message>shipp</command-message>\n<command-name>/shipp</command-name>\n<command-args>when green</command-args>'
} | _tx 1
{ _human 1 'Can we ship it?'
  _human 1 "Don't ship it yet."
  _tool 3 Bash '{"command":"gh pr merge 12 --squash"}'
} | _tx 2
_human 4 'Looks right, /shipp x-3' | _tx head
{ _tell 4 "From x-9 (flow: building). jrb's ship word, verbatim: ship 14 now"
} | _tx 4
{ _tell 5 'no ship word from jrb yet for #16.'
} | _tx 6
printf 'x-6\tfix/x-6\t2026-12-20T10:00\tdeploy lands\t0\t%s\n' "$_r" \
  > "$LOCAL_CONFIG/worktrees/r.waiting"
_base=$(git -C "$_r" rev-parse HEAD)
cat > "$FAKE/pr.json" <<X
{"number":15,"headRefName":"fix/x-5","state":"OPEN","headRefOid":"$_base","isDraft":true,"mergeable":"CONFLICTING",
"mergeStateStatus":"DIRTY","reviewDecision":"CHANGES_REQUESTED",
"labels":{"nodes":[{"name":"do-not-merge"},{"name":"bug"}]},
"latestReviews":{"nodes":[
 {"state":"APPROVED","submittedAt":"2026-12-05T09:00:00Z",
  "author":{"login":"pal"}},
 {"state":"APPROVED","submittedAt":"2026-12-05T09:30:00Z",
  "author":{"login":"me"}}]},
"reviewThreads":{"nodes":[{"isResolved":false},{"isResolved":true}]},
"commits":{"nodes":[{"commit":{"statusCheckRollup":{"state":"FAILURE",
"contexts":{"nodes":[
 {"__typename":"CheckRun","name":"lint","conclusion":"FAILURE",
  "status":"COMPLETED"},
 {"__typename":"CheckRun","name":"test","conclusion":null,
  "status":"IN_PROGRESS"}]}}}}]}}
X
echo dirt > "$_r/.worktrees/x-5/new"
_commit() { git -C "$_r/.worktrees/x-$1" -c user.name=t -c user.email=t@t \
  commit -q --allow-empty -m "$1"; }
_commit 5  # one past the PR's head
git -C "$_r" branch -q --set-upstream-to=main fix/x-6
_commit 6; _commit 6  # two past its upstream, no PR

# A background cache refresh started just now: runs don't start one.
mkdir -p "$LOCAL_CONFIG/pr-state" && : > "$LOCAL_CONFIG/pr-state/r.lock"
_run() { "$_root/bin/wd" shipblocked "$@" 2> "$_t/err" < /dev/null; }
_tsv() { _run --tsv "ref-$1" | cut -f"$2"; }

_check "a typed /shipp in its chat is his word" \
  'test "$(_tsv 1 2,4)" = "jrb	/shipp when green in this chat"'
_check "its time is when he said it" '_tsv 1 3 | grep -q "12-02 1"'
_check "the kickoff is not a word" '! _tsv 1 4 | grep -q pick'
_check "a merged PR blocks nothing" 'test "$(_tsv 1 5)" = "-"'
_check "questions and negations aren't; the agent shipped unasked" \
  '_tsv 2 2,4 | grep -qx "agent	shipped it itself (gh pr merge), no word found"'
_check "a child's word comes from his /shipp in the head's chat" \
  'test "$(_tsv 3 2)" = "jrb via x-head"'
_check "a relayed word names him and the sender" \
  'test "$(_tsv 4 2)" = "jrb via x-9" && _tsv 4 4 | grep -q "ship 14 now"'
_check "an approving review by someone else is a colleague's word" \
  'test "$(_tsv 5 2)" = pal'
_tsv 5 5 > "$_t/b5"
for _b in draft "CI red: lint" "conflicts with base" "changes requested" \
  "1 unresolved threads" "label: do-not-merge" "1 commits unpushed"; do
  _check "open PR blocker: $_b" 'grep -qF "$_b" "$_t/b5"'
done
_check "a dirty tree is not a blocker" \
  '! grep -q uncommitted "$_t/b5"'
_check "no PR: unpushed counts from its upstream" \
  '_tsv 6 5 | grep -q "no PR; 2 commits unpushed; wt quiet"'
_check "a label that doesn't hold it is not a blocker" \
  '! grep -q "label: bug" "$_t/b5"'
_check "a word only asked for is unknown, with why" \
  'test "$(_tsv 6 2,4)" = "unknown	word only asked for (tell from an agent)"'
_check "no PR, a w8 and a dormant agent block it" \
  '_tsv 6 5 | grep -q "no PR; 2 commits unpushed; wt quiet; w8: deploy lands, till 2026-12-20 10:00"'
_check "wt quiet blocks it" '_tsv 6 5 | grep -q "; wt quiet; w8"'

_run ref-1 ref-nope ref-4 > "$_t/out"
_check "a bad ref: exit 1 and its stderr line" \
  'test $? -eq 1 && grep -qx "wt ref: ref-nope: no such unit" "$_t/err"'
_check "the other refs still print" \
  'test "$(grep -c "^r x-" "$_t/out")" = 2'
_check "blocks fit 80 columns" '! awk "length > 80" "$_t/out" | grep -q .'
_check "refs on stdin" \
  'printf "ref-3\n" | "$_root/bin/wd" shibl --tsv | grep -q "^ref-3	jrb via"'
_check "no input: the SHIPPING rows" \
  'test "$(_run --tsv | cut -f1 | tr "\n" " ")" = "ref-1 ref-2 "'
: > "$FAKE/log"
_run --offline ref-5 > /dev/null
_check "--offline asks GitHub nothing" 'test ! -s "$FAKE/log"'
_check "a batch asks GitHub once" \
  '_run ref-5 ref-6 > /dev/null && test "$(grep -c graphql "$FAKE/log")" = 1'

_cache="$LOCAL_CONFIG/pr-state/r"
_age() { python3 -c 'import os, sys, time
t = time.time() - int(sys.argv[2]) * 60; os.utime(sys.argv[1], (t, t))' \
  "$_cache" "$1"; }
_check "--fetch writes my open PRs to the repo's cache" \
  '"$_root/bin/wd-shipblocked" --fetch "$_r" &&
  python3 -c "import json, sys; d = json.load(open(sys.argv[1]))
assert d[\"15\"][\"branch\"] == \"fix/x-5\"" "$_cache"'
: > "$FAKE/log"
_check "a fresh cache: the same blockers, GitHub not asked" \
  'test "$(_tsv 5 5)" = "$(cat "$_t/b5")" && test ! -s "$FAKE/log"'
_check "no data age on a fresh cache" '! _run ref-5 | grep -q "PR data"'
_age 20
_check "a stale cache: GitHub asked" \
  '_tsv 5 5 > /dev/null && grep -q graphql "$FAKE/log"'
: > "$FAKE/log"
_check "offline, a stale cache stands with its age" \
  '_run --offline ref-5 | grep -q "#15 open · PR data 20m old" &&
  test ! -s "$FAKE/log"'
_age 0
_check "a branch GitHub found no PR for is remembered" \
  'grep -qF "\"fix/x-6\": \"-\"" "$_cache.gone"'
_check "a remembered branch: no PR, not asked" \
  '_tsv 6 5 | grep -q "^no PR;" && test ! -s "$FAKE/log"'
python3 -c 'import json, sys; d = json.load(open(sys.argv[1]))
d["16"] = dict(d["15"], branch="fix/x-6"); json.dump(d, open(sys.argv[1], "w"))' \
  "$_cache"
_check "no PR in wt ref: its branch's open PR from the cache" \
  '_run ref-6 | grep -q "#16 open" && test ! -s "$FAKE/log"'

_human 3 '/shipp' >> "$(ls "$CLAUDE_CONFIG_DIR"/projects/*x-2/s.jsonl)"
_check "a word appended since the last run counts" \
  'test "$(_tsv 2 2,4)" = "jrb	\"/shipp\" in this chat"'

# An untrusted repo hook (jrb-hook's state) heads the view.
mkdir -p "$_t/hr/.jrb"
printf '#!/bin/sh\n' > "$_t/hr/.jrb/wt-hook"; chmod +x "$_t/hr/.jrb/wt-hook"
printf '%s\tx\t%s\n' "$_t/hr/.jrb/wt-hook" "$(date +%s)" \
  > "$LOCAL_CONFIG/jrb-hook.untrusted"
_check "untrusted hook: a top banner" \
  '_run --offline ref-5 | head -1 | grep -qx "! hr hook untrusted since [0-9:]*: tells and verdicts off (dev trust)"'
_check "untrusted hook: --tsv has it on stderr only" \
  '! _run --tsv --offline ref-5 | grep -q "^!" && grep -q "^! hr hook" "$_t/err"'
rm -f "$LOCAL_CONFIG/jrb-hook.untrusted"
_check "trusted: no banner" '! _run --offline ref-5 | grep -q "^!"'

_tab="$(printf '\t')"
printf 'rejected\tq:a\t1796000000\tcr_missing: no review\n' \
  > "$FAKE/verdict-11"
printf 'rejected\tq:b\t1796000000\tbehind: rebase\n' > "$FAKE/verdict-12"
echo accepted > "$FAKE/verdict-15"
printf '%s\tq:b\n' "$_r/.worktrees/x-2" >> "$LOCAL_CONFIG/wt-told"
_tell 6 'The ship queue rejected PR #12: behind.' \
  >> "$(ls "$CLAUDE_CONFIG_DIR"/projects/*x-2/s.jsonl)"
printf 'x-5\tfix/x-5\t\tPR #15 merge\t0\t%s\tmerge:#15\n' "$_r" \
  >> "$LOCAL_CONFIG/worktrees/r.waiting"
_run ref-2 ref-5 ref-1 > "$_t/out"
_check "turned down, not told: STUCK" \
  'grep -qx "STUCK: NOT told · r x-1" "$_t/out"'
_check "its queue line names the reason and NOT told" \
  'grep -q "^  queue:  rejected cr_missing [0-9: -]* → NOT told$" "$_t/out"'
_check "turned down, told, idle since: STUCK with the tell's time" \
  'grep -qx "STUCK: told 12-06 [0-9:]*, idle [0-9]*[mhd] since · r x-2" \
    "$_t/out" && grep -q "^  queue:  rejected behind [0-9: -]* → told 12-06" \
    "$_t/out"'
_check "both STUCK rows lead, the working one after" \
  'test "$(grep -n "^STUCK" "$_t/out" | cut -d: -f1 | tr "\n" " ")" = "1 7 " &&
    test "$(grep -c "^[A-Za-z]" "$_t/out")" = 3'
_check "accepted shows as is" 'grep -qx "  queue:  accepted" "$_t/out"'
_check "a w8 with no deadline says so" \
  '_tsv 5 5 | grep -q "w8 (merge:#15): PR #15 merge, no deadline"'
_check "--tsv: the verdict, then why it's stuck" \
  'test "$(_tsv 5 6,7)" = "accepted	-" && test "$(_tsv 6 6,7)" = "-	-" &&
    test "$(_tsv 1 7)" = "NOT told"'
printf 'rejected\tq:c\t1796000000\tbehind: rebase\n' > "$FAKE/verdict-15"
printf '%s\tq:c\n' "$_r/.worktrees/x-5" >> "$LOCAL_CONFIG/wt-told"
_check "turned down and told, its agent working: not stuck" \
  '_tsv 5 6,7 | grep -q "→ told	-$"'
echo none > "$FAKE/verdict-14"
_check "none off SHIPPING: shown, not stuck" \
  'test "$(_tsv 4 6,7)" = "none	-"'
echo none > "$FAKE/verdict-11"
_check "none under SHIPPING, not told: STUCK" \
  'test "$(_tsv 1 6,7)" = "none → NOT told	NOT told"'
printf '%s\tnone:11:5\n' "$_r/.worktrees/x-1" >> "$LOCAL_CONFIG/wt-told"
_check "none under SHIPPING, told, idle: STUCK" \
  '_tsv 1 7 | grep -qx "told, idle [0-9]*[mhd] since"'
printf 'rejected\tq:a\t1796000000\tcr_missing: no review\n' \
  > "$FAKE/verdict-11"
printf '%s\tw8:x-1:5\tc\tm\t1796000100\t0\n' "$_r/.worktrees/x-1" \
  > "$LOCAL_CONFIG/wt-tell-sent"
_check "its w8 tell sent, not read: sent, unread" \
  '_tsv 1 6 | grep -q "→ sent [0-9: -]*, unread$"'

echo "$_pass passed, $_fail failed"
test "$_fail" -eq 0
