return {
  "m4xshen/hardtime.nvim",
  lazy = false,
  dependencies = { "MunifTanjim/nui.nvim" },
  opts = {
    enabled = false,
    -- Preserve Neovim's Y -> y$ mapping across Hardtime toggles.
    resetting_keys = { Y = false },
  },
}
