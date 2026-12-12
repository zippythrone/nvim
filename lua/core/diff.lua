local M = {}

local function report(message)
  vim.notify(message, vim.log.levels.ERROR, { title = "DiffHead" })
end

function M.open()
  local source = vim.api.nvim_get_current_buf()
  local name = vim.api.nvim_buf_get_name(source)
  if name == "" or vim.bo[source].buftype ~= "" then
    report("Open a file tracked in Git before running :DiffHead.")
    return
  end
  local entry = vim.uv.fs_lstat(name)
  if entry and entry.type == "link" then
    report("Git stores only the path inside a symbolic link. Open the target directly before running :DiffHead.")
    return
  end

  -- Resolve relative to the file, even when Neovim's working directory is elsewhere.
  -- Pass arguments directly so spaces and shell metacharacters remain literal.
  local ok, result = pcall(function()
    return vim
      .system({
        "git",
        "-C",
        vim.fs.dirname(name),
        "cat-file",
        "blob",
        "HEAD:./" .. vim.fs.basename(name),
      }, { text = true })
      :wait(5000)
  end)
  if not ok then
    report("Could not read Git HEAD: " .. tostring(result))
    return
  end
  if result.code ~= 0 then
    local detail = vim.trim(result.stderr or "")
    report("Could not read this file from Git HEAD.\n" .. (detail ~= "" and detail or "Git timed out."))
    return
  end

  local text = result.stdout or ""
  if text:find("\0", 1, true) then
    report("The HEAD version is binary; :DiffHead supports text files.")
    return
  end
  -- Match Neovim's UTF-8 reader to avoid a false diff and shifted LSP positions.
  local bom = vim.startswith(text, "\239\187\191")
  if bom then
    text = text:sub(4)
  end
  local eol = text:sub(-1) == "\n"
  if eol then
    text = text:sub(1, -2)
  end
  local lines = vim.split(text, "\n", { plain = true })
  local baseline = vim.api.nvim_create_buf(false, true)
  vim.b[baseline].diffhead_source = source
  vim.api.nvim_buf_set_name(baseline, "diffhead://" .. baseline .. "/HEAD" .. name)
  vim.api.nvim_buf_set_lines(baseline, 0, -1, false, lines)
  vim.bo[baseline].bomb = bom
  vim.bo[baseline].endofline = eol
  vim.bo[baseline].readonly = true
  vim.bo[baseline].modifiable = false
  vim.bo[baseline].bufhidden = "wipe"
  vim.keymap.set("n", "gd", function()
    Snacks.picker.lsp_definitions({ confirm = "edit_tab" })
  end, { buffer = baseline, desc = "HEAD: open definition in a new tab" })

  local original = vim.api.nvim_get_current_win()
  local preview
  ok, result = pcall(function()
    -- Reuse the actual buffer so unsaved edits and subsequent changes stay live.
    vim.cmd("tab split")
    preview = vim.api.nvim_get_current_tabpage()
    local current = vim.api.nvim_get_current_win()
    local head = vim.api.nvim_open_win(baseline, false, { split = "left", win = current })
    vim.api.nvim_win_call(head, function()
      vim.bo[baseline].filetype = vim.bo[source].filetype
      vim.cmd.diffthis()
    end)
    vim.cmd.diffthis()
    vim.cmd.diffupdate()
    require("core.diff_lsp").attach(source, baseline)
  end)
  if not ok then
    if preview and vim.api.nvim_tabpage_is_valid(preview) then
      pcall(vim.cmd.tabclose)
    end
    if vim.api.nvim_buf_is_valid(baseline) then
      vim.api.nvim_buf_delete(baseline, { force = true })
    end
    if vim.api.nvim_win_is_valid(original) then
      vim.api.nvim_set_current_win(original)
    end
    report("Could not open the diff: " .. tostring(result))
  end
end

function M.setup()
  vim.api.nvim_create_user_command("DiffHead", M.open, {
    desc = "Compare the current buffer with Git HEAD in a new tab",
  })
end

return M
