-- Cursor movement refreshes lualine. Reuse just the path label until its
-- next one-second refresh, leaving navigation and buffer flags live.
local function project_label(name)
  local cached = vim.b.lualine_project_label
  local now = vim.uv.now()
  if cached and cached.name == name and cached.expires > now then
    return cached.label
  end
  local relative, root = require("core.project").relative_path()
  if not relative or not root then
    return
  end
  local label = vim.fs.basename(root) .. "/" .. (relative ~= "." and relative or "")
  if name:match("^diffhead://") then
    label = "HEAD: " .. label
  elseif name:match("^oil://") then
    label = "Oil: " .. label
  end
  vim.b.lualine_project_label = { name = name, label = label, expires = now + 1000 }
  return label
end

local function filename()
  local name = vim.api.nvim_buf_get_name(0)
  local label = project_label(name)
  if not label then
    label = vim.bo.buftype == "terminal" and "[Terminal]"
      or name ~= "" and vim.fn.fnamemodify(name, ":t")
      or "[No Name]"
  end
  if vim.bo.modified then
    label = label .. " [+]"
  end
  if vim.bo.readonly or not vim.bo.modifiable then
    label = label .. " [-]"
  end
  -- Function components accept statusline syntax, so filenames must be escaped.
  return label:gsub("%%", "%%%%")
end

return {
  "nvim-lualine/lualine.nvim",
  event = "VeryLazy",
  dependencies = { "nvim-mini/mini.icons" },
  opts = {
    sections = { lualine_c = { filename } },
    inactive_sections = { lualine_c = { filename } },
  },
}
