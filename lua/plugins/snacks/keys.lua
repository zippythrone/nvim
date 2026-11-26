local function explorer(cwd)
  local picker = Snacks.picker.get({ source = "explorer" })[1]
  if picker and not cwd and picker:is_focused() then
    picker:close()
    return
  end
  cwd = cwd or require("core.project").root()
  if picker and picker:cwd() ~= cwd then
    -- Switching projects should retarget an open sidebar, rather than hide it.
    picker:set_cwd(cwd)
    picker:find()
    picker:focus("list")
  else
    Snacks.explorer({ cwd = cwd })
  end
end

local keys = {
  {
    "<leader>bd",
    function()
      require("core.buffer_actions").close()
    end,
    desc = "Quit buffer",
  },
  {
    "<leader>e",
    function()
      explorer()
    end,
    desc = "Explorer (project)",
  },
  {
    "<leader>E",
    function()
      explorer(vim.fn.getcwd())
    end,
    desc = "Explorer (working directory)",
  },

  {
    "<leader>ff",
    function()
      Snacks.picker.smart({ cwd = require("core.project").root(), filter = { cwd = true } })
    end,
    desc = "Smart Files (project)",
  },
  {
    "<leader>fF",
    function()
      Snacks.picker.smart({ cwd = vim.fn.getcwd(), filter = { cwd = true } })
    end,
    desc = "Smart Files (working directory)",
  },
  {
    "<leader>fl",
    function()
      Snacks.picker.lines()
    end,
    desc = "Grep Current files",
  },
  {
    "<leader><leader>",
    function()
      Snacks.picker.buffers()
    end,
    desc = "Browse buffers",
  },

  {
    "<leader>sk",
    function()
      Snacks.picker.keymaps()
    end,
    desc = "Keymaps",
  },
  {
    "<leader>sH",
    function()
      Snacks.picker.highlights()
    end,
    desc = "Highlights",
  },
  {
    "<leader>sh",
    function()
      Snacks.picker.help()
    end,
    desc = "Help pages",
  },
  {
    "<leader>si",
    function()
      Snacks.picker.icons()
    end,
    desc = "Icons",
  },
  {
    "<leader>sa",
    function()
      Snacks.picker.autocmds()
    end,
    desc = "Autocmds",
  },
  {
    "<leader>sR",
    function()
      Snacks.picker.resume()
    end,
    desc = "Resume picker",
  },
  {
    "<leader>sd",
    function()
      Snacks.picker.diagnostics()
    end,
    desc = "Diagnostics",
  },

  {
    "<leader>n",
    function()
      Snacks.picker.notifications()
    end,
    desc = "Notification history",
  },
  {
    "<leader>fg",
    function()
      Snacks.picker.grep({ cwd = require("core.project").root() })
    end,
    desc = "Grep (project)",
  },
  {
    "<leader>fG",
    function()
      Snacks.picker.grep({ cwd = vim.fn.getcwd() })
    end,
    desc = "Grep (working directory)",
  },
  {
    "gd",
    function()
      Snacks.picker.lsp_definitions()
    end,
    desc = "Goto Definition",
  },
  {
    "<leader>ss",
    function()
      Snacks.picker.lsp_symbols()
    end,
    desc = "LSP Symbols",
  },
  {
    "<leader>sS",
    function()
      Snacks.picker.lsp_workspace_symbols()
    end,
    desc = "LSP Workspace Symbols",
  },
}
return keys
