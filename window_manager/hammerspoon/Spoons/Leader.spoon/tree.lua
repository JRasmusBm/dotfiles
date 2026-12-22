-- parse(lines): "keys<TAB>target" lines to a tree, plus a list of errors.
-- A key sequence may not start another one: the later line is refused.
-- record(text, keys, target): text with the target on those keys instead of
-- its old ones, or nil and why not.
local M = {}

local function anyLeaf(node, keys)
  while not node.target do
    local key
    for k in pairs(node.next) do
      key = (not key or k < key) and k or key
    end
    node, keys = node.next[key], keys .. key
  end
  return keys, node.target
end

local function add(root, keys, target)
  local node, sofar = root, ""
  for key in keys:gmatch "." do
    if node.target then
      return sofar, node.target
    end
    sofar = sofar .. key
    node.next[key] = node.next[key] or { next = {} }
    node = node.next[key]
  end
  if node.target or next(node.next) then
    return anyLeaf(node, keys)
  end
  node.target = target
end

local function split(line)
  local keys, target = line:match "^([!-~]+)\t+(%S.-)%s*$"
  if keys and not keys:match "%u" then
    return keys, target
  end
end

function M.parse(lines)
  local root, errors = { next = {} }, {}
  for line in lines do
    if line:match "%S" and not line:match "^#" then
      local keys, target = split(line)
      if not keys then
        table.insert(errors, "not keys<TAB>target: " .. line)
      else
        local other, taken = add(root, keys, target)
        if other then
          table.insert(errors, string.format(
            "%s (%s) clashes with %s (%s)", keys, target, other, taken))
        end
      end
    end
  end
  return root, errors
end

function M.record(text, keys, target)
  if keys:match "^#" then
    return nil, "# starts a comment"
  end
  local out, at = {}, nil
  for line in (text .. "\n"):gmatch "(.-)\n" do
    local _, old = split(line)
    if old and old:lower() == target:lower() then
      at = #out + 1
    else
      table.insert(out, line)
    end
  end
  while out[#out] == "" do
    table.remove(out)
  end
  if not at then
    at = #out + 1
    for i, line in ipairs(out) do
      local _, old = split(line)
      if old and not old:find ":" == not target:find ":" then
        at = i + 1
      end
    end
  end
  table.insert(out, at, keys .. "\t" .. target)
  local new = table.concat(out, "\n") .. "\n"
  local _, errors = M.parse(new:gmatch "[^\n]+")
  if #errors > 0 then
    return nil, table.concat(errors, "\n")
  end
  return new
end

return M
