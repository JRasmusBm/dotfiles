local M = {}

local ctrl_apps = {
  [1] = "brave browser",
  [2] = "alacritty",
  [3] = "slack",
  [4] = "cypress",
  [5] = "claude",
  [6] = "gimp",
  [8] = "obs",
  [9] = "kdenlive",
}

-- Ctrl-0 (and Ctrl-Shift-0): ncspot's tmux session `music`, started
-- when missing, in place of the Spotify app.
for _, mods in ipairs({ { "ctrl" }, { "ctrl", "shift" } }) do
  spoon.GameMode:register(hs.hotkey.bind(mods, "0", function()
    hs.application.launchOrFocus "alacritty"
    hs.task.new("/bin/zsh", nil, { "-lc", "music" }):start()
  end))
end

local cmd_apps = {
  e = "finder",
}

for key, app in pairs(ctrl_apps) do
  if app ~= nil then
    spoon.GameMode:register(hs.hotkey.bind({ "ctrl" }, tostring(key), function()
      hs.application.launchOrFocus(app)
    end))

    spoon.GameMode:register(hs.hotkey.bind({ "ctrl", "shift" }, tostring(key), function()
      hs.application.launch(app)
    end))
  end
end

for key, app in pairs(cmd_apps) do
  if app ~= nil then
    hs.hotkey.bind({ "cmd" }, tostring(key), function()
      hs.application.launchOrFocus(app)
    end)
  end
end

local bindAlt = function(key)
  spoon.GameMode:register(hs.hotkey.bind({ "alt" }, tostring(key), function()
    hs.eventtap.keyStroke({ "alt" }, tostring(key), 0, hs.application.find "alacritty")
    hs.application.launchOrFocus "alacritty"
  end))
end

for i = 0, 9, 1 do
  bindAlt(i)
end
bindAlt("t")
bindAlt("p")
bindAlt("w")
bindAlt("m")

return M
