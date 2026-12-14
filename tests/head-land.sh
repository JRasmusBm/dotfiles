#!/bin/sh
#
# tests/head-land.sh [BIN] — `head-status land <sha>`, run in a child:
# fast-forwards head, replays a pick prepared on an older tip, bounces
# a conflict with head's tip and the files (the second bounce names
# the overlapping tickets, and the overview shows a HOTSPOT), refuses
# a commit naming no ticket or a ticket no live child owns, and a
# dirty head worktree, and queues two lands on one lock. Temp repo,
# HOME and LOCAL_CONFIG; no origin remote until the push checks (a
# local bare one, gh faked): a pre-push hook's fix commit is folded
# into head's tip and gets one more push, one already on head counts as
# the commit before it (no orphan) and the restack folds it, a refused
# push shows NOT PUSHED until restack retries it.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(cd "$(mktemp -d /tmp/hld.XXXX)" && pwd -P)"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
export HOME="$_t/home" LOCAL_CONFIG="$_t/cfg" XDG_CACHE_HOME="$_t/cache"
mkdir -p "$HOME" "$LOCAL_CONFIG/worktrees"
export PATH="$_bin:$PATH"
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath \
  GIT_CONFIG_VALUE_0=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t \
  GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

_fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; _fail=1; fi; }

_r="$_t/app"
git init -q -b main "$_r"
printf 'one\ntwo\nthree\n' > "$_r/a.txt"
git -C "$_r" add a.txt
git -C "$_r" commit -q -m init
git -C "$_r" update-ref refs/remotes/origin/main main
git -C "$_r" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
git -C "$_r" worktree add -q -b feat/me/abc-1-head "$_r/.worktrees/abc-1-head"
_h="$_r/.worktrees/abc-1-head"
printf 'abc-1-head\n' > "$LOCAL_CONFIG/worktrees/app.heads"
_base="$(git -C "$_h" rev-parse HEAD)"

child() {  # slug, file, line, subject: a child's pick off $_base
  git -C "$_r" worktree add -q -b "fix/me/$1" "$_r/.worktrees/$1" "$_base"
  printf '%s\tabc-1-head\n' "$1" >> "$LOCAL_CONFIG/worktrees/app.children"
  printf '%s\n' "$3" > "$_r/.worktrees/$1/$2"
  git -C "$_r/.worktrees/$1" add "$2"
  git -C "$_r/.worktrees/$1" commit -q -m "$4"
}
land() { (cd "$_r/.worktrees/$1" && head-status land HEAD) \
  > "$_t/out" 2> "$_t/err"; }
tip() { git -C "$_h" rev-parse HEAD; }

child abc-2-alpha a.txt 'alpha' 'feat(alpha): rewrite a (ABC-2)'
land abc-2-alpha
check 'a pick off head tip fast-forwards head' \
  'test "$(tip)" = "$(git -C "$_r/.worktrees/abc-2-alpha" rev-parse HEAD)"'
check 'it prints the landed sha' 'grep -q "^landed " "$_t/out"'
check 'head worktree is reset to it' 'test "$(cat "$_h/a.txt")" = alpha'

child abc-9-bare n.txt 'n' 'wip: no ticket here'
_was="$(tip)"
land abc-9-bare; _rc=$?
check 'a commit naming no ticket is refused and head left alone' \
  'test $_rc -ne 0 && test "$(tip)" = "$_was" &&
   grep -q "no ticket in .*wip: no ticket here" "$_t/err"'
sed -i '' '/^abc-9-bare	/d' "$LOCAL_CONFIG/worktrees/app.children"

child abc-10-other o.txt 'o' 'feat(other): a ticket nobody holds (QRS-1)'
_was="$(tip)"
land abc-10-other; _rc=$?
check 'a commit naming a ticket no live child owns is refused' \
  'test $_rc -ne 0 && test "$(tip)" = "$_was" &&
   grep -q "no live child owns QRS-1: the restack would drop it" "$_t/err"'
sed -i '' '/^abc-10-other	/d' "$LOCAL_CONFIG/worktrees/app.children"

child abc-3-beta b.txt 'beta' 'feat(beta): add b (ABC-3)'
land abc-3-beta
check 'a pick off an older tip replays onto head' \
  'test "$(cat "$_h/b.txt")" = beta && test "$(cat "$_h/a.txt")" = alpha'
check 'the replay keeps its subject on top of head' \
  'test "$(git -C "$_h" log -1 --format=%s)" = "feat(beta): add b (ABC-3)"'

child abc-4-gamma a.txt 'gamma' 'feat(gamma): also rewrite a (ABC-4)'
_was="$(tip)"
land abc-4-gamma; _rc=$?
check 'a conflict exits 1 and leaves head' \
  'test "$_rc" = 1 && test "$(tip)" = "$_was"'
check 'it names head tip and the files' \
  'grep -q "head is now $_was" "$_t/err" && grep -q "^files: a.txt" "$_t/err"'
check 'the first bounce is no hotspot' '! grep -q hotspot "$_t/err"'
land abc-4-gamma
check 'the second bounce names the overlapping ticket' \
  'grep -q "hotspot: .*overlaps ABC-2" "$_t/err"'
(cd "$_h" && head-status) > "$_t/ov"
check 'the overview shows the hotspot, no agent cue' \
  'grep -q "^HOTSPOT ABC-4: bounced 2× landing, overlaps ABC-2" "$_t/ov" &&
   ! grep -q "^JUDGMENT DUE" "$_t/ov"'

echo dirty > "$_h/a.txt"
child abc-5-delta d.txt 'delta' 'feat(delta): add d (ABC-5)'
_was="$(tip)"
land abc-5-delta; _rc=$?
check 'a dirty head worktree refuses and leaves head' \
  'test "$_rc" != 0 && test "$(tip)" = "$_was" &&
   grep -q "uncommitted changes" "$_t/err"'
git -C "$_h" checkout -q -- a.txt

child abc-6-eps e.txt 'eps' 'feat(eps): add e (ABC-6)'
(cd "$_r/.worktrees/abc-5-delta" && head-status land HEAD) \
  > "$_t/o5" 2>&1 &
(cd "$_r/.worktrees/abc-6-eps" && head-status land HEAD) > "$_t/o6" 2>&1
wait
check 'two lands at once both land, one after the other' \
  'grep -q "^landed" "$_t/o5" && grep -q "^landed" "$_t/o6" &&
   test -f "$_h/d.txt" && test -f "$_h/e.txt" &&
   test "$(git -C "$_h" rev-list --count "$_base"..HEAD)" = 4'

# Pushes: an origin, and a pre-push hook like a formatter's: it fixes
# a file marked "unformatted", commits the fix and stops the push.
git init -q --bare "$_t/origin.git"
git -C "$_r" remote add origin "$_t/origin.git"
git -C "$_h" push -q origin feat/me/abc-1-head
mkdir "$_t/hooks"
cat > "$_t/hooks/pre-push" <<'HOOK'
#!/bin/sh
unset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE
test -f "$PUSH_REFUSE" && { echo "pre-push: lint found problems" >&2
  echo "pre-push: refused (git push --no-verify skips these checks)" >&2
  exit 1; }
_bad="$(grep -l unformatted -- *.txt 2>/dev/null)"
test -z "$_bad" && exit 0
sed -i.bak s/unformatted/formatted/ $_bad && rm -f ./*.bak
git add $_bad && git commit -q --no-verify -m "style: prettier (pre-push)"
echo "pre-push: formatted, push again" >&2
exit 1
HOOK
chmod +x "$_t/hooks/pre-push"
mkdir "$_t/bin" && printf '#!/bin/sh\nexit 1\n' > "$_t/bin/gh"
chmod +x "$_t/bin/gh" && PATH="$_t/bin:$PATH"  # no real gh call
export GIT_CONFIG_VALUE_0="$_t/hooks" PUSH_REFUSE="$_t/refuse"
remote() { git -C "$_r" rev-parse refs/remotes/origin/feat/me/abc-1-head; }

child abc-7-zeta z.txt 'unformatted' 'feat(zeta): add z (ABC-7)'
land abc-7-zeta
check "a hook's fix is folded into head's tip and pushed with one more push" \
  'grep -q "pushed with the pre-push hook.s fix folded" "$_t/out" &&
   test "$(cat "$_h/z.txt")" = formatted && test "$(tip)" = "$(remote)" &&
   test "$(git -C "$_h" log -1 --format=%s)" = "feat(zeta): add z (ABC-7)" &&
   ! git -C "$_h" log --format=%s main..HEAD | grep -q pre-push'

# A hook's fix already on head (pushed before the fold existed).
_pre="$(tip)"
echo 'unformatted' > "$_h/w.txt"
git -C "$_h" add w.txt
git -C "$_h" commit -q --no-verify -m "feat(zeta): add w (ABC-7)"
echo 'formatted' > "$_h/w.txt"
git -C "$_h" commit -q --no-verify -am "style: prettier (pre-push)"
git -C "$_h" push -q --no-verify origin feat/me/abc-1-head
(cd "$_h" && head-status) > "$_t/ov" 2>/dev/null
check 'a hook fix on head: the overview names it' \
  'grep -q "^HOOK FIXES ON HEAD: 1 pre-push commits" "$_t/ov"'
(cd "$_h" && head-status restack)
check 'the restack folds it into the commit before, keeps the rest, pushes' \
  'test "$(git -C "$_h" log -1 --format=%s)" = "feat(zeta): add w (ABC-7)" &&
   test "$(git -C "$_h" rev-parse HEAD^)" = "$_pre" &&
   test "$(git -C "$_h" show HEAD:w.txt)" = formatted &&
   test "$(tip)" = "$(remote)"'
(cd "$_h" && head-status) > "$_t/ov" 2>/dev/null
check 'then the overview has no hook fix line' \
  '! grep -q "^HOOK FIXES ON HEAD" "$_t/ov"'

touch "$_t/refuse"
child abc-8-eta y.txt 'eta' 'feat(eta): add y (ABC-8)'
land abc-8-eta
(cd "$_h" && head-status) > "$_t/ov" 2>/dev/null
check 'a refused push says so and stays in the overview' \
  'grep -q ", push failed" "$_t/out" && test "$(tip)" != "$(remote)" &&
   grep -q "^NOT PUSHED: head .*push failed: pre-push: lint found \
problems; retries every minute" "$_t/ov"'
(cd "$_h" && head-status restack)
check 'a retry still refused keeps head unpushed' \
  'test "$(tip)" != "$(remote)"'
rm "$_t/refuse"
(cd "$_h" && head-status restack)
(cd "$_h" && head-status) > "$_t/ov" 2>/dev/null
check 'the next restack pushes it and NOT PUSHED is gone' \
  'test "$(tip)" = "$(remote)" && ! grep -q "^NOT PUSHED" "$_t/ov"'

exit "$_fail"
