-- The tmux copy-mode keys on a ref under the cursor, in nvim: gx
-- opens a `#123` PR or `ABC-123` ticket like C-f (open-path), and
-- <leader>w opens its worktree like C-w (tmux-open-worktree). gx on
-- anything else keeps nvim's own behaviour.
local M = {}

local REF = { "^#%d+$", "^%u[%u%d]*%-%d+$" }

local function token()
  local line = vim.api.nvim_get_current_line()
  local col = vim.api.nvim_win_get_cursor(0)[2] + 1
  local init = 1
  while true do
    local s, e = line:find("[%w#%-_./]+", init)
    if not s then
      return line, col, nil
    end
    if s <= col and col <= e then
      return line, col, (line:sub(s, e):gsub("[.,:]+$", ""))
    end
    init = e + 1
  end
end

local function is_ref(word)
  for _, pat in ipairs(REF) do
    if word and word:match(pat) then
      return true
    end
  end
  return false
end

local function spawn(cmd)
  vim.system(cmd, { cwd = vim.fn.getcwd(), text = true }, function(r)
    if r.code ~= 0 then
      vim.schedule(function()
        vim.notify(
          table.concat(cmd, " ") .. ": " .. (r.stderr or r.stdout or ""),
          vim.log.levels.ERROR
        )
      end)
    end
  end)
end

M.setup = function()
  vim.keymap.set("n", "gx", function()
    local _, _, word = token()
    if is_ref(word) then
      spawn { "open-path", word }
    else
      vim.ui.open(vim.fn.expand "<cfile>")
    end
  end, { desc = "Open ref (PR/ticket) or path under cursor" })

  vim.keymap.set("n", "<leader>w", function()
    local line, col = token()
    -- No pane: the script then reads the item from this line alone.
    spawn {
      "tmux-open-worktree",
      "",
      vim.fn.getcwd(),
      "0",
      tostring(col - 1),
      line,
    }
  end, { desc = "Open worktree for ref under cursor" })
end

return M
