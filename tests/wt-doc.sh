#!/bin/sh
#
# tests/wt-doc.sh [BIN] — RAS-108: `wt doc` opens a worktree's
# .jrb/doc.md (this one, or one named by branch, dir or `wt :`
# picker line), `wt doc path` prints it, and the `wt :` preview
# shows the doc's top. A fake nvim records what it opens. BIN
# defaults to this checkout's bin/.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_bin="${1:-$_root/bin}"
_t="$(cd "$(mktemp -d /tmp/wdoc.XXXX)" && pwd -P)"
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
unset TMUX TMUX_PANE CLAUDECODE
export LOCAL_CONFIG="$_t/cfg" FAKE="$_t/fake"
mkdir -p "$LOCAL_CONFIG/worktrees" "$FAKE/bin"
printf '#!/bin/sh\nprintf "%%s\\n" "$*" > "$FAKE/opened"
for a; do l="$a"; done; cp "$l" "$FAKE/seen"\n' > "$FAKE/bin/nvim"
printf '#!/bin/sh\nprintf "%%s\\n" "$*" > "$FAKE/browsed"\n' \
  > "$FAKE/bin/open"
chmod +x "$FAKE/bin/nvim" "$FAKE/bin/open"
export PATH="$FAKE/bin:$_bin:$PATH"
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.hooksPath \
  GIT_CONFIG_VALUE_0=/dev/null

_r="$_t/repo"
git init -q "$_r"
git -C "$_r" commit -q --allow-empty -m init
git -C "$_r" worktree add -q "$_r/.worktrees/abc-1" -b feat/x/abc-1
git -C "$_r" worktree add -q "$_r/.worktrees/abc-2" -b feat/x/abc-2
_w1="$_r/.worktrees/abc-1"
mkdir -p "$_w1/.jrb"
printf '# ABC-1: thing\nNow: testing the picker\n' > "$_w1/.jrb/doc.md"

_fail=0
check() { if eval "$2"; then echo "ok   $1"; else
  echo "FAIL $1"; _fail=1; fi; }

check "path: this worktree" \
  '[ "$(cd "$_w1" && wt doc path)" = "$_w1/.jrb/doc.md" ]'
check "path: another by branch" \
  '[ "$(cd "$_r" && wt doc path feat/x/abc-2)" = "$_r/.worktrees/abc-2/.jrb/doc.md" ]'

rm -f "$FAKE/opened"
(cd "$_w1/.jrb" && wt doc) </dev/null
check "open: this worktree, read-only" \
  '[ "$(cat "$FAKE/opened" 2>/dev/null)" = "-R $_w1/.jrb/doc.md" ]'

rm -f "$FAKE/opened"
(cd "$_r" && wt doc 'IN PROGRESS: feat/x/abc-1') </dev/null
check "open: from a picker line" \
  '[ "$(cat "$FAKE/opened" 2>/dev/null)" = "-R $_w1/.jrb/doc.md" ]'

rm -f "$FAKE/opened"
_err="$( (cd "$_r" && wt doc abc-2) </dev/null 2>&1)"
_rc=$?
check "no doc: says so, shows the preview, opens nothing" \
  '[ $_rc -ne 0 ] && [ ! -f "$FAKE/opened" ] &&
   echo "$_err" | grep -q "no doc yet" &&
   echo "$_err" | grep -q "^branch  feat/x/abc-2$"'

_err="$( (cd "$_r" && wt doc nope) </dev/null 2>&1)"
check "unknown worktree: says so" \
  'echo "$_err" | grep -q "no worktree nope"'

_pv="$(wt-preview "$_r" 'IN PROGRESS: feat/x/abc-1')"
check "preview: shows the doc top" \
  'echo "$_pv" | grep -q "^Now: testing the picker$"'

# A screenshot in it: wt doc renders the page and opens that.
_w2="$_r/.worktrees/abc-2"
mkdir -p "$_w2/.jrb/screenshots"
printf 'PNGDATA' > "$_w2/.jrb/screenshots/01-x.png"
printf '# ABC-2: page\nNow: shot\n\n## Tested\n- [x] it shows: ![the badge](screenshots/01-x.png)\n' \
  > "$_w2/.jrb/doc.md"
rm -f "$FAKE/opened" "$FAKE/browsed"
(cd "$_w2" && wt doc) </dev/null
check "screenshots: opens the rendered page, not nvim" \
  '[ "$(cat "$FAKE/browsed" 2>/dev/null)" = "$_w2/.jrb/doc.html" ] &&
   [ ! -f "$FAKE/opened" ]'
check "page: image inlined with its caption" \
  'grep -q "data:image/png;base64,$(printf PNGDATA | base64)" \
     "$_w2/.jrb/doc.html" && grep -q "<figcaption>the badge" \
     "$_w2/.jrb/doc.html"'
(cd "$_w2" && wt doc) </dev/null
check "page: logged to the artifacts ledger once" \
  '[ "$(grep -c "file://$_w2/.jrb/doc.html" \
     "$LOCAL_CONFIG/artifacts.tsv")" = 1 ]'

# A bare path, as agents write it: still the page, rest = caption.
printf '# ABC-2: page\nNow: shot\n\n## Tested\n- screenshots/01-x.png: the\n  badge ([]) shows\n' \
  > "$_w2/.jrb/doc.md"
rm -f "$FAKE/opened" "$FAKE/browsed"
(cd "$_w2" && wt doc) </dev/null
check "bare path: opens the page, image with the item as caption" \
  '[ -f "$FAKE/browsed" ] && [ ! -f "$FAKE/opened" ] &&
   grep -q "data:image/png;base64,$(printf PNGDATA | base64)" \
     "$_w2/.jrb/doc.html" &&
   grep -q "<figcaption>the badge (\[\]) shows" "$_w2/.jrb/doc.html"'

# Try it's numbered steps: an ordered list, Today after it a line.
printf '# ABC-2: page\nNow: shot\n\n## Try it\n/home\n1. click a\n2. see b\nToday: c\n' \
  > "$_w2/.jrb/doc.md"
doc-page "$_w2/.jrb/doc.md" >/dev/null
check "try it: steps render as an ordered list" \
  'tr -d "\n" < "$_w2/.jrb/doc.html" |
     grep -q "<ol><li>click a</li><li>see b</li></ol><p>Today: c</p>"'

# The original ask: a quote, its link clickable.
printf '# ABC-2: page\nNow: shot\n\n## Asked\n> make `it` *good*\n> please\nSam, https://x.test/a_b?c=1&d=2. And [the call](https://y.test/z)\n' \
  > "$_w2/.jrb/doc.md"
doc-page "$_w2/.jrb/doc.md" >/dev/null
check "asked: a blockquote, line by line" \
  'grep -qF "<blockquote>make <code>it</code> *good*<br>please</blockquote>" \
     "$_w2/.jrb/doc.html"'
check "asked: bare and named links, punctuation left out" \
  'grep -qF "<a href=\"https://x.test/a_b?c=1&amp;d=2\">https://x.test/a_b?c=1&amp;d=2</a>. And <a href=\"https://y.test/z\">the call</a>" \
     "$_w2/.jrb/doc.html"'

printf '# ABC-2: page\n- `https://x.test/a`, **https://x.test/b**\n' \
  > "$_w2/.jrb/doc.md"
doc-page "$_w2/.jrb/doc.md" >/dev/null
check "links: code and bold around one still apply" \
  'grep -qF "<code><a href=\"https://x.test/a\">https://x.test/a</a></code>, <strong><a href=\"https://x.test/b\">https://x.test/b</a></strong>" \
     "$_w2/.jrb/doc.html"'

printf '# ABC-2: page\n> a ![s](a.png)\n\n> b <i>\n\n`[n](https://x.test)` [w](https://x.test/F_(b)) (https://x.test/G_(c)).\n\n[<b>](https://x.test/"q)\n' \
  > "$_w2/.jrb/doc.md"
doc-page "$_w2/.jrb/doc.md" >/dev/null
check "quote: an image shows, a gap splits, markup is escaped" \
  'grep -q "<blockquote>a <figure><img" "$_w2/.jrb/doc.html" &&
   grep -qF "<blockquote>b &lt;i&gt;</blockquote>" "$_w2/.jrb/doc.html"'
check "links: literal in code, balanced parentheses kept" \
  'grep -qF "<code>[n](https://x.test)</code> <a href=\"https://x.test/F_(b)\">w</a> (<a href=\"https://x.test/G_(c)\">https://x.test/G_(c)</a>)." \
     "$_w2/.jrb/doc.html"'
check "links: label and address escaped" \
  'grep -qF "<a href=\"https://x.test/&quot;q\">&lt;b&gt;</a>" \
     "$_w2/.jrb/doc.html"'

# A head: the cached `head-status --full all` with its mtime, then the
# head's doc, with `*` matching whole ticket IDs.
export XDG_CACHE_HOME="$_t/cache"
echo abc-1 > "$LOCAL_CONFIG/worktrees/repo.head"
(cd "$_w1" && wt doc) </dev/null
check "head, no cache yet: says who writes it, then the doc" \
  'grep -q "^no head-status yet: head-status-sync writes" "$FAKE/seen" &&
   grep -q "^Now: testing the picker$" "$FAKE/seen"'
mkdir -p "$_t/cache/head-status/repo"
printf 'abc-1: 3 commits\nREADY TO SHIP\n ABC-7 #7 green\n\n## ABC-7 READY\n' \
  > "$_t/cache/head-status/repo/abc-1"
(cd "$_w1" && wt doc) </dev/null
check "head: the cache with its mtime, then the doc" \
  'grep -q "^head-status as of [A-Z][a-z]* [0-9]*, [0-9:]* (" \
     "$FAKE/seen" &&
   grep -q "^## ABC-7 READY$" "$FAKE/seen" &&
   test "$(grep -n "^# Head doc$" "$FAKE/seen" | cut -d: -f1)" -gt \
     "$(grep -n "^## ABC-7" "$FAKE/seen" | cut -d: -f1)"'
check "head: * matches whole IDs" \
  'grep -qe "-c setlocal iskeyword+=- " "$FAKE/opened"'
rm -f "$LOCAL_CONFIG/worktrees/repo.head"

_h="$_t/home"
mkdir -p "$_h/.private/bin"
printf '#!/bin/sh\necho --dim\necho "Task: for $1"\n' \
  > "$_h/.private/bin/wt-doc-x"
chmod +x "$_h/.private/bin/wt-doc-x"
rm -f "$FAKE/opened"
(cd "$_w1" && HOME="$_h" wt doc) </dev/null
check "a wt-doc-* hook: nvim shows its lines above the doc" \
  'grep -qx -- "-R -S .*/top.lua $_w1/.jrb/doc.md" "$FAKE/opened"'
check "a wt-doc-* hook: the doc file unchanged" \
  'printf "# ABC-1: thing\nNow: testing the picker\n" |
   cmp -s - "$_w1/.jrb/doc.md"'
printf '# ABC-2: page\n- ![x](screenshots/01-x.png)\n' > "$_w2/.jrb/doc.md"
(cd "$_r" && HOME="$_h" wt doc abc-2) </dev/null
check "a wt-doc-* hook, screenshots: its lines dim atop the page" \
  'grep -q "<main><pre class=\"top\">Task: for $_r/.worktrees/abc-2</pre>" \
     "$_r/.worktrees/abc-2/.jrb/doc.html"'
git -C "$_r" worktree add -q "$_r/.worktrees/abc-3" -b feat/x/abc-3
_err="$( (cd "$_r" && HOME="$_h" wt doc abc-3) </dev/null 2>&1)"
check "a wt-doc-* hook, no doc: its lines with the preview, undimmed" \
  'echo "$_err" | grep -qx "Task: for $_r/.worktrees/abc-3" &&
   ! echo "$_err" | grep -q -- --dim'
printf '#!/bin/sh\nsleep 5\necho late\n' > "$_h/.private/bin/wt-doc-x"
rm -f "$FAKE/opened"
_s="$(date +%s)"
(cd "$_w1" && HOME="$_h" wt doc) </dev/null
check "a slow wt-doc-* hook: cut at a second, the doc opens plain" \
  '[ $(( $(date +%s) - _s )) -lt 4 ] &&
   [ "$(cat "$FAKE/opened" 2>/dev/null)" = "-R $_w1/.jrb/doc.md" ]'

exit $_fail
