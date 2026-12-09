#!/usr/bin/env bash
# UserPromptSubmit + SessionStart hook: bring a running chat's skills up
# to date with their SKILL.md (RAS-163).
#
# Claude Code keeps the text a skill had when the chat invoked it, and
# after every compaction re-attaches the copy from the chat's *first*
# invocation, even when the chat invoked it again later. Heads run for
# days on that copy: a fix to the skill never reaches them.
#
# - At a prompt: a skill whose SKILL.md changed since the copy the chat
#   holds gets the diff once (per change per chat) and a nudge to run
#   it again.
# - After a compaction (SessionStart, source compact): the stale copy
#   is back, so it says to run the skill again, every time (the fresh
#   load has no size cap; hook output over ~10KB is cut to a preview).
#
# Stale = the copy in the transcript is an earlier committed version of
# SKILL.md than HEAD's (outside git: it differs from the file).
input=$(cat)
transcript=$(jq -r '.transcript_path // empty' <<<"$input")
[ -f "$transcript" ] || exit 0
sid=$(jq -r '.session_id // "none"' <<<"$input")
mode=prompt
[ "$(jq -r '.hook_event_name // ""' <<<"$input")" = SessionStart ] &&
  [ "$(jq -r '.source // ""' <<<"$input")" = compact ] && mode=compact

state="${LOCAL_CONFIG:-$HOME/.config}/skill-fresh/$sid"
mkdir -p "$(dirname "$state")" 2>/dev/null
tmp=$(mktemp -d) && trap 'rm -rf "$tmp"' EXIT

# One line per skill dir: dir and the base copy's text
# (base64). The base is what the chat holds now: after a compaction
# that came after its last invocation, the first invocation's copy.
# rg: BSD grep takes 3s on a 250MB transcript of long lines, rg 0.1s.
lines() {
  set -- -F -e 'Base directory for this skill' -e '"compact_boundary"' \
    -- "$transcript"
  if command -v rg >/dev/null; then rg --no-filename "$@"; else grep "$@"; fi
}
lines | grep -vF '"invoked_skills"' |
  jq -rs --arg mode "$mode" '
    def txt: if type == "string" then . else map(.text // "") | join("") end
      | gsub("<system-reminder>[\\s\\S]*?</system-reminder>\\n?"; "");
    [ .[] | if .type == "system" and .subtype == "compact_boundary"
        then {c: true}
      elif .type == "user" and .isMeta == true then
        (.message.content | txt) as $t
        | ($t | capture("^Base directory for this skill: (?<d>[^\n]+)\n").d)
          as $d
        | select($d != null)
        | {d: $d,
           t: ($t | split("\n") | .[2:] | join("\n")
             | sub("\n+ARGUMENTS: [\\s\\S]*$"; ""))}
      else empty end ] as $ev
    | [ $ev | to_entries[] | select(.value.d) ] | group_by(.value.d)[]
    | first as $f | last as $l
    | ([ $ev | to_entries[] | select(.value.c and .key > $l.key) ]
        | length > 0) as $compacted
    | (if $mode == "compact" or $compacted then $f else $l end).value
    | "\(.d)\t\(.t | @base64)"' 2>/dev/null >"$tmp/bases"

body() { awk 'NR==1 && /^---$/ {f=1; next} f && /^---$/ {f=0; next} !f' "$1"; }

out="" names=""
while IFS=$'\t' read -r dir b64; do
  file="$dir/SKILL.md"
  [ -f "$file" ] || continue
  name=$(basename "$dir")
  base64 -d <<<"$b64" >"$tmp/old" 2>/dev/null || continue
  body "$file" >"$tmp/new"
  diff -q -B -w "$tmp/old" "$tmp/new" >/dev/null && continue
  real=$(realpath "$file")
  why=""
  if repo=$(git -C "$(dirname "$real")" rev-parse --show-toplevel 2>/dev/null)
  then
    # Stale only when the copy is a committed version that HEAD's
    # replaced: exact, whenever the live checkout pulled it, and blind to
    # uncommitted edits and text Claude Code splices into the copy.
    rel=${real#"$repo"/} seen=""
    git -C "$repo" show "HEAD:$rel" 2>/dev/null >"$tmp/f" || continue
    body "$tmp/f" >"$tmp/head"
    diff -q -B -w "$tmp/old" "$tmp/head" >/dev/null && continue
    for rev in $(git -C "$repo" log -50 --format=%h HEAD -- "$rel"); do
      git -C "$repo" show "$rev:$rel" >"$tmp/f" 2>/dev/null || break
      body "$tmp/f" >"$tmp/rev"
      diff -q -B -w "$tmp/old" "$tmp/rev" >/dev/null && { seen=$rev; break; }
    done
    [ -n "$seen" ] || continue
    why=$(git -C "$repo" log --format='%h %s' "$seen..HEAD" -- "$rel" |
      head -5)
  fi
  hash=$(git hash-object "$file")
  if [ "$mode" = prompt ]; then
    grep -qxF "$dir $hash" "$state" 2>/dev/null && continue
    d=$(diff -u -B --label "your copy" --label "SKILL.md now" \
      "$tmp/old" "$tmp/new")
    out+="Skill $name changed since this chat loaded it"
    out+="${why:+ ($(head -3 <<<"$why" | tr '\n' ';' | sed 's/;$//'))}."
    # Claude Code swaps hook output over ~10KB for a 2KB preview and a
    # path, so diffs go in only while they fit.
    if [ $((${#out} + ${#d})) -lt 6000 ]; then
      out+=$'\n'"\`\`\`diff"$'\n'"$d"$'\n'"\`\`\`"
    fi
    out+=$'\n'
  fi
  names+="${names:+, }Skill($name)"
  echo "$dir $hash" >>"$state"
done <"$tmp/bases"

[ -n "$names" ] || exit 0
if [ "$mode" = prompt ]; then
  # First, before the diffs: a chat that met it last read the diffs and
  # went on with its task.
  printf 'Before anything else, run %s again: your copy is stale.\n%s' \
    "$names" "$out"
else
  printf '%s %s %s\n' "The skill copies re-attached above are stale" \
    "(SKILL.md changed since this chat first loaded them). Run $names" \
    "again before your next step: the fresh load replaces them."
fi
exit 0
