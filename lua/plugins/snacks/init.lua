return {
  "folke/snacks.nvim",
  priority = 1000,
  lazy = false,
  opts = {
    bigfile = { enabled = true, setup = require("config.bigfile").configure_buffer },
    dashboard = { enabled = true },
    explorer = { enabled = true },
    indent = { enabled = true },
    picker = {
      enabled = true,
      actions = {
        bufdelete = function(picker)
          require("config.snacks_picker").bufdelete(picker)
        end,
        explorer_del = function(picker)
          require("config.snacks_delete").delete(picker)
        end,
      },
    },
    quickfile = { enabled = true },
    notifier = { enabled = true },
    scroll = { enabled = true },
    toggle = { enabled = true },
    input = { enabled = true },
  },
  keys = require("plugins.snacks.keys"),
  config = function(_, opts)
    local Snacks = require("snacks")
    Snacks.setup(opts)
    require("config.bigfile").setup()
    require("config.snacks_rename").setup()
    require("plugins.snacks.toggle").setup()
  end,
}
