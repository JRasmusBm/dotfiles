-- Clickable toasts for `notify`: a click focuses Alacritty and
-- jumps to the tmux place the toast came from (`notif go`), the
-- same jump the inbox picker makes. `notify` sends them with
--   hs -c 'spoon.Toast.show(_cli.args)' -- title msg pane ctx path sid cfg
-- and falls back to a plain osascript toast when this isn't
-- loaded. A Hammerspoon reload drops the click callbacks of
-- toasts already shown.
local M = {}

local function jump(pane, ctx, path, sid, cfg)
  hs.application.launchOrFocus("Alacritty")
  hs.task.new("/bin/zsh", nil, {
    "-lc", 'test -z "$1" || export LOCAL_CONFIG="$1"; shift; notif go "$@"',
    "toast", cfg, pane, ctx, path, sid,
  }):start()
end

function M.show(a)
  local title, msg = a[2] or "Notification", a[3] or ""
  local pane, ctx, path, sid, cfg =
    a[4] or "", a[5] or "", a[6] or "", a[7] or "", a[8] or ""
  hs.notify.new(function()
    jump(pane, ctx, path, sid, cfg)
  end, {
    title = title,
    informativeText = msg,
    withdrawAfter = 0,
  }):send()
  return "ok"
end

return M
