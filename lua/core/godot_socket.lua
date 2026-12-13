local M = {}

-- Must match the --server path in Godot's Editor Settings > Text Editor > External > Exec Flags.
M.path = "/tmp/godot.pipe"

function M.is_active()
  return vim.tbl_contains(vim.fn.serverlist(), M.path)
end

local function someone_listening(path)
  local ok, chan = pcall(vim.fn.sockconnect, "pipe", path, { rpc = true })
  if ok and chan > 0 then
    vim.fn.chanclose(chan)
    return true
  end
  return false
end

--- Listen on M.path so Godot can open files in this Neovim.
--- Replaces a stale socket file left by a crashed Neovim, but never takes over
--- one another live Neovim is listening on.
---@return boolean listening whether this Neovim now owns the socket
function M.start()
  if M.is_active() then
    return true
  end

  if vim.uv.fs_stat(M.path) then
    if someone_listening(M.path) then
      vim.notify("Another Neovim is already listening on " .. M.path, vim.log.levels.WARN)
      return false
    end
    os.remove(M.path)
  end

  local ok, err = pcall(vim.fn.serverstart, M.path)
  if not ok then
    vim.notify("Could not listen on " .. M.path .. ": " .. err, vim.log.levels.ERROR)
    return false
  end
  return true
end

function M.stop()
  if M.is_active() then
    vim.fn.serverstop(M.path)
  end
end

function M.autostart()
  if vim.fs.root(vim.fn.getcwd(), "project.godot") then
    M.start()
  end
end

return M
