-- Searchable list with recent picks first. new{ recentKey, choices, pick }
-- returns show(): choices() lists hs.chooser rows, each with a unique id;
-- pick(row) runs on the chosen one. recentKey is the hs.settings key.
local M = {}

local RECENT_MAX = 30

local function recentFirst(rows, recent)
  local byId = {}
  for _, row in ipairs(rows) do
    byId[row.id] = row
  end
  local out, taken = {}, {}
  for _, id in ipairs(recent) do
    if byId[id] then
      table.insert(out, byId[id])
      taken[id] = true
    end
  end
  for _, row in ipairs(rows) do
    if not taken[row.id] then
      table.insert(out, row)
    end
  end
  return out
end

local function remember(key, id)
  local recent = { id }
  for _, r in ipairs(hs.settings.get(key) or {}) do
    if r ~= id and #recent < RECENT_MAX then
      table.insert(recent, r)
    end
  end
  hs.settings.set(key, recent)
end

function M.new(opts)
  local chooser = hs.chooser.new(function(row)
    if not row then
      return
    end
    remember(opts.recentKey, row.id)
    opts.pick(row)
  end)
  chooser:searchSubText(true)

  return function()
    local recent = hs.settings.get(opts.recentKey) or {}
    chooser:choices(recentFirst(opts.choices(), recent))
    chooser:query ""
    chooser:show()
  end
end

return M
