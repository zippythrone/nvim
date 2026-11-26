local map = vim.keymap.set
local opts = { noremap = true, silent = true }

-- Exit insert mode with jj
map("i", "jj", "<Esc>", opts)

-- Move selected lines up/down
map("v", "J", ":m '>+1<CR>gv=gv", opts)
map("v", "K", ":m '<-2<CR>gv=gv", opts)

-- Stay in indent mode
map("v", "<", "<gv", opts)
map("v", ">", ">gv", opts)

-- Quitting
map("n", "<leader>qq", function()
  require("core.buffer_actions").quit()
end, { desc = "Quit all (confirm changes)", silent = true })
map("n", "<leader>qa", function()
  require("core.buffer_actions").save_and_quit()
end, { desc = "Quit all (save)", silent = true })

-- Split window management
map("n", "<leader>wv", "<C-w>v", { desc = "Split Vertically", silent = true })
map("n", "<leader>wh", "<C-w>s", { desc = "Split Horizontally", silent = true })
map("n", "<leader>we", "<C-w>=", { desc = "Equalize Splits", silent = true })
map("n", "<leader>wx", ":close<CR>", { desc = "Close Split", silent = true })

-- save with Ctrl+s
map({ "n", "i" }, "<C-s>", "<cmd>w<CR>", opts)

map("t", "<Esc><Esc>", "<C-\\><C-n>", { desc = "Leave terminal mode", silent = true })

map("n", "<leader>yf", function()
  local project = require("core.project")
  if not project.path() then
    vim.notify("This buffer has no file path.", vim.log.levels.INFO)
    return
  end
  local relative = project.relative_path()
  vim.fn.setreg("+", relative .. ":" .. vim.fn.line("."))
end, { desc = "Yank file path and line", silent = true })

-- Smart clear search highlight on <Esc>
map("n", "<Esc>", function()
  if vim.v.hlsearch == 1 then
    vim.v.hlsearch = 0
    return
  end
  vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<Esc>", true, false, true), "n", false)
end, { silent = true, desc = "Clear search highlight or behave as normal <Esc>" })
