local function stylua_fallback_indent(_, ctx)
  local config_names = { "stylua.toml", ".stylua.toml" }
  if vim.fs.find(config_names, { path = ctx.dirname, upward = true, type = "file" })[1] then
    return {}
  end

  -- Match StyLua's global-config fallback as well as its ancestor search.
  for _, base in ipairs({ vim.env.XDG_CONFIG_HOME or "", vim.fs.joinpath(vim.uv.os_homedir(), ".config") }) do
    if base ~= "" then
      for _, directory in ipairs({ base, vim.fs.joinpath(base, "stylua") }) do
        for _, name in ipairs(config_names) do
          if vim.uv.fs_stat(vim.fs.joinpath(directory, name)) then
            return {}
          end
        end
      end
    end
  end

  -- Without a TOML config these are defaults: StyLua applies EditorConfig
  -- afterward, including matching sections and nested indentation overrides.
  return { "--indent-type", "Spaces", "--indent-width", "2" }
end

return {
  "stevearc/conform.nvim",
  opts = {
    formatters_by_ft = {
      lua = { "stylua" },
      python = { "ruff_format" },
    },
    formatters = {
      stylua = {
        prepend_args = stylua_fallback_indent,
      },
    },
  },
  keys = {
    {
      "<leader>cf",
      function()
        require("conform").format()
      end,
      desc = "Format buffer",
    },
  },
}
