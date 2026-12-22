-- cmd-shift-e: fuzzy emoji picker that types the pick into the focused app.
-- Recent picks rank first. emoji.tsv (emoji, Slack shortcodes, Unicode
-- name, subgroup): rows are unicode.org's emoji-test.txt fully-qualified
-- emoji without skin tones, shortcodes from iamcal/emoji-data.
local M = {}

local all = {}
local path = hs.spoons.resourcePath "emoji.tsv"
for line in io.lines(path) do
  local emoji, codes, name, group =
    line:match "^([^\t]+)\t([^\t]*)\t([^\t]+)\t([^\t]*)$"
  if emoji then
    table.insert(all, {
      text = emoji .. "  " .. (codes ~= "" and codes or name),
      subText = name .. " · " .. group,
      id = emoji,
    })
  end
end

hs.hotkey.bind({ "cmd", "shift" }, "e", spoon.Picker.new {
  recentKey = "emoji.recent",
  choices = function()
    return all
  end,
  pick = function(row)
    hs.eventtap.keyStrokes(row.id)
  end,
})

return M
