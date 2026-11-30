#!/usr/bin/env bash
# PreToolUse hook for the Linear connectors' save_issue. An issue
# created (no id) in a team listed in ~/.config/linear-team-project
# (private overlay; lines `team<TAB>project`, team by key, name or id,
# case-insensitive) with no project named lands in that team's
# project. $LINEAR_TEAM_PROJECT overrides the file (tests).
map="${LINEAR_TEAM_PROJECT:-$HOME/.config/linear-team-project}"
test -r "$map" || exit 0
in=$(jq -c '.tool_input // {}')
team=$(jq -r 'if has("id") or has("project") then "" else .team // "" end' \
  <<<"$in")
test -n "$team" || exit 0
project=$(awk -F'\t' -v t="$team" \
  '!/^#/ && tolower($1) == tolower(t) { print $2; exit }' "$map")
test -n "$project" || exit 0
jq -n --argjson in "$in" --arg p "$project" '{hookSpecificOutput: {
  hookEventName: "PreToolUse", updatedInput: ($in + {project: $p})}}'
