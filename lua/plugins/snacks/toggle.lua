local M = {}

function M.setup()
  local Snacks = require("snacks")

  Snacks.toggle.indent():map("<leader>tg")
  Snacks.toggle.diagnostics():map("<leader>td")
  local virtual_lines
  Snacks.toggle({
    name = "Diagnostic Lines",
    get = function()
      return not not vim.diagnostic.config().virtual_lines
    end,
    set = function(state)
      if state then
        vim.diagnostic.config({ virtual_lines = virtual_lines or { current_line = true } })
      else
        virtual_lines = vim.diagnostic.config().virtual_lines or virtual_lines
        vim.diagnostic.config({ virtual_lines = false })
      end
    end,
  }):map("<leader>tv")
  Snacks.toggle.treesitter():map("<leader>th")
  Snacks.toggle.line_number():map("<leader>tl")
  Snacks.toggle.animate():map("<leader>ta")

  Snacks.toggle({
    name = "Hardtime",
    get = function()
      local ok, ht = pcall(require, "hardtime")
      return ok and ht.is_plugin_enabled or false
    end,
    set = function(state)
      local ok, ht = pcall(require, "hardtime")
      if not ok then
        return
      end
      if state then
        ht.enable()
      else
        ht.disable()
      end
    end,
  }):map("<leader>tH")
end

return M
