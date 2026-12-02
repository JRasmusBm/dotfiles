-- Screenshots land in the screencapture location (~/Documents) and,
-- the moment they do, on the clipboard too, so ctrl+v pastes them
-- into Claude Code without dragging. The floating thumbnail stays
-- for markup; swipe it away to save (and copy) at once.
local M = {
  dir = os.getenv("HOME") .. "/Documents/",
  seen = {},
}

hs.hotkey.bind({ "cmd", "shift" }, "5", function()
  hs.application.launchOrFocus "screenshot"
end)

-- Clipboard image into Preview with the Markup toolbar open, for
-- quick annotations; ⌘A ⌘C copies the result back out.
hs.hotkey.bind({ "cmd", "shift" }, "4", function()
  local app = hs.application.open("com.apple.Preview", 2, true)
  if not app then return end
  app:activate()
  hs.timer.doAfter(0.2, function()
    if not app:selectMenuItem { "File", "New from Clipboard" } then
      hs.alert.show "Preview: nothing on the clipboard"
      return
    end
    hs.timer.doAfter(0.3, function()
      app:selectMenuItem { "View", "Show Markup Toolbar" }
    end)
  end)
end)


local function isScreenshot(path)
  local name = path:match "[^/]+$" or ""
  return name:match "^Screenshot .*%.png$" ~= nil
    and not name:match "^%."
end

M.watcher = hs.pathwatcher.new(M.dir, function(paths)
  for _, path in ipairs(paths) do
    if isScreenshot(path) and not M.seen[path]
      and hs.fs.attributes(path) then
      local img = hs.image.imageFromPath(path)
      if img then
        M.seen[path] = true
        hs.pasteboard.writeObjects(img)
      end
    end
  end
end)
M.watcher:start()

return M
