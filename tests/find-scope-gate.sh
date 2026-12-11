#!/bin/sh
#
# tests/find-scope-gate.sh [SCRIPT] — scenarios for bin/find-scope-gate's
# hook against a fake HOME: a repo with .worktrees under ~/projects and
# a plain one. SCRIPT defaults to this checkout's bin/find-scope-gate.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_gate="${1:-$_root/bin/find-scope-gate}"
_t="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$_t"' EXIT
export HOME="$_t/home"
_big="$HOME/projects/big"
mkdir -p "$_big/.worktrees/wt1/src" "$_big/src" "$HOME/projects/small/src"

_pass=0 _fail=0
_case() {
  _want="$1" _dir="$2" _cmd="$3"
  jq -nc --arg c "$_cmd" --arg d "$_dir" \
    '{cwd: $d, tool_input: {command: $c}}' \
    | "$_gate" hook 2>"$_t/err"
  case "$?:$(cat "$_t/err")" in
    2:find-scope-gate:*) _got=deny ;;
    0:) _got=allow ;;
    *) _got="junk: $(cat "$_t/err")" ;;
  esac
  if test "$_got" = "$_want"; then
    _pass=$((_pass + 1)); printf 'ok    %-5s %s\n' "$_want" "$_cmd"
  else
    _fail=$((_fail + 1)); printf 'FAIL  want %s got %s: %s\n' \
      "$_want" "$_got" "$_cmd"
  fi
}

echo '# wide roots'
_case deny "$_big/src" 'find / -name foo'
_case deny "$_big/src" 'find ~ -name "*.ts"'
_case deny "$_big/src" 'find $HOME -type f'
_case deny "$_big/src" 'find "${HOME}/" -name x'
_case deny "$_big/src" "find $_t -name x"
_case deny "$_big/src" "find $HOME/projects -name x"
_case deny "$_big/src" 'find ~/projects/big -name x'
_case deny "$_big/src" 'find ~/projects/big/.worktrees -name x'
_case deny "$_big/src" 'find .. -name x'
_case deny "$HOME" 'find . -name x'
_case deny "$HOME" 'find -name x'
_case deny "$_big" 'find . -name "*.json" | head'
_case deny "$_big/src" 'bfs / -name x'
_case deny "$_big/src" 'fd foo ~'
_case deny "$HOME" 'fd foo'
_case deny "$_big/src" 'fd --search-path ~ foo'
_case deny "$_big/src" 'find -L / -name x'

echo '# compound commands'
_case deny "$_big/src" 'cd ~ && find . -name x'
_case deny "$_big/src" 'cd ~/projects/big; find . -name x'
_case deny "$_big/src" 'ls && find / -name x 2>/dev/null | head -5'
_case deny "$_big/src" 'echo $(find / -name x)'
_case deny "$_big/src" 'sudo find / -name x'
_case deny "$_big/src" "sh -c 'find / -name x'"
_case deny "$_big/src" 'find / -name x
echo done'

echo '# narrowed: depth or pruned node_modules'
_case allow "$_big/src" 'find / -maxdepth 2 -name x'
_case allow "$_big/src" 'find ~ -maxdepth 0'
_case allow "$_big/src" 'find ~ -maxdepth 1 -type d'
_case deny "$_big/src" 'find ~ -maxdepth 3 -name x'
_case allow "$_big" 'find . -name node_modules -prune -o -name x -print'
_case allow "$_big" "find . -not -path '*/node_modules/*' -name x"
_case allow "$_big" "find . ! -path '*/node_modules/*' -name x"
_case allow "$HOME" 'fd -E node_modules foo'
_case allow "$HOME" 'fd --exclude=node_modules foo'
_case allow "$HOME" 'fd -d 2 foo'
_case allow "$HOME" 'fd --max-depth=1 foo'
_case allow "$_big/src" 'bfs ~ -exclude -name node_modules -name x'

echo '# narrow paths'
_case allow "$_big/src" 'find . -name x'
_case allow "$_big/src" 'find src -name x'
_case allow "$_big" 'find src -name x'
_case allow "$_big" 'find .worktrees/wt1/src -name x'
_case allow "$_big/.worktrees/wt1" 'find . -name x'
_case allow "$HOME/projects/small" 'find . -name x'
_case allow "$_big/src" 'find /tmp -name x'
_case allow "$_big/src" 'cd ~/projects/small && find . -name x'
_case allow "$HOME" 'fd foo src'
_case allow "$HOME" 'fd foo --base-directory projects/small'

echo '# not a find'
_case allow "$HOME" 'git log --find-renames --stat'
_case allow "$HOME" 'grep -rn find .'
_case allow "$HOME" 'echo "find / -name x"'
_case allow "$HOME" "git commit -m 'gate: find / is blocked'"
_case allow "$HOME" 'command -v find'
_case allow "$HOME" 'which fd'
_case allow "$HOME" 'man find'
_case allow "$HOME" 'cat <<EOF
find / -name x
EOF'
_case allow "$HOME" "echo 'unbalanced"
_case allow "$HOME" 'ls ~'

echo "pass $_pass, fail $_fail"
test "$_fail" -eq 0
