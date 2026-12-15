#!/bin/sh
#
# tests/skill.sh [BIN] — skill lists user, project and enabled
# plugin skills (user first on a name clash), prints one under its
# base dir, and -d deletes the real dir behind a symlink, never a
# plugin's. BIN defaults to this checkout's bin/.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(cd "$(mktemp -d /tmp/tskill.XXXX)" && pwd -P)"
trap 'rm -rf "$_t"' EXIT

_fail=0
ok() { echo "ok   $1"; }
no() { echo "FAIL $1: $2"; _fail=1; }
has() { printf '%s\n' "$2" | grep -qF -- "$3" && ok "$1" || no "$1" "$2"; }
lacks() { printf '%s\n' "$2" | grep -qF -- "$3" && no "$1" "$2" || ok "$1"; }

sk() { mkdir -p "$1" && echo "$2" > "$1/SKILL.md"; }
_c="$_t/ccd" _p="$_t/repo/sub"
sk "$_c/skills/mine" 'USER MINE'
sk "$_c/skills/dup" 'USER DUP'
sk "$_t/src/linked" 'LINKED'
ln -s "$_t/src/linked" "$_c/skills/linked"
mkdir -p "$_c/skills/nofile"
sk "$_t/repo/.claude/skills/proj" 'PROJ'
sk "$_t/repo/.claude/skills/dup" 'PROJ DUP'
sk "$_p/.claude/skills/near" 'NEAR'
sk "$_t/pl/on/skills/tool" 'PLUGIN ON'
sk "$_t/pl/off/skills/tool" 'PLUGIN OFF'
sk "$_t/pl/else/skills/tool" 'PLUGIN ELSEWHERE'
cat > "$_c/plugins.json" <<J
{"plugins": {
  "on@m": [{"scope": "project", "projectPath": "$_t/repo",
            "installPath": "$_t/pl/on"}],
  "off@m": [{"scope": "user", "installPath": "$_t/pl/off"}],
  "else@m": [{"scope": "project", "projectPath": "$_t/other",
              "installPath": "$_t/pl/else"}]}}
J
mkdir -p "$_c/plugins" && mv "$_c/plugins.json" \
  "$_c/plugins/installed_plugins.json"
echo '{"enabledPlugins": {"off@m": false}}' \
  > "$_t/repo/.claude/settings.json"
mkdir -p "$_t/fake"
printf '#!/bin/sh\nexit 0\n' > "$_t/fake/confirm"
chmod +x "$_t/fake/confirm"

export CLAUDE_CONFIG_DIR="$_c" CLAUDE_EXTRA_SETTINGS=''
export PATH="$_t/fake:$PATH"
cd "$_p" || exit 1

out="$("$_bin/skill")"
has   "user skill" "$out" "mine"
has   "symlinked user skill" "$out" "linked"
lacks "dir without SKILL.md" "$out" "nofile"
has   "project skill" "$out" "project:$_t/repo"
has   "nearer project skill" "$out" "project:$_p"
has   "enabled plugin skill" "$out" "on:tool"
lacks "disabled plugin" "$out" "off:tool"
lacks "other project's plugin" "$out" "else:tool"
[ "$(printf '%s\n' "$out" | grep -c '^dup ')" = 1 ] \
  && ok "clash listed once" || no "clash listed once" "$out"

out="$("$_bin/skill" dup)"
has "user wins a clash" "$out" "USER DUP"
has "base dir header" "$out" "Base directory for this skill: $_c/skills/dup"

"$_bin/skill" nope 2>/dev/null && no "unknown fails" "exit 0" \
  || ok "unknown fails"

"$_bin/skill" -d on:tool 2>/dev/null && no "plugin kept" "exit 0" \
  || ok "plugin kept"
[ -f "$_t/pl/on/skills/tool/SKILL.md" ] && ok "plugin files kept" \
  || no "plugin files kept" "gone"

"$_bin/skill" -d linked >/dev/null
[ -e "$_t/src/linked" ] && no "real dir deleted" "still there" \
  || ok "real dir deleted"
[ -L "$_c/skills/linked" ] && no "link deleted" "still there" \
  || ok "link deleted"

exit $_fail
