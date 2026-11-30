#!/bin/sh
#
# tests/linear-team-project.sh [HOOK] — the save_issue PreToolUse hook:
# a create in a mapped team (key, name or id, any case) with no project
# gets the team's project; an update, a named project (null too) or an
# unmapped team passes untouched. HOOK defaults to this checkout's
# claude/linear-team-project.sh.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_hook="${1:-$_root/claude/linear-team-project.sh}"
_t="$(mktemp -d)"
trap 'rm -rf "$_t"' EXIT
printf '# team<TAB>project\nABC\tp-1\nAbc Team\tp-1\n' > "$_t/map"
export LINEAR_TEAM_PROJECT="$_t/map"
_fail=0

# run INPUT: the hook's updatedInput, or "-" when it changes nothing.
run() {
  _o="$(jq -cn --argjson i "$1" '{tool_name: "mcp__x_Linear__save_issue",
    tool_input: $i}' | "$_hook")"
  test -n "$_o" && printf '%s' "$_o" | jq -c \
    '.hookSpecificOutput.updatedInput' || echo -
}
check() {
  _got="$(run "$2")"
  if test "$_got" = "$3"; then echo "ok   $1"
  else echo "FAIL $1: got $_got, want $3"; _fail=1; fi
}

check "create in a mapped team by key: project added" \
  '{"team":"abc","title":"t"}' '{"team":"abc","title":"t","project":"p-1"}'
check "by name" \
  '{"team":"ABC TEAM","title":"t"}' \
  '{"team":"ABC TEAM","title":"t","project":"p-1"}'
check "an update is left alone" '{"id":"ABC-1","team":"ABC"}' -
check "a named project wins" '{"team":"ABC","project":"other"}' -
check "a null project wins" '{"team":"ABC","project":null}' -
check "an unmapped team is left alone" '{"team":"XYZ","title":"t"}' -
check "a comment line is no team" '{"team":"# team<TAB>project"}' -
LINEAR_TEAM_PROJECT="$_t/none" check "no map: left alone" \
  '{"team":"ABC","title":"t"}' -
exit $_fail
