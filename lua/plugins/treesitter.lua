return {
  "MeanderingProgrammer/treesitter-modules.nvim",
  dependencies = {
    {
      "nvim-treesitter/nvim-treesitter",
      branch = "main",
      lazy = false,
      build = ":TSUpdate",
    },
  },
  ---@module 'treesitter-modules'
  ---@type ts.mod.UserConfig
  opts = {
    ensure_installed = { "lua" },
    auto_install = true,
    highlight = {
      enable = true,
    },
  },
}
