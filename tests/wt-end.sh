#!/bin/sh
#
# tests/wt-end.sh [BIN] — `wt done`, `wt cancel`, `wt rm` and `wt
# retire` end a unit: after them no source `wt ls` builds units from
# (its worktree, its live session, its rows in tmux-revive's saved
# list) holds it. Temp repo and LOCAL_CONFIG; tmux, Linear, gh and the
# other neighbours are fakes. A session is up while $FAKE/up-<name>
# holds its path.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(mktemp -d /tmp/wend.XXXX)"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
unset TMUX TMUX_PANE CLAUDECODE
export LOCAL_CONFIG="$_t/cfg" FAKE="$_t/fake" TMUX_TMPDIR="$_t/s"
mkdir -p "$LOCAL_CONFIG/worktrees" "$FAKE/bin" "$TMUX_TMPDIR"
for c in tmux notif notify tsp docker-slot wt-tell lin \
  tmux-session-name-from-path jrb-hook gh fzf; do
  printf '#!/bin/sh\necho "%s $*" >> "$FAKE/calls"\n' "$c" \
    > "$FAKE/bin/$c"
  chmod +x "$FAKE/bin/$c"
done
echo 'exit 1' >> "$FAKE/bin/lin"
echo 'exit 1' >> "$FAKE/bin/wt-tell"
echo 'basename "$1"' >> "$FAKE/bin/tmux-session-name-from-path"
cat >> "$FAKE/bin/tmux" <<'X'
for a; do case "$a" in =*) s="${a#=}" ;; esac; done
case "$1" in
  has-session) test -f "$FAKE/up-$s" ;;
  display-message) test -n "${s:-}" && cat "$FAKE/up-$s" 2>/dev/null ;;
  kill-session) rm -f "$FAKE/up-$s" ;;
esac
X
export PATH="$FAKE/bin:$_bin:$PATH"
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath \
  GIT_CONFIG_VALUE_0=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t \
  GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

_fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; _fail=1; fi; }

git init -q --bare -b main "$_t/origin.git"
git clone -q "$_t/origin.git" "$_t/app" 2>/dev/null
_r="$_t/app"
git -C "$_r" commit -q --allow-empty -m init
git -C "$_r" push -q origin HEAD:main 2>/dev/null
for s in done1 cancel1 rm1; do
  git -C "$_r" worktree add -q -b "fix/jrb/$s" "$_r/.worktrees/$s"
done
_of="$LOCAL_CONFIG/worktrees/app"
printf '%s\n' '# IN PROGRESS' fix/jrb/done1 fix/jrb/cancel1 fix/jrb/rm1 \
  fix/jrb/gone1 > "$_of"
_sv="$LOCAL_CONFIG/tmux-revive.saved"
for s in done1 cancel1 rm1 gone1 gone2 keep; do
  printf '%s\tcli\t%s\ts-%s\t-\t1\n' "$s" "$_r/.worktrees/$s" "$s"
done > "$_sv"
printf 'notes\t-\t%s\t-\t-\t1\n' "$_t/notes" >> "$_sv"
printf 'app\tcli\t%s\ts-app\t-\t1\n' "$_r" >> "$_sv"
echo "$_r/.worktrees/gone1" > "$FAKE/up-gone1"
echo "$_r/.worktrees/gone2" > "$FAKE/up-gone2"
echo "$_r" > "$FAKE/up-app"

wt_() { (cd "$_r" && wt "$@") 2>>"$_t/err"; }
saved() { cut -f1 "$_sv" | grep -qx "$1"; }

wt_ done fix/jrb/done1
wt_ cancel fix/jrb/cancel1
wt_ rm fix/jrb/rm1
check 'done, cancel, rm: their saved rows go' \
  '! saved done1 && ! saved cancel1 && ! saved rm1'
check 'other saved rows stay' 'saved keep && saved app && saved notes'

wt_ retire fix/jrb/gone1 Done
check 'retire, worktree gone: off the board' '! grep -qx fix/jrb/gone1 "$_of"'
check 'its saved rows go' '! saved gone1'
check 'its session still up ends' '! test -f "$FAKE/up-gone1"'

wt_ done fix/jrb/gone2
check 'done, no worktree or row, session up: it ends' \
  '! test -f "$FAKE/up-gone2" && ! saved gone2'
check 'and says so' 'grep -q "ended gone2" "$_t/err"'

check 'rm of a name that was never a worktree: refused' \
  '! wt_ rm notes && saved notes'
check 'the main checkout session never ends' \
  '! wt_ rm app && test -f "$FAKE/up-app" && saved app'

# A detached checkout: `wt rm .` from it, stdin closed (as `wd wt`
# runs it), removes it by its dir, never opening the picker.
git -C "$_r" worktree add -q --detach "$_r/.worktrees/det1"
git -C "$_r" branch -q keepme
printf '%s\n' '' det1 '' >> "$_of"
_blanks="$(grep -cx '' "$_of")"
(cd "$_r/.worktrees/det1" && timeout 10 wt rm . </dev/null) \
  2>>"$_t/err"
check 'detached rm .: no picker, its row goes' \
  '! grep -qx det1 "$_of" && ! grep -q "fzf" "$FAKE/calls"'
check 'blank board slots stay' \
  'test "$(grep -cx "" "$_of")" = "$_blanks"'
check 'registry says DETACHED' \
  'grep -q "^det1	DETACHED	" "$LOCAL_CONFIG/worktrees/app.registry"'
_i=0; while test -d "$_r/.worktrees/det1" && test $_i -lt 50; do
  sleep 0.1; _i=$((_i + 1)); done
check 'its dir goes, no branch deleted' \
  '! test -d "$_r/.worktrees/det1" && git -C "$_r" rev-parse -q \
  --verify refs/heads/keepme >/dev/null'

exit "$_fail"
