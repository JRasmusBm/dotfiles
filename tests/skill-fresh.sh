#!/bin/sh
#
# tests/skill-fresh.sh [HOOK] — scenarios for claude/skill-fresh.sh: a
# chat whose skill changed after it loaded it gets the diff once at its
# next prompt and a nudge to run it again after each compaction; on the
# current text, or one that never loaded the skill, gets nothing. Fake
# transcripts and a throwaway git repo; nothing real is touched.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_hook="${1:-$_root/claude/skill-fresh.sh}"
_t="$(mktemp -d /tmp/sft.XXXX)"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
export LOCAL_CONFIG="$_t/cfg" GIT_CONFIG_GLOBAL=/dev/null
_fail=0
ok() { echo "ok   $1"; }
no() { echo "FAIL $1"; _fail=1; }
check() { if eval "$2"; then ok "$1"; else no "$1"; fi; }

# A skill repo: demo at v1, committed in the past.
_s="$_t/repo/skills/demo"
mkdir -p "$_s"
git -C "$_t/repo" init -q
printf -- '---\nname: demo\n---\n\n# Demo\n\nAsk me every turn.\n' \
  > "$_s/SKILL.md"
git -C "$_t/repo" add -A
GIT_COMMITTER_DATE=2026-12-01T10:00:00Z git -C "$_t/repo" \
  -c user.name=t -c user.email=t@t commit -qm v1

# invoke TS: the transcript line a Skill call leaves, with the current
# text and a reminder spliced in (as Claude Code does).
body() { awk 'NR==1&&/^---$/{f=1;next} f&&/^---$/{f=0;next} !f' "$_s/SKILL.md"; }
invoke() {
  jq -nc --arg ts "$1" --arg d "$_s" --arg b "$(body)" '{type:"user",
    isMeta:true, timestamp:$ts, message:{role:"user",content:[{type:"text",
    text:("Base directory for this skill: \($d)\n\n" + $b +
      "\n<system-reminder>\nnoise\n</system-reminder>\n")}]}}'
}
compact() {
  jq -nc --arg ts "$1" '{type:"system",subtype:"compact_boundary",
    timestamp:$ts}'
}
run() { # SID TRANSCRIPT [compact]
  if [ "${3:-}" = compact ]; then e=SessionStart; else e=UserPromptSubmit; fi
  jq -nc --arg t "$2" --arg s "$1" --arg e "$e" \
    '{transcript_path:$t,session_id:$s,hook_event_name:$e,source:"compact"}' |
    "$_hook"
}

# Chats loaded on v1 at 12-02.
invoke 2026-12-02T09:00:00Z > "$_t/stale.jsonl"
cp "$_t/stale.jsonl" "$_t/compacted.jsonl"
echo '{"type":"user","message":{"role":"user","content":"hi"}}' \
  > "$_t/never.jsonl"

check "a chat on the current text gets nothing" \
  '[ -z "$(run cur "$_t/stale.jsonl")" ]'

# v2 lands at 12-03.
printf -- '---\nname: demo\n---\n\n# Demo\n\nAsk only when something is new.\n' \
  > "$_s/SKILL.md"
git -C "$_t/repo" add -A
GIT_COMMITTER_DATE=2026-12-03T10:00:00Z git -C "$_t/repo" \
  -c user.name=t -c user.email=t@t commit -qm 'demo: ask only on news'

out=$(run a "$_t/stale.jsonl")
check "a stale chat gets the diff at its next prompt" \
  'printf %s "$out" | grep -q "^+Ask only when something is new"'
check "... names the commit and opens with: run the skill again" \
  'printf %s "$out" | grep -q "ask only on news" &&
   printf %s "$out" | grep -q "^Before anything else, run Skill(demo) again"'
check "... once: the next prompt gets nothing" \
  '[ -z "$(run a "$_t/stale.jsonl")" ]'
check "a chat that never loaded the skill gets nothing" \
  '[ -z "$(run n "$_t/never.jsonl")" ]'

# The stale chat re-invokes (v2) at 12-04, then compacts: Claude Code
# re-attaches the first (v1) copy.
invoke 2026-12-04T09:00:00Z >> "$_t/compacted.jsonl"
check "a chat that ran the skill again gets nothing at a prompt" \
  '[ -z "$(run b "$_t/compacted.jsonl")" ]'
compact 2026-12-05T09:00:00Z >> "$_t/compacted.jsonl"
out=$(run b "$_t/compacted.jsonl" compact)
check "after a compaction it is told to run the skill again" \
  'printf %s "$out" | grep -q "stale.*Run Skill(demo) again"'
check "... and again after the next compaction" \
  'run b "$_t/compacted.jsonl" compact | grep -q "Run Skill(demo) again"'
check "... but not again at the prompt after it" \
  '[ -z "$(run b "$_t/compacted.jsonl")" ]'

# A local edit no commit made after the copy is not a change.
invoke 2026-12-04T09:00:00Z > "$_t/fresh.jsonl"
printf '\nlocal note\n' >> "$_s/SKILL.md"
check "an uncommitted edit is not a change" \
  '[ -z "$(run c "$_t/fresh.jsonl")" ]'

# Invoked with args: Claude Code appends them to the copy.
args() { invoke "$1" | jq -c '.message.content[0].text += "\n\nARGUMENTS: x"'; }
git -C "$_t/repo" checkout -q -- .
args 2026-12-06T09:00:00Z > "$_t/args.jsonl"
sed -i '' 's/^name: demo$/name: demo\ndescription: d/' "$_s/SKILL.md"
git -C "$_t/repo" -c user.name=t -c user.email=t@t commit -qam frontmatter
check "a frontmatter-only commit, args in the copy: nothing" \
  '[ -z "$(run d "$_t/args.jsonl")" ]'

# Pull lag: merged (committer date) before the chat loaded the skill,
# pulled into the live checkout after, so the chat holds the old text.
printf -- '---\nname: demo\n---\n\n# Demo\n\nv3.\n' > "$_s/SKILL.md.v3"
args 2026-12-07T12:00:00Z > "$_t/lag.jsonl"
mv "$_s/SKILL.md.v3" "$_s/SKILL.md"
git -C "$_t/repo" add -A
GIT_COMMITTER_DATE=2026-12-07T10:00:00Z git -C "$_t/repo" \
  -c user.name=t -c user.email=t@t commit -qm v3
check "a commit dated before the copy but pulled after: the diff" \
  'run e "$_t/lag.jsonl" | grep -q "^+v3."'

# A diff too big for Claude Code's ~10KB hook output cap: left out.
{ printf -- '---\nname: demo\n---\n\n'; seq 1 3000; } > "$_s/SKILL.md"
git -C "$_t/repo" -c user.name=t -c user.email=t@t commit -qam huge
out=$(run f "$_t/lag.jsonl")
check "a huge diff is left out, the nudge stays" \
  '[ ${#out} -lt 9000 ] && printf %s "$out" | head -1 | grep -q "run Skill(demo) again"'

exit $_fail
