return {
  "stevearc/oil.nvim",
  ---@module 'oil'
  ---@type oil.SetupOpts
  opts = {
    keymaps = {
      -- Keep window/tmux navigation available inside Oil.
      ["<C-h>"] = false,
      ["<C-l>"] = false,
      -- Let the global Ctrl-s save mapping apply in Oil as well.
      ["<C-s>"] = false,
      ["<C-v>"] = { "actions.select", opts = { vertical = true } },
      ["<C-x>"] = { "actions.select", opts = { horizontal = true } },
      ["gR"] = "actions.refresh",
    },
  },
  keys = {
    {
      "<leader>o",
      function()
        vim.cmd("Oil")
      end,
      desc = "Oil",
    },
  },
  dependencies = { "nvim-mini/mini.icons" },
  lazy = false,
}
