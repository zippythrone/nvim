if vim.fn.has("nvim-0.12") == 0 then
  error("This configuration requires Neovim 0.12 or newer.")
end

require("core.options")
require("config.lazy")
require("core.keymaps")
require("core.autocmds")
require("core.diff").setup()
