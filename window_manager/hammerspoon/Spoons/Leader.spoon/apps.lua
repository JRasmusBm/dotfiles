-- Installed apps as { name = file name without .app, shown, path }, by name.
local DIRS = {
  "/Applications",
  "/System/Applications",
  "/System/Library/CoreServices/Applications",
  os.getenv "HOME" .. "/Applications",
}

local function scan(out, dir, depth)
  if not hs.fs.attributes(dir) then
    return
  end
  for file in hs.fs.dir(dir) do
    local path = dir .. "/" .. file
    if file:match "%.app$" then
      local name = file:gsub("%.app$", "")
      local shown = (hs.fs.displayName(path) or name):gsub("%.app$", "")
      table.insert(out, { name = name, shown = shown, path = path })
    elseif depth > 0 and not file:match "^%."
      and hs.fs.attributes(path, "mode") == "directory" then
      scan(out, path, depth - 1)
    end
  end
end

return function()
  local out = { { name = "Finder", shown = "Finder",
    path = "/System/Library/CoreServices/Finder.app" } }
  for _, dir in ipairs(DIRS) do
    scan(out, dir, 1)
  end
  table.sort(out, function(a, b)
    return a.name:lower() < b.name:lower()
  end)
  return out
end
