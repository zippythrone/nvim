return {
  "kawre/neotab.nvim",
  event = "InsertEnter",
  -- Pair navigation reads the entire buffer on every Tab or Shift-Tab.
  opts = { exclude = { "bigfile" } },
}
