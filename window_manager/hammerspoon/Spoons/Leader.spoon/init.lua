-- cmd-shift-f, then a key sequence from keys.tsv, e.g. mt: opens its target
-- on the last key. Escape, a key with no binding or 3 idle seconds cancel.
-- The Hud shows the keys typed so far while it listens, and turns red when
-- they lead nowhere. Saving keys.tsv applies it, and says which line
-- was refused. Targets of its own:
--   leader:apps            search the apps, open one
--   leader:record-app      search the apps, save new keys for one
--   leader:record-setting  the same for the panes in settings.tsv
--   leader:edit            keys.tsv in nvim
--   dictate:en, dictate:sv  dictate in English or Swedish from now on
local M = {}

local Tree = dofile(hs.spoons.resourcePath "tree.lua")
local apps = dofile(hs.spoons.resourcePath "apps.lua")
local PATH = hs.fs.pathToAbsolute(hs.spoons.resourcePath "keys.tsv")
local IDLE_SECS = 3

local root, node, typed, held, idle, tap

local function say(text)
  spoon.Hud.show { nil, text }
end

local function fail(text)
  spoon.Hud.show { nil, text, failed = true }
end

local function showTyped()
  if not held then
    spoon.Hud.show { nil, "▸ " .. typed, hold = true }
  end
end

local function load()
  local errors
  root, errors = Tree.parse(io.lines(PATH))
  if #errors > 0 then
    hs.notify.new({
      title = "keys.tsv: refused",
      informativeText = table.concat(errors, "\n"),
      withdrawAfter = 0,
    }):send()
  end
end

local function stop()
  tap:stop()
  idle:stop()
end

local function start()
  if hs.eventtap.isSecureInputEnabled() then
    fail "keys blocked: a password field has the keyboard"
    return
  end
  node, typed, held = root, "", nil
  tap:start()
  idle:start()
  showTyped()
end

local function finish(code)
  held = code
  idle:start()
  spoon.Hud.hide()
end

local function keysOf(at, keys, out)
  if at.target then
    out[at.target:lower()] = keys
  end
  for key, child in pairs(at.next) do
    keysOf(child, keys .. key, out)
  end
  return out
end

local function record(row, problem)
  hs.focus()
  local button, keys = hs.dialog.textPrompt("Keys for " .. row.name,
    problem or "", row.keys or "", "Save", "Cancel")
  if button ~= "Save" then
    return
  end
  local file = assert(io.open(PATH))
  local text = file:read "a"
  file:close()
  local new, why = Tree.record(text, keys, row.target)
  if not new then
    return record(row, why)
  end
  file = assert(io.open(PATH, "w"))
  file:write(new)
  file:close()
  load()
  say(keys .. "  " .. row.name)
end

local icons = {}

local function appRows()
  local rows = {}
  for _, app in ipairs(apps()) do
    icons[app.path] = icons[app.path] or hs.image.iconForFile(app.path)
    table.insert(rows, {
      name = app.shown,
      subText = app.shown ~= app.name and app.name or nil,
      image = icons[app.path],
      target = app.name,
      path = app.path,
    })
  end
  return rows
end

local function settingRows()
  local rows = {}
  for line in io.lines(hs.spoons.resourcePath "settings.tsv") do
    local name, words, pane = line:match "^([^\t]+)\t([^\t]*)\t(.+)$"
    table.insert(rows, {
      name = name,
      subText = words,
      target = "x-apple.systempreferences:" .. pane,
    })
  end
  return rows
end

local function search(placeholder, rows, pick)
  local bound = keysOf(root, "", {})
  for _, row in ipairs(rows) do
    row.keys = bound[row.target:lower()]
    row.text = row.name .. (row.keys and "  [" .. row.keys .. "]" or "")
  end
  M.chooser = hs.chooser.new(function(row)
    if row then
      M.after = hs.timer.doAfter(0, function()
        pick(row)
      end)
    end
  end)
  M.chooser:searchSubText(true):placeholderText(placeholder)
  M.chooser:choices(rows):show()
end

local actions = {
  ["leader:apps"] = function()
    search("Open", appRows(), function(row)
      hs.open(row.path)
    end)
  end,
  ["leader:record-app"] = function()
    search("New keys for app", appRows(), record)
  end,
  ["leader:record-setting"] = function()
    search("New keys for setting", settingRows(), record)
  end,
  ["dictate:en"] = function()
    spoon.Dictate.setLanguage "en"
  end,
  ["dictate:sv"] = function()
    spoon.Dictate.setLanguage "sv"
  end,
  ["leader:edit"] = function()
    hs.task.new("/usr/bin/open", nil, { "-na", "Alacritty", "--args",
      "-e", "/bin/zsh", "-lc", 'exec nvim "$0"', PATH }):start()
  end,
}

local function open(keys, target)
  if actions[target] then
    actions[target]()
  elseif target:find ":" then
    hs.task.new("/usr/bin/open", function(code)
      if code ~= 0 then
        fail(keys .. ": can't open " .. target)
      end
    end, { target }):start()
  elseif not hs.application.launchOrFocus(target) then
    fail(keys .. ": no app " .. target)
  end
end

local function onKey(event)
  local props = hs.eventtap.event.properties
  local code = event:getKeyCode()
  if event:getType() == hs.eventtap.event.types.keyUp then
    if code == held then
      stop()
    end
    return false
  end
  if event:getProperty(props.keyboardEventAutorepeat) ~= 0 then
    return true
  end
  if held then
    stop()
    return false
  end
  if code == hs.keycodes.map.escape then
    finish(code)
    return true
  end
  local key = event:getCharacters(true):lower()
  typed = typed .. key
  node = node.next[key]
  if not node then
    finish(code)
    fail(typed .. ": no such keys")
  elseif node.target then
    finish(code)
    local keys, target = typed, node.target
    M.after = hs.timer.doAfter(0, function()
      open(keys, target)
    end)
  else
    idle:start()
    M.draw = hs.timer.doAfter(0, showTyped)
  end
  return true
end

local types = hs.eventtap.event.types
tap = hs.eventtap.new({ types.keyDown, types.keyUp }, onKey)
idle = hs.timer.delayed.new(IDLE_SECS, function()
  stop()
  if not held then
    spoon.Hud.hide()
  end
end)

load()
M.watcher = hs.pathwatcher.new(PATH:match "^(.*)/", load):start()
spoon.GameMode:register(hs.hotkey.bind({ "cmd", "shift" }, "f", start))

return M
