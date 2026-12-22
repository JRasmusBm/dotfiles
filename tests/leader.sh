#!/bin/sh
#
# Leader.spoon's key tree: clashes are refused, and keys.tsv has none.

set -eu
cd "$(dirname "$0")/../window_manager/hammerspoon/Spoons/Leader.spoon"

luajit - <<'LUA'
local Tree = dofile "tree.lua"
local function parse(s) return Tree.parse(s:gmatch "[^\n]+") end
local function errs(s) local _, e = parse(s) return table.concat(e, "; ") end
local function is(got, want)
  assert(got == want, ("got %s, want %s"):format(tostring(got), tostring(want)))
end

local root = parse "mt\tMicrosoft Teams\nma\tMail"
is(root.next.m.next.t.target, "Microsoft Teams")
is(root.next.m.next.a.target, "Mail")
is(root.next.m.target, nil)

is(errs "ad\tX\na\tY", "a (Y) clashes with ad (X)")
is(errs "a\tX\nad\tY", "ad (Y) clashes with a (X)")
is(errs "ad\tX\nad\tY", "ad (Y) clashes with ad (X)")
is(errs "abc\tX\na\tY", "a (Y) clashes with abc (X)")
is(parse("ad\tX\na\tY").next.a.next.d.target, "X")
is(parse("a\tX\nad\tY").next.a.target, "X")
is(errs "# note\nad\tX", "")
is(errs "å\tX", "not keys<TAB>target: å\tX")
is(errs "ad X", "not keys<TAB>target: ad X")
is(errs "aD\tX", "not keys<TAB>target: aD\tX")

local text = "# apps\nma\tMail\nmt\tTeams\n\n,s\tx:sound\n"
is(Tree.record(text, "zo", "Zoom"),
  "# apps\nma\tMail\nmt\tTeams\nzo\tZoom\n\n,s\tx:sound\n")
is(Tree.record(text, "ml", "Mail"),
  "# apps\nml\tMail\nmt\tTeams\n\n,s\tx:sound\n")
is(Tree.record(text, ",b", "x:bt"),
  "# apps\nma\tMail\nmt\tTeams\n\n,s\tx:sound\n,b\tx:bt\n")
is(select(2, Tree.record(text, "m", "Zoom")),
  "m (Zoom) clashes with ma (Mail)")
is(Tree.record(text, "m", "Zoom"), nil)
is(Tree.record(text, "#", "Mail"), nil)
is(Tree.record(text, "å", "Mail"), nil)
is(Tree.record("ma\tmail\n", "ma", "Mail"), "ma\tMail\n")
is(Tree.record(text, "", "Zoom"), nil)
is(Tree.record(text, "Z", "Zoom"), nil)

local _, e = Tree.parse(io.lines "keys.tsv")
is(table.concat(e, "; "), "")
print "leader: ok"
LUA
