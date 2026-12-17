#!/bin/sh
#
# tests/head-autoland.sh [BIN] — `head-status autoland` lands each
# child whose branch moved, no agent: its commits replace head's for its
# ticket (a subject naming none gets the child's), an unmoved child is
# left alone, a dirty head is skipped, a conflict leaves the child off
# head and wakes nobody: recorded on the child (land dim), its rerere
# note queued for the child's next turn (head-status note, once per
# chat, gone once it lands), retried after the pass's others land and
# landed by a resolution rerere recorded, only the new commits of a child
# head holds are picked onto its tip (whatever siblings built on it) and
# its note's commands, run as written, land any conflict of its own, a
# child whose slug names no ticket tells its agent once, no ping, a run overlapping one
# that lands keeps the landings recorded. Temp repo, HOME and
# LOCAL_CONFIG; notify and wt-tell faked; no origin remote until the
# push checks (a local bare one): a pre-push hook's fix commit is
# folded into head's tip and gets one more push, one already on head
# counts as the commit before it (no orphan) and the restack folds it,
# a refused push shows NOT PUSHED until restack retries it.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(cd "$(mktemp -d /tmp/hld.XXXX)" && pwd -P)"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
export HOME="$_t/home" LOCAL_CONFIG="$_t/cfg" XDG_CACHE_HOME="$_t/cache" \
  FAKE="$_t/fake"
mkdir -p "$HOME" "$LOCAL_CONFIG/worktrees" "$FAKE/bin"
export PATH="$FAKE/bin:$_bin:$PATH"
printf '#!/bin/sh\nexit 1\n' > "$FAKE/bin/gh"
cat > "$FAKE/bin/notify" <<'EOF2'
#!/bin/sh
printf '%s|' "$NOTIFY_CLASS" "$NOTIFY_REF" "$PWD" "$@" >> "$FAKE/notify"
echo >> "$FAKE/notify"
# $RACE (a head): another autoland there runs to its end meanwhile.
test -z "${RACE:-}" || (cd "$RACE" && RACE= head-status autoland 2>/dev/null)
EOF2
cat > "$FAKE/bin/wt-tell" <<'EOF2'
#!/bin/sh
printf '%s|' "$@" >> "$FAKE/tell"; echo >> "$FAKE/tell"
EOF2
chmod +x "$FAKE/bin/"*
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath \
  GIT_CONFIG_VALUE_0=/dev/null GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t \
  GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

_fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; _fail=1; fi; }

_r="$_t/app"
git init -q -b main "$_r"
mkdir -p "$_r/.jrb" "$HOME"  # no load check: its hook answers clean
printf '#!/bin/sh\ntest "$1" = head-check || exit 1\n' > "$_r/.jrb/wt-hook"
chmod +x "$_r/.jrb/wt-hook"
trust-digest "$_r/.jrb/wt-hook" >> "$HOME/..dev.digests"
printf '.jrb\n' >> "$_r/.git/info/exclude"
export HEAD_STATUS_GATE_WAIT=1 HEAD_STATUS_CHECK_FG=1
printf 'one\ntwo\nthree\n' > "$_r/a.txt"
git -C "$_r" add a.txt
git -C "$_r" commit -q -m init
git -C "$_r" update-ref refs/remotes/origin/main main
git -C "$_r" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
git -C "$_r" worktree add -q -b feat/me/abc-1-head "$_r/.worktrees/abc-1-head"
_h="$_r/.worktrees/abc-1-head"
printf 'abc-1-head\n' > "$LOCAL_CONFIG/worktrees/app.head"
_base="$(git -C "$_h" rev-parse HEAD)"

child() {  # slug, file, line, subject: a child's commit off $_base
  test -d "$_r/.worktrees/$1" || {
    git -C "$_r" worktree add -q -b "fix/me/$1" "$_r/.worktrees/$1" "$_base"
    printf '%s\n' "$1" >> "$LOCAL_CONFIG/worktrees/app.children"; }
  printf '%s\n' "$3" > "$_r/.worktrees/$1/$2"
  git -C "$_r/.worktrees/$1" add "$2"
  git -C "$_r/.worktrees/$1" commit -q -m "$4"
}
land() { (cd "$_h" && head-status autoland) > "$_t/out" 2> "$_t/err"; }
tip() { git -C "$_h" rev-parse HEAD; }
subjs() { git -C "$_h" log --format=%s "$_base"..HEAD; }
lines() { test -f "$FAKE/$1" && wc -l < "$FAKE/$1" | tr -d ' ' || echo 0; }

child abc-2-alpha a.txt 'alpha' 'feat(alpha): rewrite a (ABC-2)'
land
check 'a moved child lands on head, no agent' \
  'test "$(tip)" = "$(git -C "$_r/.worktrees/abc-2-alpha" rev-parse HEAD)" &&
   test "$(cat "$_h/a.txt")" = alpha &&
   grep -q "^head-status autoland abc-1-head: landed abc-2-alpha" "$_t/err"'
_was="$(tip)"
land
check 'an unmoved child: nothing moves' 'test "$(tip)" = "$_was"'
(cd "$_h" && head-status --view) > "$_t/ov" 2>/dev/null
check 'the overview: head moved by autoland, it is ready to try' \
  'head -1 "$_t/ov" | grep -q "moved 0m ago (autoland); 1 ready to try, 0 more"'

child abc-3-beta b.txt 'beta' 'wip: no ticket in this subject'
land
check 'a subject naming no ticket lands with the child ticket' \
  'test "$(git -C "$_h" log -1 --format=%s)" = \
     "wip: no ticket in this subject (ABC-3)" && test "$(cat "$_h/b.txt")" = beta'

child abc-2-alpha a2.txt 'more' 'feat(alpha): and a2 (ABC-2)'
land
check "a child's new commit replaces head's copy of its ticket, the rest kept" \
  'test "$(subjs | grep -c ABC-2)" = 2 && test "$(subjs | grep -c ABC-3)" = 1 &&
   test "$(cat "$_h/a2.txt")" = more && test "$(subjs | wc -l | tr -d " ")" = 3'
git -C "$_r/.worktrees/abc-2-alpha" reset -q --hard HEAD~1
land
check 'one dropped from its branch is dropped from head' \
  'test ! -f "$_h/a2.txt" && test "$(subjs | grep -c ABC-2)" = 1'

child abc-4-gamma a.txt 'gamma' 'feat(gamma): also rewrite a (ABC-4)'
_was="$(tip)"
_g="$_r/.worktrees/abc-4-gamma"
land
land
(cd "$_h" && head-status --view abc-4) > "$_t/ov" 2>/dev/null
check 'a conflict leaves head and the child off it' \
  'test "$(tip)" = "$_was" && grep -q "conflict in .*: a.txt" "$_t/ov"'
check 'it wakes nobody: no ping, no tell' \
  'test "$(lines notify)" = 0 && test "$(lines tell)" = 0'
_j="$XDG_CACHE_HOME/head-status/app/.landed-abc-1-head.json"
check 'it is recorded on the child: commit, files, head tip' \
  'jq -e --arg g "$(git -C "$_g" rev-parse HEAD)" --arg h "$_was" \
     ".[\"abc-4-gamma\"] | .bad == \$g and .sha == \$g and
      .files == [\"a.txt\"] and .head_tip == \$h" "$_j" > /dev/null'
(cd "$_g" && head-status note --chat c1) > "$_t/n1"
(cd "$_g" && head-status note --chat c1) > "$_t/n2"
(cd "$_g" && head-status note --chat c2) > "$_t/n3"
check "its note waits for the child's next turn: rerere, once per chat" \
  'grep -q "rerere.enabled=true rebase" "$_t/n1" && grep -q a.txt "$_t/n1" &&
   test ! -s "$_t/n2" && test -s "$_t/n3"'
printf '{"session_id":"c3","cwd":"%s"}' "$_g" \
  | head-status note --hook > "$_t/n4"
check 'the prompt hook gives it, from the chat cwd' \
  'grep -q "rerere.enabled=true rebase" "$_t/n4"'
printf '%s\n' "$(git -C "$_g" rev-parse HEAD)" | WT_REF_ROWS="$_t/rows" \
  sh -c "printf 'r4\tx\tabc-4-gamma\tapp\t\t\t\t\tchild:abc-1-head\t\t\t$_g\n' \
    > $_t/rows; echo r4 | wt-dim-land" > "$_t/dim"
check 'the land dim shows it: wls land.state:conflict' \
  'grep -q "^r4	.*\"state\": \"conflict\"" "$_t/dim" &&
   grep -q "\"head\": \"abc-1-head\"" "$_t/dim"'

git -C "$_r" worktree add -q --detach "$_t/scratch" "$_was"
git -C "$_t/scratch" -c rerere.enabled=true cherry-pick \
  "$(git -C "$_g" rev-parse HEAD)" > /dev/null 2>&1
echo 'alpha gamma' > "$_t/scratch/a.txt"
git -C "$_t/scratch" add a.txt
git -C "$_t/scratch" -c rerere.enabled=true commit -q --no-edit \
  > /dev/null 2>&1
git -C "$_r" worktree remove --force "$_t/scratch"
land
check 'its resolution, recorded by rerere, lands the retried conflict' \
  'test "$(cat "$_h/a.txt")" = "alpha gamma" && test "$(tip)" != "$_was" &&
   test "$(lines notify)" = 0'
(cd "$_g" && head-status note --chat c9) > "$_t/n5"
check 'and its note is gone once it lands' 'test ! -s "$_t/n5"'

git -C "$_r" worktree add -q -b fix/me/abc-9-qa "$_r/.worktrees/abc-9-qa" \
  "$_base"
printf 'abc-9-qa\n' >> "$LOCAL_CONFIG/worktrees/app.children"
printf 'q\n' > "$_r/.worktrees/abc-9-qa/c.txt"
git -C "$_r/.worktrees/abc-9-qa" add c.txt
git -C "$_r/.worktrees/abc-9-qa" commit -q -m 'feat(qa): c is q (ABC-9)'
land
child abc-10-pa c.txt 'p' 'feat(pa): c is p (ABC-10)'
git -C "$_r/.worktrees/abc-9-qa" rm -q c.txt
printf 'q\n' > "$_r/.worktrees/abc-9-qa/d.txt"
git -C "$_r/.worktrees/abc-9-qa" add d.txt
git -C "$_r/.worktrees/abc-9-qa" commit -q --amend -m 'feat(qa): d is q (ABC-9)'
land
check "a conflict is retried once the pass's others landed" \
  'test "$(cat "$_h/c.txt")" = p && test "$(cat "$_h/d.txt")" = q &&
   ! jq -e ".[\"abc-10-pa\"].bad" "$_j" > /dev/null'

_was="$(tip)"
rm "$XDG_CACHE_HOME/head-status/app/.landed-abc-1-head.json"
child abc-6-eps e.txt 'eps' 'feat(eps): add e (ABC-6)'
land
check 'first run on a head with commits: records tips, moves nothing' \
  'test "$(tip)" = "$_was" && test ! -f "$_h/e.txt" &&
   grep -q abc-6-eps "$XDG_CACHE_HOME/head-status/app/.landed-abc-1-head.json"'
child abc-6-eps e.txt 'eps2' 'feat(eps): e again (ABC-6)'

git -C "$_r" worktree add -q -b misc "$_r/.worktrees/misc" "$_base"
printf 'misc\n' >> "$LOCAL_CONFIG/worktrees/app.children"
land
land
check 'a child whose slug names no ticket tells its agent once, no ping' \
  'test "$(lines notify)" = 0 && test "$(lines tell)" = 1 &&
   grep -q "/misc|land:abc-1-head:misc:noticket||.*misc names no ticket" \
     "$FAKE/tell"'
gsed -i '/^misc$/d' "$LOCAL_CONFIG/worktrees/app.children"

echo dirty > "$_h/a.txt"
child abc-5-delta d.txt 'delta' 'feat(delta): add d (ABC-5)'
_was="$(tip)"
land
check 'a dirty head is skipped' 'test "$(tip)" = "$_was"'
git -C "$_h" checkout -q -- a.txt
land
check 'clean again: every moved child lands in one move' \
  'test -f "$_h/d.txt" && test -f "$_h/e.txt" &&
   test "$(git -C "$_h" reflog -1 --format=%gs feat/me/abc-1-head)" = \
     "head-status autoland"'

# Overlapping runs (sync forks one a minute): one lands while the
# other, flagging a conflict, still computes.
git -C "$_r" worktree add -q -b feat/me/abc-20-head "$_r/.worktrees/abc-20-head" \
  "$_base"
mv "$LOCAL_CONFIG/worktrees/app.children" "$_t/children"
printf 'abc-20-head\n' > "$LOCAL_CONFIG/worktrees/app.head"
child abc-21-iota a.txt 'iota' 'feat(iota): rewrite a (ABC-21)'
child abc-22-kappa a.txt 'kappa' 'feat(kappa): rewrite a too (ABC-22)'
(cd "$_r/.worktrees/abc-20-head" && RACE="$PWD" head-status autoland) \
  2> /dev/null
(cd "$_r/.worktrees/abc-20-head" && head-status --view) > "$_t/ov" 2>/dev/null
check 'a run overlapping one that lands keeps it counted on head' \
  'test "$(cat "$_r/.worktrees/abc-20-head/a.txt")" = iota &&
   head -1 "$_t/ov" | grep -q "1 ready to try, 0 more on head$"'
printf 'abc-1-head\n' > "$LOCAL_CONFIG/worktrees/app.head"
cp "$_t/children" "$LOCAL_CONFIG/worktrees/app.children"

# A child already on head gains commits, later children having built on
# its first ones (RAS-294). Each case its own head.
newhead() {  # slug: a head of its own, no children
  git -C "$_r" worktree add -q -b "feat/me/$1" "$_r/.worktrees/$1" "$_base"
  printf '%s\n' "$1" > "$LOCAL_CONFIG/worktrees/app.head"
  : > "$LOCAL_CONFIG/worktrees/app.children"
  _h="$_r/.worktrees/$1"
  _j="$XDG_CACHE_HOME/head-status/app/.landed-$1.json"
}
sib() {  # slug, message: what head's worktree holds, as slug's commit
  git -C "$_r" worktree add -q -b "fix/me/$1" "$_r/.worktrees/$1" "$(tip)"
  printf '%s\n' "$1" >> "$LOCAL_CONFIG/worktrees/app.children"
  (cd "$_h" && git diff HEAD) | git -C "$_r/.worktrees/$1" apply --index
  git -C "$_h" checkout -q -- .
  git -C "$_r/.worktrees/$1" commit -q -m "$2"
  git -C "$_h" merge -q --ff-only "fix/me/$1"
  jq --arg s "$1" --arg t "$(tip)" '.[$s] = {tip: $t}' "$_j" > "$_t/j" &&
    cp "$_t/j" "$_j"
}
ten() { gsed "${1:-}" <<'TEN'
l1
l2
l3
l4
l5
l6
l7
l8
l9
l10
TEN
}
steps() {  # child dir, fix: run the commands its note quotes, as written
  (cd "$1" && head-status note) > "$_t/note"
  grep -o '`[^`]*`' "$_t/note" | tr -d '`' > "$_t/cmds"
  _d="$(grep -o '/tmp/land-[0-9a-f]*' "$_t/cmds" | head -1)"
  (cd "$1" && eval "$(grep 'worktree add' "$_t/cmds")" &&
    { eval "$(grep 'cherry-pick' "$_t/cmds")"; (cd "$_d" && eval "$2"); } &&
    eval "$(grep 'update-ref' "$_t/cmds")") > "$_t/steps" 2>&1
}

newhead abc-30-head
child abc-31-lam n.txt "$(ten)" 'feat(lam): create n (ABC-31)'
land
_a="$_r/.worktrees/abc-31-lam"
_a1="$(git -C "$_a" rev-parse HEAD)"
ten 's/l9/l9 sib/' > "$_h/n.txt"
sib abc-32-mu 'feat(mu): edit n (ABC-32)'
_was="$(tip)"
child abc-31-lam n.txt "$(ten 's/l1$/l1 more/')" 'fix(lam): n again (ABC-31)'
land
check "a child's new commit lands on a file it created and a sibling edits" \
  'grep -q "^l1 more" "$_h/n.txt" && grep -q "l9 sib" "$_h/n.txt" &&
   test "$(git -C "$_h" rev-parse HEAD^)" = "$_was"'
git -C "$_a" commit -q --allow-empty -m 'style: prettier (pre-push)'
echo fixed > "$_a/o.txt"; git -C "$_a" add o.txt
git -C "$_a" commit -q --amend -m 'style: prettier (pre-push)'
echo s > "$_h/s.txt"; git -C "$_h" add s.txt
sib abc-33-nu 'feat(nu): add s (ABC-33)'
land
check "a hook's fix landing alone stays its child's, not the sibling's below" \
  'test "$(git -C "$_h" log -1 --format=%s)" = \
     "style: prettier (pre-push) (ABC-31)" && test -f "$_h/o.txt"'
child abc-31-lam p.txt p 'feat(lam): add p (ABC-31)'
_was="$(tip)"
land
check 'and the next commit still lands on top' \
  'test "$(git -C "$_h" rev-parse HEAD^)" = "$_was" && test -f "$_h/p.txt"'
git -C "$_r" worktree add -q --detach "$_t/nb" "$_base"
echo nb > "$_t/nb/nb.txt"; git -C "$_t/nb" add nb.txt
git -C "$_t/nb" commit -q -m 'base moves'
git -C "$_a" rebase -q "$(git -C "$_t/nb" rev-parse HEAD)" 2> /dev/null
git -C "$_r" update-ref refs/remotes/origin/main \
  "$(git -C "$_t/nb" rev-parse HEAD)"
child abc-31-lam q.txt q 'feat(lam): add q (ABC-31)'
_was="$(tip)"
land
check 'rebased on a newer base, its patches the same: only the new one' \
  'test "$(git -C "$_h" rev-parse HEAD^)" = "$_was" && test -f "$_h/q.txt"'
git -C "$_r" update-ref refs/remotes/origin/main main

# Content: a sibling built on what the child then changes elsewhere.
newhead abc-40-head
child abc-41-xi m.txt "$(ten)" 'feat(xi): create m (ABC-41)'
child abc-41-xi m.txt "$(ten 's/l8/l8 xi/')" 'feat(xi): l8 (ABC-41)'
land
ten 's/l8/l8 xi omi/' > "$_h/m.txt"
sib abc-42-omi 'feat(omi): l8 too (ABC-42)'
_was="$(tip)"
child abc-41-xi m.txt "$(ten 's/l8/l8 xi/;s/l2/l2 xi/')" 'fix(xi): l2 (ABC-41)'
land
check "the same where the sibling's edit is a content conflict" \
  'grep -q "l8 xi omi" "$_h/m.txt" && grep -q "l2 xi" "$_h/m.txt" &&
   test "$(git -C "$_h" rev-parse HEAD^)" = "$_was"'

# A real content conflict of its own new commit, after a clean one.
_x="$_r/.worktrees/abc-41-xi"
child abc-41-xi r.txt r 'feat(xi): add r (ABC-41)'
child abc-41-xi m.txt "$(ten 's/l8/l8 XI/;s/l2/l2 xi/')" 'fix(xi): XI (ABC-41)'
_was="$(tip)"
land
check 'a conflict names the new commit, never the sibling' \
  'test "$(tip)" = "$_was" && jq -e --arg g "$(git -C "$_x" rev-parse HEAD)" \
     ".[\"abc-41-xi\"].sha == \$g" "$_j" > /dev/null'
steps "$_x" 'ten "s/l8/l8 XI omi/;s/l2/l2 xi/" > m.txt; git add m.txt'
land
check "its note's commands, run as written, land it" \
  'grep -q "l8 XI omi" "$_h/m.txt" && test -f "$_h/r.txt"'

# Modify/delete: rerere records none, the note's way still works.
git -C "$_h" rm -q m.txt
sib abc-43-pi 'refactor(pi): drop m (ABC-43)'
child abc-41-xi m.txt "$(ten 's/l8/l8 XI/;s/l2/l2 new/')" 'fix(xi): new (ABC-41)'
land
check 'a sibling deleted the file: a conflict, in that file' \
  'jq -e ".[\"abc-41-xi\"].files == [\"m.txt\"]" "$_j" > /dev/null'
steps "$_x" 'git rm -q m.txt; echo new > moved.txt; git add moved.txt'
land
check "resolved by the note's commands, the edit moved to another file" \
  'test ! -f "$_h/m.txt" && test "$(cat "$_h/moved.txt")" = new &&
   jq -e ".[\"abc-41-xi\"].bad == null" "$_j" > /dev/null'
child abc-41-xi m.txt "$(ten 's/l8/l8 XI/;s/l2/l2 newer/')" 'fix(xi): er (ABC-41)'
land
steps "$_x" 'git rm -q m.txt'
land
child abc-41-xi t.txt t 'feat(xi): add t (ABC-41)'
_was="$(tip)"
land
check 'one resolved to nothing is remembered: the next lands on top' \
  'test -f "$_h/t.txt" && test "$(git -C "$_h" rev-parse HEAD^)" = "$_was"'

# An amended first commit a sibling builds on: the note's way out.
newhead abc-50-head
child abc-51-rho u.txt "$(ten)" 'feat(rho): create u (ABC-51)'
land
ten 's/l9/l9 sib/' > "$_h/u.txt"
sib abc-52-sig 'feat(sig): edit u (ABC-52)'
_p="$_r/.worktrees/abc-51-rho"
ten 's/l1$/l1 amended/' > "$_p/u.txt"
git -C "$_p" commit -q -a --amend --no-edit
_was="$(tip)"
land
(cd "$_p" && head-status note) > "$_t/note"
grep -o '`[^`]*`' "$_t/note" | tr -d '`' > "$_t/note.cmds"
grep 'reset --soft' "$_t/note.cmds" > "$_t/cmds"
check 'amended under a sibling: head keeps, the note says how to land it' \
  'test "$(tip)" = "$_was" && test -s "$_t/cmds" &&
   ! grep -q "your commit" "$_t/note"'
echo wip > "$_p/wip.txt"
git -C "$_p" add wip.txt  # work in progress, staged
(cd "$_p" && eval "$(grep 'merge-base' "$_t/note.cmds")" &&
  eval "$(cat "$_t/cmds")" &&
  git commit -q -m 'fix(rho): amended (ABC-51)') > "$_t/steps" 2>&1
land
check 'and that lands it, the sibling kept' \
  'grep -q "l1 amended" "$_h/u.txt" && grep -q "l9 sib" "$_h/u.txt" &&
   test -f "$_h/wip.txt" && test -n "$(git -C "$_p" branch --show-current)"'

# Parked past its ship word: its land-fix ref lands the same tip.
newhead abc-100-head
mkdir -p "$(dirname "$_j")"; echo '{}' > "$_j"
echo sib > "$_h/y.txt"; git -C "$_h" add y.txt
sib abc-102-ome 'feat(ome): add y (ABC-102)'
child abc-101-psi y.txt psi 'feat(psi): add y too (ABC-101)'
_k="$_r/.worktrees/abc-101-psi"
_g="$(git -C "$_k" rev-parse HEAD)"
_was="$(tip)"
jq --arg g "$_g" --arg h "$_was" --argjson n "$(($(date +%s) - 60))" \
  '.["abc-101-psi"] = {parked: true, bad: $g, base: "main", since: $n,
     why: "conflict on main in psi: y.txt", files: ["y.txt"],
     key: $g[:11], told: $n, told_tip: $g,
     conflict: {sha: $g, short: $g[:11], subj: "feat(psi): add y too",
                files: ["y.txt"], on: $h}}' "$_j" > "$_t/j" && cp "$_t/j" "$_j"
printf '{"open":[{"number":101,"headRefName":"fix/me/abc-101-psi",%s}],%s}' \
  '"state":"OPEN","isDraft":false' '"prs":{}' \
  > "$XDG_CACHE_HOME/head-status/app/.prs.json"
land
check 'parked at its tip, no land-fix ref: left off head' \
  'test "$(tip)" = "$_was"'
(cd "$_k" && head-status note) > "$_t/note"
check 'past its ship word, its work order is the land-fix ref alone' \
  'grep -q "refs/land-fix/$_g" "$_t/note" &&
   ! grep -q "rerere.enabled=true rebase" "$_t/note" &&
   ! grep -q "force-with-lease" "$_t/note"'
git -C "$_r" worktree add -q --detach "$_t/bogus" "$_base"
echo bogus > "$_t/bogus/y.txt"; git -C "$_t/bogus" add y.txt
git -C "$_t/bogus" commit -q -m bogus
_f="$(git -C "$_t/bogus" rev-parse HEAD)"
git -C "$_r" update-ref "refs/land-fix/$_g" "$_f"
_n="$(lines tell)"
land
land
check 'a land-fix that still conflicts: tried once, the child told once' \
  'test "$(tip)" = "$_was" && test "$(lines tell)" = $((_n + 1)) &&
   jq -e --arg f "$_f" ".[\"abc-101-psi\"].tried == \$f" "$_j" > /dev/null'
steps "$_k" 'echo resolved > y.txt; git add y.txt'
land
check 'a newer land-fix lands the same tip, no push' \
  'test "$(cat "$_h/y.txt")" = resolved && test "$(tip)" != "$_was" &&
   test "$(git -C "$_k" rev-parse HEAD)" = "$_g" &&
   jq -e --arg g "$_g" ".[\"abc-101-psi\"].tip == \$g" "$_j" > /dev/null'
rm -f "$XDG_CACHE_HOME/head-status/app/.prs.json"

# A head that lost a commit of the child gets the whole child again.
newhead abc-60-head
child abc-61-tau v.txt v 'feat(tau): add v (ABC-61)'
land
git -C "$_h" reset -q --hard "$_base"
echo w > "$_h/w2.txt"; git -C "$_h" add w2.txt
sib abc-62-ups 'feat(ups): add w2 (ABC-62)'
child abc-61-tau v2.txt v2 'feat(tau): add v2 (ABC-61)'
land
check 'head lost its first commit: all of the child lands, not the new one' \
  'test -f "$_h/v.txt" && test -f "$_h/v2.txt" && test -f "$_h/w2.txt"'

# A rebase that only shifts the context of a landed commit.
newhead abc-70-head
child abc-71-phi a.txt "$(printf 'one\ntwo\nthree\nfour')" 'feat(phi): four (ABC-71)'
land
printf 'one\ntwo\nthree\nfour sib\n' > "$_h/a.txt"
sib abc-72-chi 'feat(chi): four too (ABC-72)'
_p="$_r/.worktrees/abc-71-phi"
git -C "$_t/nb" checkout -q "$_base"
printf 'ONE\ntwo\nthree\n' > "$_t/nb/a.txt"
git -C "$_t/nb" commit -q -a -m 'base moves one'
_nb="$(git -C "$_t/nb" rev-parse HEAD)"
git -C "$_r" update-ref refs/remotes/origin/main "$_nb"
git -C "$_p" rebase -q "$_nb" 2> /dev/null
child abc-71-phi phi.txt p 'feat(phi): add phi (ABC-71)'
_was="$(tip)"
land
check 'rebased where base changed the lines beside its own: only the new one' \
  'test "$(git -C "$_h" rev-parse HEAD^)" = "$_was" && test -f "$_h/phi.txt"'
git -C "$_r" update-ref refs/remotes/origin/main main

# An amend of whitespace only is an amend.
newhead abc-80-head
child abc-81-psi w.py "$(printf 'if a:\n    b()\n    c()')" 'feat(psi): w (ABC-81)'
land
_p="$_r/.worktrees/abc-81-psi"
printf 'if a:\n    b()\nc()\n' > "$_p/w.py"
git -C "$_p" commit -q -a --amend --no-edit
child abc-81-psi z.txt z 'feat(psi): z (ABC-81)'
land
check 'a whitespace-only amend with a new commit on top lands both' \
  'grep -q "^c()" "$_h/w.py" && test -f "$_h/z.txt"'

# A landing taken back for its load errors: the next one only adds.
newhead abc-90-head
child abc-91-om n.txt "$(ten)" 'feat(om): n (ABC-91)'
land
ten 's/l9/l9 sib/' > "$_h/n.txt"
sib abc-92-al 'feat(al): n (ABC-92)'
_was="$(tip)"
child abc-91-om bad.txt b 'feat(om): bad (ABC-91)'
land
python3 -B - "$_bin/head-status" "$_h" "$_was" "$(tip)" <<'PY' > /dev/null
import sys, importlib.machinery as m, importlib.util as u
l = m.SourceFileLoader('hs', sys.argv[1])
h = u.module_from_spec(u.spec_from_loader('hs', l))
l.exec_module(h)
h.unland('app', 'abc-90-head', sys.argv[2], 'feat/me/abc-90-head',
         *sys.argv[3:5], ['abc-91-om'], ['x.txt(1,1): e'], 'x')
PY
check 'a landing taken back leaves head as it was' 'test "$(tip)" = "$_was"'
child abc-91-om good.txt g 'fix(om): good (ABC-91)'
land
check "its fix lands with it, the sibling's commit untouched" \
  'test -f "$_h/bad.txt" && test -f "$_h/good.txt" &&
   test "$(git -C "$_h" rev-parse HEAD~2)" = "$_was"'

_h="$_r/.worktrees/abc-1-head"
printf 'abc-1-head\n' > "$LOCAL_CONFIG/worktrees/app.head"
cp "$_t/children" "$LOCAL_CONFIG/worktrees/app.children"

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
export GIT_CONFIG_VALUE_0="$_t/hooks" PUSH_REFUSE="$_t/refuse"
remote() { git -C "$_r" rev-parse refs/remotes/origin/feat/me/abc-1-head; }

child abc-7-zeta z.txt 'unformatted' 'feat(zeta): add z (ABC-7)'
land
check "a hook's fix is folded into head's tip and pushed with one more push" \
  'grep -q "pushed with the pre-push hook.s fix folded" "$_t/err" &&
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
(cd "$_h" && head-status --view) > "$_t/ov" 2>/dev/null
check 'a hook fix on head: the overview names it' \
  'grep -q "^HOOK FIXES ON HEAD: 1 pre-push commits" "$_t/ov"'
(cd "$_h" && head-status restack --auto)
check 'the restack folds it into the commit before, keeps the rest, pushes' \
  'test "$(git -C "$_h" log -1 --format=%s)" = "feat(zeta): add w (ABC-7)" &&
   test "$(git -C "$_h" rev-parse HEAD^)" = "$_pre" &&
   test "$(git -C "$_h" show HEAD:w.txt)" = formatted &&
   test "$(tip)" = "$(remote)"'
(cd "$_h" && head-status --view) > "$_t/ov" 2>/dev/null
check 'then the overview has no hook fix line' \
  '! grep -q "^HOOK FIXES ON HEAD" "$_t/ov"'

touch "$_t/refuse"
child abc-8-eta y.txt 'eta' 'feat(eta): add y (ABC-8)'
land
(cd "$_h" && head-status --view) > "$_t/ov" 2>/dev/null
check 'a refused push says so and stays in the overview' \
  'grep -q ", push failed" "$_t/err" && test "$(tip)" != "$(remote)" &&
   grep -q "^NOT PUSHED: head .*push failed: pre-push: lint found \
problems; retries every minute" "$_t/ov"'
(cd "$_h" && head-status restack --auto)
check 'a retry still refused keeps head unpushed' \
  'test "$(tip)" != "$(remote)"'
rm "$_t/refuse"
(cd "$_h" && head-status restack --auto)
(cd "$_h" && head-status --view) > "$_t/ov" 2>/dev/null
check 'the next restack pushes it and NOT PUSHED is gone' \
  'test "$(tip)" = "$(remote)" && ! grep -q "^NOT PUSHED" "$_t/ov"'

exit "$_fail"
