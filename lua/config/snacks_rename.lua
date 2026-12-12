local M = {}

local function fail(message)
  Snacks.notify.error(message, { title = "Rename" })
  return false
end

-- Both a rename target and a new buffer can have missing parent directories.
-- Resolve the existing part so paths through symlinks compare consistently.
local function destination(path)
  for parent in vim.fs.parents(path) do
    if vim.uv.fs_lstat(parent) then
      local entry = vim.uv.fs_stat(parent)
      local resolved = vim.uv.fs_realpath(parent)
      if not entry or entry.type ~= "directory" or not resolved then
        return nil, parent
      end
      return vim.fs.joinpath(resolved, path:sub(#parent + 1))
    end
  end
  return path
end

-- Check conflicts before asking servers to edit imports. The native helper also
-- checks these immediately before moving the file.
local function can_rename(from, to)
  -- Native rename resolves the source's realpath and would move a symlink's
  -- referent. Refuse links before servers can edit imports or buffers are saved.
  local source_entry = vim.uv.fs_lstat(vim.fs.normalize(from, { expand_env = false }))
  if source_entry and source_entry.type == "link" then
    return fail("Renaming symbolic links is not supported: " .. from)
  end
  local source = vim.uv.fs_realpath(from)
  if not source then
    return fail("Source does not exist: " .. from)
  end
  if vim.uv.fs_lstat(to) then
    return fail("Target already exists: " .. to)
  end
  local target, invalid_parent = destination(to)
  if not target then
    return fail("Target parent is not a directory: " .. invalid_parent)
  end
  if vim.startswith(target, source .. "/") then
    return fail("Cannot move a directory inside itself: " .. to)
  end
  -- An unopened source can still collide with a new, unsaved destination.
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(buf) then
      local name = vim.api.nvim_buf_get_name(buf)
      if name:sub(1, 1) == "/" and not vim.uv.fs_lstat(name) then
        name = destination(name) or name
      end
      if name == target or vim.startswith(name, target .. "/") then
        return fail("Target already exists in a loaded buffer: " .. name)
      end
    end
  end
  return true
end

function M.setup()
  -- Compatibility for Snacks 2.31 on Neovim 0.12: upstream uses deprecated LSP
  -- calls and deletes modified source buffers. Remove when upstream fixes both.
  local rename = Snacks.rename

  -- Snacks' entry point expands $VARIABLE components while normalizing paths.
  -- Filesystem names and names entered in the rename prompt must stay literal.
  local function absolute(path)
    return vim.fs.normalize(vim.fn.fnamemodify(path, ":p"), { expand_env = false })
  end
  rename.rename_file = function(opts)
    opts = opts or {}
    local name = opts.from or opts.file or vim.api.nvim_buf_get_name(0)
    if name == "" then
      return fail("Open a file before renaming it.")
    end
    local from = absolute(name)
    local function perform(to)
      rename.on_rename_file(from, to, function()
        local ok = rename._rename(from, to)
        if opts.on_rename then
          opts.on_rename(to, from, ok)
        end
      end)
    end
    if opts.to then
      return perform(absolute(opts.to))
    end
    local root = absolute(vim.fn.getcwd())
    local prefix = root == "/" and root or root .. "/"
    if not vim.startswith(from, prefix) then
      root = vim.fs.dirname(from)
      prefix = root == "/" and root or root .. "/"
    end
    local relative = from:sub(#prefix + 1)
    vim.ui.input({ prompt = "New File Name: ", default = relative, completion = "file" }, function(value)
      if value and value ~= "" and value ~= relative then
        local is_absolute = value:sub(1, 1) == "/" or value:match("^%a:[/\\]")
        perform(absolute(is_absolute and value or root .. "/" .. value))
      end
    end)
  end

  rename._rename = function(from, to)
    from, to = vim.fn.fnamemodify(from, ":p"), vim.fn.fnamemodify(to, ":p")
    if not can_rename(from, to) then
      return false
    end
    -- Keeps buffer numbers, views and edits; :saveas writes modified contents.
    local ok, err = pcall(vim.lsp.util.rename, from, to)
    if not ok then
      return fail("Failed to rename file: " .. tostring(err))
    end
    return not vim.uv.fs_stat(from) and vim.uv.fs_stat(to) ~= nil
  end

  rename.on_rename_file = function(from, to, perform_rename)
    if perform_rename and not can_rename(from, to) then
      return
    end
    local changes = { files = { { oldUri = vim.uri_from_fname(from), newUri = vim.uri_from_fname(to) } } }
    local clients, edits = vim.lsp.get_clients(), {}
    for _, client in ipairs(clients) do
      if client:supports_method("workspace/willRenameFiles") then
        local response, err = client:request_sync("workspace/willRenameFiles", changes, 1000, 0)
        if not response or response.err then
          fail("LSP rename failed (" .. client.name .. "): " .. vim.inspect(err or response and response.err))
          return
        end
        if type(response.result) == "table" then
          edits[#edits + 1] = { edit = response.result, encoding = client.offset_encoding }
        end
      end
    end
    for _, edit in ipairs(edits) do
      local ok, err = pcall(vim.lsp.util.apply_workspace_edit, edit.edit, edit.encoding)
      if not ok then
        fail("Could not apply LSP rename edits: " .. tostring(err))
        return
      end
    end
    if perform_rename then
      local ok, err = pcall(perform_rename)
      if not ok then
        fail("Failed to rename file: " .. tostring(err))
        return
      end
      -- Snacks' prompt callback does not return _rename's success value.
      -- Verify the move before emitting didRenameFiles.
      if vim.uv.fs_stat(from) or not vim.uv.fs_stat(to) then
        return
      end
    end
    for _, client in ipairs(clients) do
      if client:supports_method("workspace/didRenameFiles") then
        client:notify("workspace/didRenameFiles", changes)
      end
    end
  end
end

return M
