#!/bin/sh
#
# tests/wd-blocked.sh — scenarios for `wd blocked`, against a temp
# repo with worktrees, board side files and synthetic transcripts.
# wt (ref, ls) and gh are fakes. Nothing real is touched.

set -u
_root="$(cd "$(dirname "$0")/.." && pwd)"
_t="$(mktemp -d /tmp/wbl.XXXX)"
export LOCAL_CONFIG="$_t/cfg" HOME="$_t/home" CLAUDE_CONFIG_DIR="$_t/cc" \
  FAKE="$_t/fake" GIT_CONFIG_NOSYSTEM=1
test -n "${KEEP:-}" || trap 'rm -rf "$_t"' EXIT
mkdir -p "$FAKE/bin" "$HOME" "$LOCAL_CONFIG/worktrees"
export PATH="$FAKE/bin:$PATH"

_pass=0 _fail=0
_check() {
  if eval "$2"; then _pass=$((_pass + 1)); echo "ok   $1"
  else _fail=$((_fail + 1)); echo "FAIL $1"; fi
}

# wt ref: rows from $FAKE/units (ref TAB row), refs as args or on
# stdin (a path matches its row's last column); wt ls: every ref.
cat > "$FAKE/bin/wt" <<'X'
#!/bin/sh
case "$1" in
  ref) shift; rc=0
    { test $# -gt 0 && printf '%s\n' "$@" || cat; } | while read -r r; do
      l=$(awk -F'\t' -v r="$r" '$1 == r || $NF == r' "$FAKE/units" |
        head -1)
      if test -n "$l"; then printf '%s\n' "$l" | cut -f2-
      else echo "wt ref: $r: no such unit" >&2; fi
    done ;;
  ls) cut -f1 "$FAKE/units" ;;
esac
X
cat > "$FAKE/bin/gh" <<'X'
#!/bin/sh
case "$1 $2" in
  "api graphql") cat "$FAKE/pr.json" ;;
  *) echo '[]' ;;
esac
X
chmod +x "$FAKE/bin/"*

_r="$_t/r"
git init -q -b main "$_r"
git -C "$_r" -c user.name=t -c user.email=t@t commit -q --allow-empty -m 0
for _n in 1 2 3 4 5 6 7 8 9; do
  git -C "$_r" worktree add -q -b "fix/x-$_n" "$_r/.worktrees/x-$_n"
done
: > "$FAKE/units"
_unit() {  # slug status board pr why [path]
  printf 'ref-%s\t%s\tx-%s\tr\tfix/x-%s\t-\t5m\t%s\t-\t%s\t%s\t%s\n' \
    "$1" "$2" "$1" "$1" "$3" "$4" "$5" "${6:-$_r/.worktrees/x-$1}" \
    >> "$FAKE/units"
}
_unit 1 dormant 'NEEDS FOCUS' - -
_unit 2 idle 'BLOCKED' - quiet
_unit 3 working 'IN PROGRESS' - -
_unit 4 idle 'OWNER REVIEW' '#14:open' -
_unit 5 idle 'IN PROGRESS' - -
_unit 6 dormant 'IN PROGRESS' - -
_unit 7 dormant 'IN PROGRESS' - -
_unit 8 dormant 'IN PROGRESS' - -
_unit 9 dormant 'IN PROGRESS' - -
_unit 10 dormant 'IN PROGRESS' - - "$_r"

_w="$LOCAL_CONFIG/worktrees/r"
mkdir -p "$LOCAL_CONFIG/wt-ls.prs"
printf 'x-1\tfix/x-1\trun the setup by hand\n' > "$_w.needsfocus"
printf 'x-2\tfix/x-2\tx-3\n' > "$_w.blocked"
printf 'x-6\tfix/x-6\t2026-12-20T10:00\tdeploy lands\t0\t%s\t\n' "$_r" \
  > "$_w.waiting"
_said() {  # slug text [path]: that worktree's last assistant message
  _d="$CLAUDE_CONFIG_DIR/projects/$(printf %s "${3:-$_r/.worktrees/x-$1}" |
    sed 's/[^A-Za-z0-9]/-/g')"
  mkdir -p "$_d"
  printf '{"type":"assistant","message":{"role":"assistant","content":[{"type":"text","text":"%s"}]}}\n' \
    "$2" > "$_d/s.jsonl"
}
_said 2 'Done here.\n\nStatus: waits on x-3 merging.'
_said 5 'Built it.\n\nShould I open the PR?'
_said 8 'Working on it.'
printf '{"type":"user","message":{"role":"user","content":[{"type":"text","text":"[Request interrupted by user]"}]}}\n' \
  >> "$_d/s.jsonl"
_said 9 'Halfway.'
_said 10 'Main work.' "$_r"
printf '# IN PROGRESS\nfix/x-3\n' > "$_w"
printf '{"fix/x-3": [13, "OPEN"]}' > "$LOCAL_CONFIG/wt-ls.prs/r"
_c="$LOCAL_CONFIG/pr-state"
mkdir -p "$_c"
cat > "$_c/r" <<'X'
{"14":{"draft":false,"mergeable":"MERGEABLE","merge":"BEHIND",
"decision":"REVIEW_REQUIRED","labels":[],"threads":0,"red":["lint"],
"pending":0,"checks":1,"reviews":[]}}
X

_run() { "$_root/bin/wd" blocked "$@" 2> "$_t/err" < /dev/null; }
_tsv() { _run --tsv "ref-$1"; }

_check "wt fx waits on jrb, with what" \
  '_tsv 1 | grep -qF "jrb: wt fx: run the setup by hand"'
_check "NEEDS FOCUS without a note still waits on jrb, once" \
  'test "$(_tsv 1 | grep -o "jrb:" | wc -l)" -eq 1'
_check "wt rb waits on the unit, with its state" \
  '_tsv 2 | grep -qF "x-3: wt rb (it: IN PROGRESS · #13 open)"'
_check "quiet is listed last" '_tsv 2 | grep -q "quiet: [^	]*$"'
_check "the agent's Status: line is its words" \
  '_run ref-2 | grep -qF "said: waits on x-3 merging."'
_check "OWNER REVIEW waits on jrb first, then the PR's state" \
  'test "$(_tsv 4 | cut -f2-)" = "jrb: the ship word (OWNER REVIEW)	CI: red: lint	review: review required	base: behind"'
_check "a question in its last message waits on jrb" \
  'test "$(_tsv 5 | cut -f2-)" = "jrb: its question"'
_check "a fresh cache is read, not refreshed" \
  '_tsv 4 >/dev/null && ! test -e "$_c/r.lock"'
touch -t 202001010000 "$_c/r"
_check "a stale one is still served, refreshed in the background" \
  '_tsv 4 | grep -qF "CI: red: lint" && test -e "$_c/r.lock"'
mv "$_c/r" "$_c/r.bak"; rm -f "$_c/r.lock"
_check "no cache yet: says so instead of waiting" \
  '_tsv 4 | grep -qF "github: PR state not cached yet"'
mv "$_c/r.bak" "$_c/r"
_check "wt w8 waits on time" \
  '_tsv 6 | grep -qF "time: w8: deploy lands, till 2026-12-20 10:00"'
_check "no args: every unit but the working ones" \
  'test "$(_run --tsv --offline | cut -f1 | tr "\n" " ")" = "ref-1 ref-2 ref-4 ref-5 ref-6 ref-7 ref-8 ref-9 ref-10 "'
_check "no Claude ever ran in it: jrb cancels or wd tr starts one" \
  '_tsv 7 | grep -qE "jrb: no Claude ever ran here, nothing will.*wt cancel, or wt ls x-7 \| wd tr"'
_check "interrupted by me: says so, and wd tr wakes it" \
  '_tsv 8 | grep -qE "jrb: you interrupted it [0-9]+m ago, nothing resumes it: wt ls x-8 \| wd tr"'
_check "dormant: when it last ran, and wd tr wakes it" \
  '_tsv 9 | grep -qE "jrb: no Claude since [0-9]+m ago, nothing resumes it: wt ls x-9 \| wd tr"'
_check "main checkout: cr, as wd tr skips it" \
  '_tsv 10 | grep -qE "jrb: no Claude since [0-9]+m ago, nothing resumes it: cr in its cli"'
_check "nobody is gone" '! _run --tsv --offline | grep -q "nobody:"'
_check "--all keeps the working ones" \
  '_run --tsv --offline --all | grep -q "^ref-3	agent: working"'
_check "an unknown ref is its stderr line and exit 1" \
  '! _run nope && grep -q "nope" "$_t/err"'

# An untrusted repo hook (jrb-hook's state) heads the view.
mkdir -p "$_t/hr/.jrb"
printf '#!/bin/sh\n' > "$_t/hr/.jrb/wt-hook"; chmod +x "$_t/hr/.jrb/wt-hook"
printf '%s\tx\t%s\n' "$_t/hr/.jrb/wt-hook" "$(date +%s)" \
  > "$LOCAL_CONFIG/jrb-hook.untrusted"
_check "untrusted hook: a top banner" \
  '_run --offline ref-1 | head -1 | grep -qx "! hr hook untrusted since [0-9:]*: tells and verdicts off (dev trust)"'
_check "untrusted hook: --tsv has it on stderr only" \
  '! _run --tsv --offline ref-1 | grep -q "^!" && grep -q "^! hr hook" "$_t/err"'
rm -f "$LOCAL_CONFIG/jrb-hook.untrusted"
_check "trusted: no banner" '! _run --offline ref-1 | grep -q "^!"'

echo "$_pass passed, $_fail failed"
test "$_fail" -eq 0
