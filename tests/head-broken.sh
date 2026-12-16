#!/bin/sh
#
# tests/head-broken.sh [BIN] — `head-status broken <ticket>` with no
# why finds it from head's stack logs, offline: the commit that wrote
# an error's file:line, a name one child uses and another removes (the
# remover the clash), a module one child imports and another deletes;
# with no ticket it only undoes a restack (head-restack-after.sh), so
# with none to undo it refuses, a number no live child has included.
# Acting pulls the child's commits off head, records the tip that was
# on head broken (land dim, card, -a), tells it once and queues its
# note; autoland skips it until its tip moves, then lands it; a tip
# already past head's is only pulled off, then lands; `unbroken`
# clears it. When a later commit on head leans on
# it: reverts stacked, else the lines of its the error points at
# reverted, else its own diff to the error's files reverse-applied
# (one that conflicts kept, never restored), else head as is with a
# brief, still recorded and told; a way that leaves a name it removes
# in use is skipped. With a stack running, head's restart is read:
# new errors at its lines revert those next, others move head back.
# Its fix lands on top of its reverts; restack keeps a needed revert
# and squashes a free commit with all its reverts, partial ones too.
# Under a second on a head of 150 commits. Temp repo, HOME and
# LOCAL_CONFIG; dev, tmux and wt-tell faked.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(cd "$(mktemp -d /tmp/hbr.XXXX)" && pwd -P)"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
export HOME="$_t/home" LOCAL_CONFIG="$_t/cfg" XDG_CACHE_HOME="$_t/cache" \
  FAKE="$_t/fake"
mkdir -p "$HOME" "$LOCAL_CONFIG/worktrees" "$FAKE/bin"
export PATH="$FAKE/bin:$_bin:$PATH"
printf '#!/bin/sh\nexit 1\n' > "$FAKE/bin/gh"
cat > "$FAKE/bin/tmux" <<'EOF2'
#!/bin/sh
test "$1" = list-panes && cat "$FAKE/panes" 2>/dev/null
exit 0
EOF2
cat > "$FAKE/bin/dev" <<'EOF2'
#!/bin/sh
test "$1" = ls && { echo 'SESSION TAG CMD PATH LOG'
  cat "$FAKE/devls" 2>/dev/null; }
if test "$1" = restart; then
  log="$(awk '{print $NF}' "$FAKE/devls" | head -1)"
  n="$(ls "$FAKE"/after.* 2>/dev/null | sort | head -1)"
  if test -n "$n"; then cat "$n" > "$log"; rm "$n"; else echo up > "$log"; fi
fi
exit 0
EOF2
cat > "$FAKE/bin/wt-tell" <<'EOF2'
#!/bin/sh
printf '%s|' "$CLAUDE_MSG_FROM" "$@" >> "$FAKE/tell"; echo >> "$FAKE/tell"
echo "sent: $2"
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
mkdir -p "$_r/src"
printf 'export const FooSchema = z.object({});\nexport const Bar = 1;\n' \
  > "$_r/src/types.ts"
printf 'export const g = 1;\n' > "$_r/src/gone.ts"
git -C "$_r" add .
git -C "$_r" commit -q -m init
git -C "$_r" update-ref refs/remotes/origin/main main
git -C "$_r" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
git -C "$_r" worktree add -q -b feat/me/abc-1-head "$_r/.worktrees/abc-1-head"
_h="$_r/.worktrees/abc-1-head"
printf 'abc-1-head\n' > "$LOCAL_CONFIG/worktrees/app.head"
_base="$(git -C "$_h" rev-parse HEAD)"

wt() { printf '%s' "$_r/.worktrees/$1"; }
new() {  # slug: a child off $_base
  git -C "$_r" worktree add -q -b "fix/me/$1" "$(wt "$1")" "$_base"
  printf '%s\n' "$1" >> "$LOCAL_CONFIG/worktrees/app.children"
}
put() {  # slug, file, content, subject
  mkdir -p "$(dirname "$(wt "$1")/$2")"
  printf '%s\n' "$3" > "$(wt "$1")/$2"
  git -C "$(wt "$1")" add -A
  git -C "$(wt "$1")" commit -q -m "$4"
}
new abc-2-rm
printf 'export const Bar = 1;\n' > "$(wt abc-2-rm)/src/types.ts"
git -C "$(wt abc-2-rm)" commit -qam 'refactor(schema): drop FooSchema (ABC-2)'
new abc-3-use
put abc-3-use src/post.ts "import { z } from 'zod';
export const Post = z.object({
  ...FooSchema.shape,
});" 'feat(post): staff posts as the operator (ABC-3)'
new abc-4-del
git -C "$(wt abc-4-del)" rm -q src/gone.ts
git -C "$(wt abc-4-del)" commit -qm 'chore: drop the old helper (ABC-4)'
new abc-5-imp
put abc-5-imp src/imp.ts "import { g } from './gone';" \
  'feat(imp): reuse g (ABC-5)'
new abc-6-inv
put abc-6-inv src/invoice.ts 'export const total = 0;
export const footer = total.toFixed();' \
  'feat(invoice): invoice totals in the footer (ABC-6)'
new abc-7-bulk
i=1
while test $i -le 145; do
  put abc-7-bulk "bulk/f$i.txt" "filler $i" "chore(bulk): filler $i (ABC-7)"
  i=$((i + 1))
done
for s in abc-2-rm abc-3-use abc-4-del abc-5-imp abc-6-inv abc-7-bulk; do
  git -C "$_h" cherry-pick "$_base..fix/me/$s" > /dev/null
done
(cd "$_h" && head-status autoland) 2> /dev/null
_j="$XDG_CACHE_HOME/head-status/app/.landed-abc-1-head.json"
check 'fixture: 150 commits on head, every child recorded landed' \
  'test "$(git -C "$_h" rev-list --count "$_base"..HEAD)" = 150 &&
   test "$(jq "[.[] | select(.tip)] | length" "$_j")" = 6'

mkdir -p "$_h/.jrb/logs" "$_h/backend"
logs() { printf 's1 be yarn %s %s\n' "$_h/backend" "$_h/.jrb/logs/be.log" \
  > "$FAKE/devls"; cat > "$_h/.jrb/logs/be.log"; }
br() { (cd "$_h" && head-status broken "$@") > "$_t/out" 2> "$_t/err"; }

logs <<EOF2
ERROR FooSchema is not defined {
  "errorStack": [
    "ReferenceError: FooSchema is not defined",
    "    at <anonymous> ($_h/src/post.ts:3:6)",
    "    at x ($_h/node_modules/zod/index.js:1:1)"
  ]
}
EOF2
_start="$(python3 -c 'import time; print(time.time())')"
br -n 3
_took="$(python3 -c "import time; print(time.time() - $_start)")"
check 'no why: blame + name, the remover named as the clash' \
  'tail -1 "$_t/out" | grep "^would pull ABC-3 off head: " |
   grep -q "src/post.ts:3: .* uses FooSchema, which ABC-2 .* removes"'
check 'under a second on a 150-commit head' \
  'python3 -c "import sys; sys.exit($_took >= 1)"'
check '-n changes nothing' \
  'test "$(git -C "$_h" rev-list --count "$_base"..HEAD)" = 150 &&
   test ! -f "$FAKE/tell"'

logs <<EOF2
ReferenceError: FooSchema is not defined
EOF2
br -n 3
check 'no why, a name alone: the remover named' \
  'tail -1 "$_t/out" | grep -q "^would pull ABC-3 .*which ABC-2"'

logs <<EOF2
Error: Cannot find module './gone'
EOF2
br -n 5
check 'no why, a module one child deletes: the deleter named' \
  'tail -1 "$_t/out" | grep -q "^would pull ABC-5 .*ABC-4"'

logs <<EOF2
2026-12-15T10:00:00Z TypeError: total.toFixed is not a function
    at footer ($_h/src/invoice.ts:2:28)
EOF2
br -n 6
check 'no why, a stack frame alone: the line it wrote' \
  'tail -1 "$_t/out" | grep -q "^would pull ABC-6 .*src/invoice.ts:2"'

: > "$FAKE/devls"
put abc-6-inv src/invoice.ts 'export const total = 1;' \
  'fix(invoice): one (ABC-6)'
(cd "$_h" && head-status autoland) 2> /dev/null
br
check 'no ticket and no restack to undo: refused, nothing pulled' \
  'grep -q "no restack to undo" "$_t/err" &&
   test "$(git -C "$_h" rev-list --count "$_base"..HEAD)" = 151 &&
   test ! -f "$FAKE/tell"'

logs <<EOF2
ReferenceError: FooSchema is not defined
    at <anonymous> ($_h/src/post.ts:3:6)
EOF2
_t3="$(git -C "$(wt abc-3-use)" rev-parse HEAD)"
_was="$(git -C "$_h" rev-parse HEAD)"
br 3
check 'no why: it pulls the child off head, the why from its logs' \
  'grep -q "^ABC-3: pulled 1 commits off head" "$_t/out" &&
   ! git -C "$_h" log --format=%s "$_base"..HEAD | grep -q ABC-3 &&
   test ! -f "$_h/src/post.ts" &&
   test "$(git -C "$_h" rev-list --count "$_base"..HEAD)" = 150'
check 'recorded broken: why, clash, head tip, its tip' \
  'jq -e --arg c "$_t3" --arg h "$_was" ".[\"abc-3-use\"] | .broken and
     .bad == \$c and .head_tip == \$h and (.clash | startswith(\"ABC-2 \"))
     and (.reason | test(\"FooSchema\")) and .tip == null" "$_j" > /dev/null'
_k="heads-broken:$(date +%F):$(printf %s "$_t3" | cut -c1-11)"
_k="$_k:$(printf %s "$_was" | cut -c1-11)"
check 'told once: heads broken (jrb), key heads-broken:<day>:<tip>:<head>' \
  'test "$(wc -l < "$FAKE/tell" | tr -d " ")" = 1 &&
   grep -qF "heads broken (jrb)|$(wt abc-3-use)|$_k||" "$FAKE/tell" &&
   grep -q "ABC-2.*own branch, off origin/main" "$FAKE/tell" &&
   grep -q "^ABC-3: sent" "$_t/out"'
_dim() { printf 'r1\n' | WT_REF_ROWS="$_t/rows3" head-status dim; }
_dim11() { printf 'r1\n' | WT_REF_ROWS="$_t/rows11" head-status dim; }
awk -F'\t' -v p="$(wt abc-3-use)" 'BEGIN { OFS = "\t"
  print "r1", "", "", "", "", "", "", "", "", "", "", p }' > "$_t/rows3"
awk -F'\t' -v p="$(wt abc-11-pay)" 'BEGIN { OFS = "\t"
  print "r1", "", "", "", "", "", "", "", "", "", "", p }' > "$_t/rows11"
check 'the land dim: state broken' \
  '_dim | grep -q "\"state\": \"broken\""'
(cd "$_h" && head-status --view -a) > "$_t/ov" 2> /dev/null
(cd "$_h" && head-status --view abc-3) > "$_t/card" 2> /dev/null
check 'the overview (-a) and its card say broken' \
  'grep -q "ABC-3 .*\[broken\]" "$_t/ov" &&
   grep -q "not on head: broken: .*FooSchema" "$_t/card"'
(cd "$(wt abc-3-use)" && head-status note --chat c1) > "$_t/n1"
(cd "$(wt abc-3-use)" && HEAD_STATUS_NOTE_SEEN=1 \
  head-status note --chat c2) > "$_t/n2"
(cd "$(wt abc-3-use)" && head-status note --chat c2) > "$_t/n3"
check "its note: queued for a chat, none where the tell said it" \
  'grep -q "^heads broken: head abc-1-head broke" "$_t/n1" &&
   test ! -s "$_t/n2" && test ! -s "$_t/n3"'

_was="$(git -C "$_h" rev-parse HEAD)"
(cd "$_h" && head-status autoland) 2> /dev/null
check 'autoland skips it while its tip stands' \
  'test "$(git -C "$_h" rev-parse HEAD)" = "$_was"'
put abc-3-use src/post.ts 'export const Post = 1;' 'fix(post): no spread (ABC-3)'
(cd "$_h" && head-status autoland) 2> /dev/null
check 'its tip moved: autoland lands it, broken clears' \
  'test "$(cat "$_h/src/post.ts")" = "export const Post = 1;" &&
   _dim | grep -q "\"state\": \"on\""'

(cd "$_h" && head-status broken 5 'imports ./gone, which ABC-4 deletes') \
  > "$_t/out" 2>&1
check 'a bare number and a why: that child, that why' \
  'test ! -f "$_h/src/imp.ts" && jq -e ".[\"abc-5-imp\"] | .broken and
     .reason == \"imports ./gone, which ABC-4 deletes\"" "$_j" > /dev/null'
(cd "$_h" && head-status unbroken ABC-5) > "$_t/out" 2>&1
(cd "$_h" && head-status autoland) 2> /dev/null
check 'unbroken: the next autoland lands it' \
  'grep -q "^ABC-5: unbroken" "$_t/out" && test -f "$_h/src/imp.ts"'
(cd "$_h" && head-status broken 5 'still imports ./gone') > "$_t/out" 2>&1
check 'unbroken, the same tip blamed again the same day: a new tell key' \
  'test "$(grep -F "|$(wt abc-5-imp)|" "$FAKE/tell" | cut -d"|" -f3 |
     sort -u | wc -l | tr -d " ")" = 2'

new abc-8-idle
mkdir -p "$(wt abc-8-idle)/.jrb"
printf '# ABC-8: Checkout totals footer rounding\nWhat: x\n' \
  > "$(wt abc-8-idle)/.jrb/doc.md"
: > "$FAKE/devls"
br checkout rounding wrong
(cd "$_h" && head-status broken 8 'rounds wrong') > "$_t/o8" 2>&1
check 'a child with no commits on head: no suspect, nothing pulled or told' \
  '! grep -q "ABC-8" "$_t/out" &&
   grep -q "ABC-8 has no commits on head; nothing to pull off" "$_t/o8" &&
   test "$(jq ".[\"abc-8-idle\"]" "$_j")" = null &&
   ! grep -q abc-8-idle "$FAKE/tell"'

put abc-6-inv src/invoice.ts 'export const total = 2;' \
  'fix(invoice): two (ABC-6)'
(cd "$_h" && head-status broken 6 'footer crashes') > "$_t/out" 2>&1
(cd "$_h" && head-status autoland) 2> /dev/null
check 'its tip past the one on head: pulled off, not marked, it lands' \
  'grep -q "^ABC-6: pulled 2 commits .*newer tip .* next autoland" \
     "$_t/out" && ! grep -q abc-6-inv "$FAKE/tell" &&
   test "$(cat "$_h/src/invoice.ts")" = "export const total = 2;" &&
   jq -e ".[\"abc-6-inv\"] | .broken | not" "$_j" > /dev/null'

new abc-9-cfg
put abc-9-cfg src/cfg.ts "export const Baz = { name: 'x' };" \
  'feat(cfg): cfg (ABC-9)'
put abc-9-cfg src/cfg.ts "export const Qux = { label: 'x' };" \
  'refactor(cfg): Qux, a label (ABC-9)'
new abc-10-show
put abc-10-show src/show.ts "import { Baz } from './base';
export const show = (u) => u.name + Baz;" 'feat(show): show names (ABC-10)'
(cd "$_h" && head-status autoland) 2> /dev/null
logs <<EOF2
TypeError: Cannot read properties of undefined (reading 'name')
EOF2
br -n 10
check "reading 'x' names a property, not a removed name: no name clash" \
  'grep -q "^would pull ABC-10 " "$_t/out" && ! grep -q "removes" "$_t/out"'
logs <<EOF2
ReferenceError: Baz is not defined
EOF2
br -n 10
check 'a child adding then renaming a name is no remover of it' \
  'grep -q "^would pull ABC-10 " "$_t/out" && ! grep -q "removes Baz" "$_t/out"'

br -n 404 on settings
check 'a number no live child has: a why, not a ticket' \
  '! grep -q "no live child" "$_t/err" && grep -q "no restack to undo" "$_t/err"'

# Head's copy of a later child's commit can depend on the blamed one
# (a rerere-resolved landing): ABC-12's tweak and untweak of pay.ts,
# ABC-14's edit of other.ts, both committed on head by hand.
new abc-11-pay
put abc-11-pay src/pay.ts 'export const a = 1;
export const P = FooSchema;
export const c = 3;' 'feat(pay): pay with the schema (ABC-11)'
new abc-12-tw
put abc-12-tw src/tw.ts 'export const tw = 1;' 'feat(tw): tw (ABC-12)'
new abc-13-ot
mkdir -p "$(wt abc-13-ot)/src"
printf 'export const P2 = FooSchema;\n' > "$(wt abc-13-ot)/src/pay2.ts"
printf 'o1 line one\no2 line two\no3 line three\n' \
  > "$(wt abc-13-ot)/src/other.ts"
git -C "$(wt abc-13-ot)" add -A
git -C "$(wt abc-13-ot)" commit -qm 'feat(pay2): pay2 and other (ABC-13)'
new abc-14-ed
put abc-14-ed src/ed.ts 'export const ed = 1;' 'feat(ed): ed (ABC-14)'
new abc-15-st
put abc-15-st src/st.ts 'export const st = FooSchema;' \
  'feat(st): st (ABC-15)'
new abc-16-dep
put abc-16-dep src/dep.ts 'export const dep = 1;' 'feat(dep): dep (ABC-16)'
(cd "$_h" && head-status autoland) 2> /dev/null
hand() {  # file, content, subject: a commit on head itself
  printf '%s\n' "$2" > "$_h/$1"
  git -C "$_h" add "$1"
  git -C "$_h" commit -qm "$3"
}
hand src/pay.ts 'export const a = 1;
export const P = FooSchema;
export const c = 4;' 'fix(tw): tweak pay (ABC-12)'
hand src/pay.ts 'export const a = 1;
export const P = FooSchema;
export const c = 3;' 'fix(tw): untweak pay (ABC-12)'
hand src/other.ts 'o1 line one
o2 line two
o3 line THREE' 'fix(ed): shout three (ABC-14)'
hand src/st.ts 'export const st = FooSchema; // dep' 'fix(dep): note (ABC-16)'

logs <<EOF2
ReferenceError: FooSchema is not defined
    at <anonymous> ($_h/src/pay.ts:2:6)
EOF2
: > "$FAKE/tell"
_t11="$(git -C "$(wt abc-11-pay)" rev-parse HEAD)"
br 11
check 'a later commit needs it: reverts of its commits stacked on head' \
  'grep -q "^ABC-11: stacked reverts of its 1 commits on head.*without ABC-11" \
     "$_t/out" && test ! -f "$_h/src/pay.ts" &&
   git -C "$_h" log -1 --format=%s | grep -qx \
     "Revert \"feat(pay): pay with the schema (ABC-11)\" (ABC-11)" &&
   test "$(git -C "$_h" log --format=%s "$_base"..HEAD | grep -c ABC-12)" = 3'
check 'recorded broken, told it reverts sit on head' \
  'jq -e ".[\"abc-11-pay\"] | .broken and (.off | test(\"stacked reverts\"))" \
     "$_j" > /dev/null &&
   grep -q "Code stacked reverts of your 1 commits on head" "$FAKE/tell"'

logs <<EOF2
ReferenceError: FooSchema is not defined
    at <anonymous> ($_h/src/pay2.ts:1:6)
EOF2
br 13
check 'even its revert conflicts: the line it added the error points at' \
  'grep -q "^ABC-13: reverted its lines at src/pay2.ts:1 on head" \
     "$_t/out" && test ! -s "$_h/src/pay2.ts" &&
   test "$(tail -1 "$_h/src/other.ts")" = "o3 line THREE" &&
   git -C "$_h" log -1 --format=%s | grep -q "in src/pay2.ts:1 (ABC-13)$"'

: > "$FAKE/devls"
: > "$FAKE/tell"
_was="$(git -C "$_h" rev-parse HEAD)"
br 15 'st breaks'
check 'nothing applies: head as is, still recorded broken, told, a brief' \
  'test "$(git -C "$_h" rev-parse HEAD)" = "$_was" &&
   grep -q "^ABC-15: head left as is: without ABC-15" "$_t/out" &&
   jq -e ".[\"abc-15-st\"] | .broken and .off == \"\"" "$_j" > /dev/null &&
   grep -q "could not take your commits off head" "$FAKE/tell" &&
   grep -q "^ABC-15: sent" "$_t/out" &&
   test "$(tail -1 "$_t/out")" = "$_h/.jrb/broken-brief.txt" &&
   grep -q "could not take it off" "$_h/.jrb/broken-brief.txt" &&
   test "$(awk "length > 80" "$_h/.jrb/broken-brief.txt" | wc -l)" -eq 0'

put abc-11-pay src/pay.ts 'export const a = 1;
export const c = 3;' 'fix(pay): no schema (ABC-11)'
(cd "$_h" && head-status autoland) 2> /dev/null
check 'its fix lands on top, the later child stays put' \
  'test "$(cat "$_h/src/pay.ts")" = "export const a = 1;
export const c = 3;" &&
   test "$(git -C "$_h" log --format=%s "$_base"..HEAD | grep -c ABC-12)" = 3 &&
   git -C "$_h" log -1 --format=%s | grep -qx "fix(pay): no schema (ABC-11)" &&
   _dim11 | grep -q "\"state\": \"on\""'

new abc-17-fr
put abc-17-fr src/fr.ts 'export const fr = 1;' 'feat(fr): fr (ABC-17)'
(cd "$_h" && head-status autoland) 2> /dev/null
git -C "$_h" revert --no-edit HEAD > /dev/null
git -C "$_h" commit -q --amend -m 'Revert "feat(fr): fr (ABC-17)" (ABC-17)'
git -C "$_r" rm -q src/gone.ts
git -C "$_r" commit -qm 'chore: drop the old helper (ABC-4) (#4)'
git -C "$_r" update-ref refs/remotes/origin/main main
_tree="$(git -C "$_h" rev-parse HEAD^{tree})"
(cd "$_h" && head-status restack --auto) 2> /dev/null
_s="$(git -C "$_h" log --format=%s origin/main..HEAD)"
check 'restack: a needed revert replays, kept; a free pair goes, same tree' \
  'test "$(git -C "$_h" rev-parse HEAD^{tree})" = "$_tree" &&
   printf "%s\n" "$_s" | grep -qx \
     "Revert \"feat(pay): pay with the schema (ABC-11)\" (ABC-11)" &&
   printf "%s\n" "$_s" | grep -q "in src/pay2.ts:1 (ABC-13)$" &&
   ! printf "%s\n" "$_s" | grep -q "ABC-17" &&
   ! printf "%s\n" "$_s" | grep -q "drop the old helper"'

# The file tier: r.ts conflicts (a later head commit edits next to
# its line) and stays as head has it; s.ts gets its own change undone.
printf 'r1\nr2\nr3\nr4\nr5\n' > "$_r/src/r.ts"
printf 's1\ns2\ns3\n' > "$_r/src/s.ts"
git -C "$_r" add src/r.ts src/s.ts
git -C "$_r" commit -qm 'chore: r and s'
git -C "$_r" update-ref refs/remotes/origin/main main
git -C "$_h" merge -q --no-edit origin/main
git -C "$_r" worktree add -q -b fix/me/abc-18-rs "$(wt abc-18-rs)" main
printf 'abc-18-rs\n' >> "$LOCAL_CONFIG/worktrees/app.children"
printf 'r1\nr2\nr3\nr4\nR5\n' > "$(wt abc-18-rs)/src/r.ts"
printf 's1\ns2\nS3\n' > "$(wt abc-18-rs)/src/s.ts"
put abc-18-rs src/o18.ts 'o18' 'feat(rs): r and s (ABC-18)'
(cd "$_h" && head-status autoland) 2> /dev/null
hand src/r.ts 'R1
r2
r3
R4
R5' 'fix(rs): r1 and r4 (ABC-16)'
logs <<EOF2
TypeError: Nope18 is not a function
    at <anonymous> ($_h/src/r.ts:1:1)
    at <anonymous> ($_h/src/s.ts:1:1)
EOF2
br 18
check 'file tier: its own change undone, a conflicting file kept as is' \
  'grep -q "^ABC-18: reverted its changes to src/s.ts on head" "$_t/out" &&
   test "$(cat "$_h/src/s.ts")" = "s1
s2
s3" && test "$(cat "$_h/src/r.ts")" = "R1
r2
r3
R4
R5" && test -f "$_h/src/o18.ts"'

# A way that leaves a removed export imported is skipped.
new abc-20-lib
put abc-20-lib src/lib20.ts 'export const helper = 1;' 'feat(lib): lib (ABC-20)'
put abc-20-lib src/u20.ts 'export const u = Nope20;' 'feat(lib): u (ABC-20)'
new abc-21-use
put abc-21-use src/use21.ts "import { helper } from './lib20';" \
  'feat(use): use helper (ABC-21)'
(cd "$_h" && head-status autoland) 2> /dev/null
logs <<EOF2
ReferenceError: Nope20 is not defined
    at <anonymous> ($_h/src/u20.ts:1:18)
EOF2
br 20
check 'a removed export still imported: drop and reverts skipped, its line' \
  'grep -q "^ABC-20: reverted its lines at src/u20.ts:1 on head" "$_t/out" &&
   grep -q "would leave helper used at src/use21.ts:1" "$_t/out" &&
   test -f "$_h/src/lib20.ts" && test ! -s "$_h/src/u20.ts"'

# After moving head, its restarted stack is read: a new error at the
# child's next line reverts that too; one elsewhere moves head back.
export HEAD_STATUS_UP_QUIET=0.3 HEAD_STATUS_UP_WAIT=10
printf 's1\tbe\t%s\n' "$_h/backend" > "$FAKE/panes"
new abc-22-two
put abc-22-two src/m22.ts 'export const k = 1;
export const m = Gone1;
export const n = Gone2;' 'feat(two): m22 (ABC-22)'
(cd "$_h" && head-status autoland) 2> /dev/null
hand src/m22.ts 'export const k = 2;
export const m = Gone1;
export const n = Gone2;' 'fix(two): k (ABC-16)'
logs <<EOF2
ReferenceError: Gone1 is not defined
    at <anonymous> ($_h/src/m22.ts:2:18)
EOF2
cat > "$FAKE/after.1" <<EOF2
ReferenceError: Gone2 is not defined
    at <anonymous> ($_h/src/m22.ts:2:18)
EOF2
br 22
check 'restart: its next line erring is reverted too, head kept' \
  'grep -q "^ABC-22: reverted its lines at src/m22.ts:2 on head.*then its lines at src/m22.ts:2" \
     "$_t/out" && test "$(cat "$_h/src/m22.ts")" = "export const k = 2;" &&
   test "$(git -C "$_h" log --format=%s -2 | grep -c "Revert.*(ABC-22)")" = 2'

new abc-24-new
put abc-24-new src/n24.ts 'export const n24 = Nope24;' 'feat(n): n24 (ABC-24)'
(cd "$_h" && head-status autoland) 2> /dev/null
_was="$(git -C "$_h" rev-parse HEAD)"
logs <<EOF2
ReferenceError: Nope24 is not defined
    at <anonymous> ($_h/src/n24.ts:1:18)
EOF2
cat > "$FAKE/after.1" <<EOF2
TypeError: Boom is not a function
    at <anonymous> ($_h/src/types.ts:1:1)
EOF2
: > "$FAKE/tell"
br 24
check 'restart: a new error elsewhere moves head back, broken, a brief' \
  'test "$(git -C "$_h" rev-parse HEAD)" = "$_was" &&
   grep -q "^ABC-24: head moved back" "$_t/out" &&
   jq -e ".[\"abc-24-new\"] | .broken and .off == \"\"" "$_j" > /dev/null &&
   grep -q "could not take your commits off head" "$FAKE/tell" &&
   grep -q "Boom is not a function" "$_h/.jrb/broken-brief.txt"'

# A move that kept the stack running keeps its log: what it logged
# before is no reason now.
new abc-25-old
put abc-25-old src/o25.ts 'export const o25 = Nope25;' 'feat(o): o25 (ABC-25)'
logs <<EOF2
ReferenceError: OldNews is not defined
    at <anonymous> ($_h/src/types.ts:1:1)
EOF2
(cd "$_h" && head-status autoland) 2> "$_t/kept"
cat >> "$(awk '{print $NF}' "$FAKE/devls" | head -1)" <<EOF2
ReferenceError: Nope25 is not defined
    at <anonymous> ($_h/src/o25.ts:1:18)
EOF2
br 25 -n
check 'kept running: errors logged before the last move are skipped' \
  'grep -q "kept running" "$_t/kept" && grep -q Nope25 "$_t/out" &&
   ! grep -q OldNews "$_t/out"'
put abc-21-use src/o21.ts 'export const o21 = 1;' 'feat(use): o21 (ABC-21)'
(cd "$_h" && head-status autoland) 2> /dev/null
_log="$(awk '{print $NF}' "$FAKE/devls" | head -1)"
echo 'GET /health 200' >> "$_log"
br 25 -n
check 'a later move its process logs no error after clears none' \
  'grep -q Nope25 "$_t/out" && ! grep -q OldNews "$_t/out"'
cat > "$FAKE/after.1" <<EOF2
ReferenceError: OldNews is not defined
    at <anonymous> ($_h/src/types.ts:1:1)
EOF2
br 25
check 'an error logged before the last move is not new: it comes off' \
  'grep -q "^ABC-25: .*restarting" "$_t/out" &&
   ! grep -q "moved back" "$_t/out" && test ! -e "$_h/src/o25.ts"'
: > "$FAKE/panes"

# Restack squashes a commit with its partial and whole reverts.
new abc-27-pr
put abc-27-pr src/x27.ts 'x1
x2' 'feat(x): x27 (ABC-27)'
(cd "$_h" && head-status autoland) 2> /dev/null
hand src/x27.ts 'x2' 'Revert "feat(x): x27 (ABC-27)" in src/x27.ts:1 (ABC-27)'
git -C "$_h" rm -q src/x27.ts
git -C "$_h" commit -qm 'Revert "feat(x): x27 (ABC-27)" (ABC-27)'
printf 'export const n24 = Nope24;\n' > "$_r/src/n24.ts"
git -C "$_r" add src/n24.ts
git -C "$_r" commit -qm 'feat(n): n24 (ABC-24) (#24)'
git -C "$_r" update-ref refs/remotes/origin/main main
_tree="$(git -C "$_h" rev-parse HEAD^{tree})"
(cd "$_h" && head-status restack --auto) 2> /dev/null
check 'restack: a commit, its partial and whole revert go together' \
  'test "$(git -C "$_h" rev-parse HEAD^{tree})" = "$_tree" &&
   ! git -C "$_h" log --format=%s origin/main..HEAD | grep -q "ABC-27"'

exit $_fail
