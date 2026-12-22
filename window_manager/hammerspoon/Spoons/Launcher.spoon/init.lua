-- ctrl-7: pick an installed app and open it. cmd-shift-,: pick a System
-- Settings pane and open it. Nothing else is searched; recent picks rank
-- first. settings.tsv (name, search words, pane): pane is a settings
-- extension's bundle id, plus ?anchor for a section inside it.
local M = {}

local APP_DIRS = {
  "/Applications",
  "/System/Applications",
  "/System/Library/CoreServices/Applications",
  os.getenv "HOME" .. "/Applications",
}

local icons = {}

local function addApps(rows, dir, depth)
  if not hs.fs.attributes(dir) then
    return
  end
  for file in hs.fs.dir(dir) do
    local path = dir .. "/" .. file
    if file:match "%.app$" then
      icons[path] = icons[path] or hs.image.iconForFile(path)
      local name = file:gsub("%.app$", "")
      local shown = (hs.fs.displayName(path) or name):gsub("%.app$", "")
      table.insert(rows, {
        text = shown,
        subText = shown ~= name and name or nil,
        image = icons[path],
        id = path,
      })
    elseif depth > 0 and not file:match "^%."
      and hs.fs.attributes(path, "mode") == "directory" then
      addApps(rows, path, depth - 1)
    end
  end
end

function M.apps()
  local rows = {}
  for _, dir in ipairs(APP_DIRS) do
    addApps(rows, dir, 1)
  end
  table.sort(rows, function(a, b)
    return a.text:lower() < b.text:lower()
  end)
  return rows
end

local settings = {}
for line in io.lines(hs.spoons.resourcePath "settings.tsv") do
  local name, words, pane = line:match "^([^\t]+)\t([^\t]*)\t([^\t]+)$"
  if name then
    table.insert(settings, { text = name, subText = words, id = pane })
  end
end

function M.settings()
  return settings
end

M.showApps = spoon.Picker.new {
  recentKey = "launcher.apps.recent",
  choices = M.apps,
  pick = function(row)
    hs.open(row.id)
  end,
}

M.showSettings = spoon.Picker.new {
  recentKey = "launcher.settings.recent",
  choices = M.settings,
  pick = function(row)
    local url = "x-apple.systempreferences:" .. row.id
    hs.task.new("/usr/bin/open", nil, { url }):start()
  end,
}

spoon.GameMode:register(hs.hotkey.bind({ "ctrl" }, "7", M.showApps))
hs.hotkey.bind({ "cmd", "shift" }, ",", M.showSettings)

return M
