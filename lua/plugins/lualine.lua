local function filename()
  local project = require("core.project")
  local name = vim.api.nvim_buf_get_name(0)
  local relative = project.relative_path()
  local label
  if relative then
    label = vim.fs.basename(project.root()) .. "/" .. (relative ~= "." and relative or "")
    if name:match("^diffhead://") then
      label = "HEAD: " .. label
    elseif name:match("^oil://") then
      label = "Oil: " .. label
    end
  elseif vim.bo.buftype == "terminal" then
    label = "[Terminal]"
  else
    label = name ~= "" and vim.fn.fnamemodify(name, ":t") or "[No Name]"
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
