-- cmd-shift-e: fuzzy emoji picker that types the pick into the focused app.
-- Recent picks rank first. emoji.tsv (emoji, Slack shortcodes, Unicode
-- name, subgroup): rows are unicode.org's emoji-test.txt fully-qualified
-- emoji without skin tones, shortcodes from iamcal/emoji-data.
local M = {}

local RECENT_KEY = "emoji.recent"
local RECENT_MAX = 30

local all = {}
local path = hs.spoons.resourcePath "emoji.tsv"
for line in io.lines(path) do
  local emoji, codes, name, group =
    line:match "^([^\t]+)\t([^\t]*)\t([^\t]+)\t([^\t]*)$"
  if emoji then
    table.insert(all, {
      text = emoji .. "  " .. (codes ~= "" and codes or name),
      subText = name .. " · " .. group,
      emoji = emoji,
    })
  end
end

local function choices()
  local recent = hs.settings.get(RECENT_KEY) or {}
  local rank = {}
  for i, e in ipairs(recent) do
    rank[e] = i
  end
  local first, rest = {}, {}
  for _, c in ipairs(all) do
    if rank[c.emoji] then
      first[rank[c.emoji]] = c
    else
      table.insert(rest, c)
    end
  end
  local out = {}
  for i = 1, #recent do
    if first[i] then
      table.insert(out, first[i])
    end
  end
  for _, c in ipairs(rest) do
    table.insert(out, c)
  end
  return out
end

local function remember(emoji)
  local recent = { emoji }
  for _, e in ipairs(hs.settings.get(RECENT_KEY) or {}) do
    if e ~= emoji and #recent < RECENT_MAX then
      table.insert(recent, e)
    end
  end
  hs.settings.set(RECENT_KEY, recent)
end

local chooser = hs.chooser.new(function(choice)
  if not choice then
    return
  end
  remember(choice.emoji)
  hs.eventtap.keyStrokes(choice.emoji)
end)
chooser:searchSubText(true)

hs.hotkey.bind({ "cmd", "shift" }, "e", function()
  chooser:choices(choices())
  chooser:query ""
  chooser:show()
end)

return M
