-- ncspot, in place of the Spotify app: the media keys (play/pause,
-- next, previous) go to ncspot over its IPC socket (`music <cmd>`)
-- while it runs. Without its socket the keys pass through as
-- before; when the send fails (a socket left by a crash), the key
-- is posted again for whoever had it before.
local M = {}

local sock = "/tmp/ncspot-" .. hs.execute("id -u"):gsub("%s", "")
  .. "/ncspot.sock"

-- Called by path, no login shell: the send needs only /usr/bin.
local music = os.getenv("HOME") .. "/.bin/music"

local commands = {
  PLAY = "playpause",
  NEXT = "next",
  FAST = "next",
  PREVIOUS = "previous",
  REWIND = "previous",
}

local passing = false

local function repost(key)
  passing = true
  hs.eventtap.event.newSystemKeyEvent(key, true):post()
  hs.eventtap.event.newSystemKeyEvent(key, false):post()
  hs.timer.doAfter(0.2, function() passing = false end)
end

M.tap = hs.eventtap.new({ hs.eventtap.event.types.systemDefined },
  function(event)
    local k = event:systemKey()
    local cmd = k and commands[k.key]
    if passing or not cmd or not hs.fs.attributes(sock) then
      return false
    end
    if k.down and not k["repeat"] then
      hs.task.new(music, function(code)
        if code ~= 0 then repost(k.key) end
      end, { cmd }):start()
    end
    return true
  end)
M.tap:start()

spoon.Music = M
return M
