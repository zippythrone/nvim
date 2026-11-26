local M = {}

local function contains(path, name)
  return name == path or vim.startswith(name, path == "/" and path or path .. "/")
end

local function entry_path(path)
  local parent = vim.fs.dirname(path)
  local resolved = parent and vim.uv.fs_realpath(parent)
  -- Resolve parent aliases while retaining a final symlink as its own entry.
  return resolved and vim.fs.joinpath(resolved, vim.fs.basename(path)) or path
end

local function affected(paths)
  local buffers, modified = {}, {}
  local targets = {}
  for _, path in ipairs(paths) do
    local entry = vim.uv.fs_lstat(path)
    -- A symlink entry is removed without deleting its referent. Other paths
    -- can still have symlinked parents (including /tmp on macOS).
    if entry and entry.type ~= "link" then
      targets[path] = vim.uv.fs_realpath(path)
    end
  end
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(buf) then
      local name = vim.api.nvim_buf_get_name(buf)
      if name:match("^oil://") then
        name = require("oil").get_current_dir(buf)
      elseif vim.bo[buf].buftype ~= "" then
        name = nil
      end
      if name then
        name = vim.fs.normalize(name, { expand_env = false })
        name = vim.uv.fs_realpath(name) or name
        for _, path in ipairs(paths) do
          if targets[path] and contains(targets[path], name) then
            buffers[buf] = path
            if vim.bo[buf].modified then
              modified[buf] = vim.api.nvim_buf_get_changedtick(buf)
            end
            break
          end
        end
      end
    end
  end
  return buffers, modified
end

--- Delete selected Explorer entries, explicitly confirming unsaved buffer edits.
function M.delete(picker)
  if picker.closed then
    return
  end
  local paths = {}
  for _, item in ipairs(picker:selected({ fallback = true })) do
    local path = Snacks.picker.util.path(item)
    if path then
      paths[#paths + 1] = vim.fs.normalize(path, { expand_env = false })
    end
  end
  -- Delete a selected parent only once, even when children are selected through
  -- another alias. Resolve parent directories without following a final link.
  local entries = {}
  for _, path in ipairs(paths) do
    entries[path] = entry_path(path)
  end
  table.sort(paths, function(a, b)
    return #entries[a] < #entries[b]
  end)
  local unique = {}
  for _, path in ipairs(paths) do
    if
      not vim.iter(unique):any(function(parent)
        return contains(entries[parent], entries[path])
      end)
    then
      unique[#unique + 1] = path
    end
  end
  paths = unique
  if #paths == 0 then
    return
  end
  local _, modified = affected(paths)
  local what = #paths == 1 and vim.fn.fnamemodify(paths[1], ":p:~:.") or #paths .. " files/directories"
  local question = "Delete " .. what
  if next(modified) then
    question = question .. " and discard unsaved changes in " .. vim.tbl_count(modified) .. " open buffer(s)"
  end
  Snacks.picker.util.confirm(question .. "?", function()
    if picker.closed then
      return
    end
    local buffers, current_modified = affected(paths)
    -- Editing can continue while the confirmation is open. A fresh dirty buffer
    -- needs an explicit discard confirmation too.
    for buf, changedtick in pairs(current_modified) do
      if modified[buf] ~= changedtick then
        M.delete(picker)
        return
      end
    end
    local actions = require("snacks.explorer.actions")
    local tree = require("snacks.explorer.tree")
    for _, path in ipairs(paths) do
      local ok, err = actions.trash(path)
      if ok then
        for buf, owner in pairs(buffers) do
          if owner == path then
            Snacks.bufdelete({ buf = buf, force = true })
          end
        end
      else
        Snacks.notify.error("Failed to delete `" .. path .. "`:\n" .. tostring(err))
      end
      tree:refresh(vim.fs.dirname(path))
    end
    if not picker.closed then
      picker.list:set_selected()
      actions.update(picker)
    end
  end)
end

return M
