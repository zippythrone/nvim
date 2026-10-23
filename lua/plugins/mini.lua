return {
  {
    "nvim-mini/mini.splitjoin",
    version = false,
    keys = { { "gs", mode = { "n", "x" } } },
    opts = {
      mappings = {
        toggle = "gs",
      },
    },
  },
  {
    "nvim-mini/mini.pairs",
    version = false,
    event = "InsertEnter",
    opts = {},
  },
}
