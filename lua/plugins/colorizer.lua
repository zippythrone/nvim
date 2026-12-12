return {
  "catgoose/nvim-colorizer.lua",
  opts = {
    filetypes = { "*", "!bigfile" },
    options = {
      parsers = {
        -- Match the original plugin's named colors and 3/6-digit hex codes.
        names = { enable = true, lowercase = false, extra_word_chars = "" },
        hex = { default = false, rgb = true, rrggbb = true },
      },
      display = { mode = "background" },
    },
  },
}
