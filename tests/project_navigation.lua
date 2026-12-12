-- NVIM_LOG_FILE=/tmp/nvim-project-navigation.log nvim --headless -u NONE -i NONE -l tests/project_navigation.lua
vim.opt.rtp:prepend(vim.fn.getcwd())
local project = require("core.project")
local fixture = vim.fn.tempname()
vim.fn.mkdir(fixture, "p")
fixture = vim.uv.fs_realpath(fixture)
local original_cwd = vim.fn.getcwd()
local original_clients = vim.lsp.get_clients
local clients = {}
vim.lsp.get_clients = function()
  return clients
end

local function write(path, lines)
  vim.fn.mkdir(vim.fs.dirname(path), "p")
  vim.fn.writefile(lines or {}, path)
end

local buffers = {}
local function open(path, buftype)
  local buf = vim.api.nvim_create_buf(true, false)
  buffers[#buffers + 1] = buf
  if path then
    vim.api.nvim_buf_set_name(buf, path)
  end
  vim.bo[buf].buftype = buftype or ""
  vim.api.nvim_set_current_buf(buf)
  return buf
end

local ok, err = xpcall(function()
  local cwd = fixture .. "/unrelated"
  vim.fn.mkdir(cwd, "p")
  vim.cmd.cd(cwd)
  local repo = fixture .. "/project space"
  vim.fn.mkdir(repo .. "/.git", "p")
  local file = repo .. "/src/$HOME/100%/main.lua"
  write(file, { "return 1" })
  write(repo .. "/src/package.json", { "{}" })
  local source = open(file)
  assert(project.path() == file, "Literal path components must not expand as environment variables")
  assert(project.root() == repo, "Git root must take precedence over nested language project markers")
  assert(project.relative_path() == "src/$HOME/100%/main.lua")

  local filename = dofile(original_cwd .. "/lua/plugins/lualine.lua").opts.sections.lualine_c[1]
  local stat, lookups = vim.uv.fs_stat, 0
  vim.uv.fs_stat = function(path, ...)
    if path == repo .. "/.git" then
      lookups = lookups + 1
    end
    return stat(path, ...)
  end
  assert(filename() == "project space/src/$HOME/100%%/main.lua")
  assert(vim.api.nvim_eval_statusline(filename(), {}).str == "project space/src/$HOME/100%/main.lua")
  vim.bo.modified = true
  assert(filename():find("[+]", 1, true), "Statusline must retain modified state")
  vim.bo.modified = false
  vim.uv.fs_stat = stat
  assert(lookups == 1, "Statusline repeatedly scanned the same project root")

  local head = open("diffhead://900/HEAD" .. file, "nofile")
  vim.b[head].diffhead_source = source
  vim.bo[head].readonly = true
  assert(project.path(head) == file and project.root(head) == repo)
  assert(filename() == "HEAD: project space/src/$HOME/100%%/main.lua [-]")

  local worktree = fixture .. "/linked checkout"
  write(worktree .. "/.git", { "gitdir: " .. repo .. "/.git/worktrees/linked" })
  write(worktree .. "/src/main.lua", { "return 2" })
  local linked = open(worktree .. "/src/main.lua")
  assert(project.root() == worktree, "Linked checkouts use a .git file instead of a directory")
  assert(filename() == "linked checkout/src/main.lua")
  vim.api.nvim_buf_set_name(linked, repo .. "/renamed.lua")
  assert(filename() == "project space/renamed.lua", "Renaming must update the statusline immediately")

  vim.opt.rtp:append(vim.fn.stdpath("data") .. "/lazy/oil.nvim")
  require("oil").setup()
  open("oil://" .. repo .. "/src/", "acwrite")
  assert(project.path() == repo .. "/src")
  assert(project.root() == repo and project.relative_path() == "src")
  assert(filename() == "Oil: project space/src")

  local standalone = fixture .. "/standalone"
  write(standalone .. "/deep/file.py", { "x = 1" })
  open(standalone .. "/deep/file.py")
  assert(project.root() == standalone .. "/deep", "Standalone files search their own directory")
  assert(filename() == "deep/file.py")
  write(standalone .. "/pyproject.toml")
  assert(project.root() == standalone, "Language project markers are used outside Git")
  local now = vim.uv.now
  vim.uv.now = function()
    return now() + 1000
  end
  local refreshed = filename()
  vim.uv.now = now
  assert(refreshed == "standalone/deep/file.py", "Statusline missed a new project marker")
  clients = {
    { config = { root_dir = fixture .. "/unrelated" } },
    {
      config = { root_dir = standalone },
      workspace_folders = {
        { uri = vim.uri_from_fname(standalone .. "/deep") },
        { uri = "remote://somewhere" },
      },
    },
  }
  assert(project.root() == standalone .. "/deep", "Choose the closest applicable LSP workspace")
  clients = {}

  open(nil)
  assert(project.path() == nil and project.relative_path() == nil and project.root() == cwd)
  assert(filename() == "[No Name]")
  open("help.txt", "help")
  assert(project.path() == nil and project.root() == cwd)
  local terminal = open(nil)
  vim.api.nvim_open_term(terminal, {})
  assert(project.path() == nil and project.root() == cwd)
  assert(vim.startswith(filename(), "[Terminal]"))
  assert(vim.fn.getcwd() == cwd, "Root resolution must never change Neovim's working directory")
end, debug.traceback)

vim.lsp.get_clients = original_clients
for _, buf in ipairs(buffers) do
  if vim.api.nvim_buf_is_valid(buf) then
    vim.api.nvim_buf_delete(buf, { force = true })
  end
end
vim.cmd.cd(original_cwd)
vim.fn.delete(fixture, "rf")
if not ok then
  io.stderr:write(err .. "\n")
  vim.cmd("cquit 1")
end
print("PASS: project roots, worktrees, LSP workspaces, special buffers, literal paths, and statusline labels")
vim.cmd("qa!")
