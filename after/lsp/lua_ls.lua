return {
  on_init = function(client)
    local root = client.config.root_dir
    local config_dir = vim.uv.fs_realpath(vim.fn.stdpath("config"))
    if not root or vim.uv.fs_realpath(root) ~= config_dir then
      return
    end

    -- These settings describe this Neovim config, not unrelated Lua projects.
    local library = { vim.env.VIMRUNTIME, "${3rd}/luv/library" }
    -- Include the globals and type annotations used by the config.
    for _, module in ipairs({ "snacks", "blink", "treesitter-modules", "oil" }) do
      local path = vim.api.nvim_get_runtime_file("lua/" .. module, false)[1]
      if path then
        library[#library + 1] = vim.fs.dirname(path)
      end
    end

    client.config.settings.Lua = vim.tbl_deep_extend("force", client.config.settings.Lua or {}, {
      runtime = {
        version = "LuaJIT",
        path = { "lua/?.lua", "lua/?/init.lua" },
      },
      workspace = {
        checkThirdParty = false,
        library = library,
      },
    })
  end,
  settings = { Lua = {} },
}
