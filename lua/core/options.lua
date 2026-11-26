-- Numbering options
vim.opt.number = true
vim.opt.relativenumber = true

-- Clipboard and mouse support
vim.opt.clipboard:append("unnamedplus")
vim.opt.mouse:append("a")

-- Indentation
vim.opt.shiftwidth = 2
vim.opt.tabstop = 2
vim.opt.softtabstop = 2
vim.opt.expandtab = true
-- Match Ruff's bracket indentation while honoring each Python buffer's width.
vim.g.python_indent = {
  open_paren = "shiftwidth()",
  closed_paren_align_last_line = false,
}

-- File handling
vim.opt.swapfile = true
-- Keep recovery files outside projects; // encodes the full file path.
vim.opt.directory = { vim.fn.stdpath("state") .. "/swap//" }
vim.opt.writebackup = true
vim.opt.undofile = true
vim.opt.fileencoding = "utf-8"
vim.opt.confirm = true

-- Leave enough time for leader mappings without a long pause after a single j.
vim.opt.timeoutlen = 450

-- Searching
vim.opt.ignorecase = true
vim.opt.smartcase = true

-- Scrolling
vim.opt.scrolloff = 8
vim.opt.sidescrolloff = 8

-- Terminal and visual settings
vim.opt.termguicolors = true
vim.opt.wrap = false
vim.opt.cursorline = true
vim.opt.signcolumn = "yes"

-- show asci charaters as symbols
vim.opt.list = true
vim.opt.listchars = { tab = "» ", trail = "·", nbsp = "␣" }

vim.o.winborder = "rounded"

vim.opt.splitbelow = true
vim.opt.splitright = true

vim.opt.autoread = true
