#!/bin/sh
#
# Dictate.spoon: it records in the language last set, English at first, for
# the preview and the pasted text, and a long preview never splits an å, ä or ö.

set -eu
cd "$(dirname "$0")/../window_manager/hammerspoon/Spoons/Dictate.spoon"

luajit - <<'LUA'
local noop = function() end
local any = setmetatable({}, { __index = function() return noop end })
local keys, tasks, files, poll, panel, pasted = {}, {}, {}, nil, nil, nil
local settings = {}
spoon = { Hud = { show = noop } }

hs = {
  hotkey = {
    bind = function(mods, key, fn) keys[table.concat(mods, "+") .. "+" .. key] = fn end,
    new = function(_, _, fn) keys.escape = fn return any end,
  },
  task = {
    new = function(bin, done, a, b)
      local t = { bin = bin, done = done, args = b or a, running = true }
      function t:start() return true end
      function t:isRunning() return self.running end
      function t:terminate() self.running = false end
      table.insert(tasks, t)
      return t
    end,
  },
  timer = {
    doEvery = function(_, fn) poll = fn return any end,
    doAfter = function() return any end,
  },
  canvas = {
    windowLevels = {}, windowBehaviors = {},
    new = function() panel = setmetatable({}, { __index = any }) return panel end,
  },
  screen = { mainScreen = function()
    return { frame = function() return { x = 0, y = 0, w = 1000, h = 800 } end }
  end },
  fnutils = { concat = function(t, u) for _, v in ipairs(u) do table.insert(t, v) end end },
  fs = { attributes = function(path) return files[path:match "[^/]+$"] end },
  pasteboard = { setContents = function(text) pasted = text end },
  eventtap = { keyStroke = noop },
  sound = { getByName = function() return any end },
  alert = { show = noop },
  application = { get = noop },
  execute = noop,
  settings = {
    get = function(key) return settings[key] end,
    set = function(key, value) settings[key] = value end,
  },
}
local Dictate = dofile "init.lua"

local function flag(task, name)
  for i, v in ipairs(task.args) do
    if v == name then return task.args[i + 1] end
  end
end
local function is(got, want)
  assert(got == want, ("got %s, want %s"):format(tostring(got), tostring(want)))
end

local function dictate(lang, label, model)
  tasks, files = {}, { ["c0001.wav"] = true }
  panel = nil
  keys["cmd+shift+d"]()
  Dictate.setLanguage(lang == "en" and "sv" or "en")
  assert(panel[2].text:find(label, 1, true), panel[2].text)
  poll()
  is(flag(tasks[2], "-l"), lang)
  is(flag(tasks[2], "-m"):match "[^/]+$", model)
  files["c0002.wav"] = true
  tasks[2].done(0, "x" .. ("å"):rep(250))
  is(flag(tasks[3], "--prompt"), ("å"):rep(100))
  is(panel[3].text, "…" .. ("å"):rep(200))
  tasks[3].done(0, "x")
  files["c0003.wav"] = true
  poll()
  is(flag(tasks[4], "--prompt"), ("å"):rep(99) .. " x")
  keys.escape()
  tasks[1].done()
  local final = tasks[#tasks]
  is(flag(final, "-l"), lang)
  is(flag(final, "-m"):match "[^/]+$", "ggml-large-v3-turbo-q5_0.bin")
  final.done(0, " Hej på dig \n")
  is(pasted, "Hej på dig")
end

dictate("en", " EN ", "ggml-small.en-q5_1.bin")
is(keys["cmd+shift+s"], nil)
Dictate = dofile "init.lua"
dictate("sv", " SV ", "ggml-small-q5_1.bin")

local bound = 0
for line in io.lines "../Leader.spoon/keys.tsv" do
  local lang = line:match "\tdictate:(.+)$"
  if lang and lang ~= "en" then
    Dictate.setLanguage(lang)
    dictate(lang, " " .. lang:upper() .. " ", "ggml-small-q5_1.bin")
    bound = bound + 1
  end
end
is(bound, 4)
print "ok"
LUA
