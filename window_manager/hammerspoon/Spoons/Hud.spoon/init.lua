-- A short line of text floating in the focused window's bottom-left
-- corner, above a tmux status bar, that fades out after a second and
-- never takes focus. Each call replaces the last one. Scripts send it
-- with
--   hs -c 'spoon.Hud.show(_cli.args)' -- "2/3"
-- From Lua, hold = true keeps it up until hide() or the next show, and
-- failed = true makes it red.
local M = {}

local PAD, LIFT, INSET, SECS = 10, 56, 14, 1
local hud, fade, gone

function M.hide()
  if fade then fade:stop() end
  if gone then gone:stop() end
  if hud then hud:delete() end
  hud, fade, gone = nil, nil, nil
end

local function frame(w, h)
  local win = hs.window.focusedWindow()
  local f = win and win:frame() or hs.screen.mainScreen():frame()
  return { x = f.x + INSET, y = f.y + f.h - LIFT - h, w = w, h = h }
end

function M.show(a)
  local text = a[2] or ""
  M.hide()
  hud = hs.canvas.new({ x = 0, y = 0, w = 10, h = 10 })
  hud:level(hs.canvas.windowLevels.overlay)
  hud:behavior({ "canJoinAllSpaces", "transient" })
  hud[1] = {
    type = "rectangle",
    fillColor = a.failed and { red = 0.7, alpha = 0.9 }
      or { white = 0.1, alpha = 0.85 },
    roundedRectRadii = { xRadius = 8, yRadius = 8 },
  }
  hud[2] = {
    type = "text",
    text = text,
    textFont = "Menlo",
    textSize = 18,
    textColor = { white = 1 },
  }
  local size = hud:minimumTextSize(2, text)
  local w, h = size.w + 2 * PAD, size.h + PAD
  hud:frame(frame(w, h))
  hud[2].frame = { x = PAD, y = PAD / 2, w = size.w, h = size.h }
  hud:show()
  if not a.hold then
    fade = hs.timer.doAfter(SECS, function()
      hud:hide(0.3)
      gone = hs.timer.doAfter(0.4, M.hide)
    end)
  end
  return "ok"
end

return M
