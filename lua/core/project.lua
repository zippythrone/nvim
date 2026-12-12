local M = {}

local function normalize(path)
  return vim.fs.normalize(path, { expand_env = false })
end

local function buffer(bufnr)
  return bufnr and bufnr ~= 0 and bufnr or vim.api.nvim_get_current_buf()
end

-- vim.fs.relpath/find normalize with environment expansion in Neovim 0.12.
-- Buffer paths are already absolute: keep literal '$' components unchanged.
local function relative(base, path)
  if base == path then
    return "."
  end
  local prefix = base == "/" and base or base .. "/"
  return vim.startswith(path, prefix) and path:sub(#prefix + 1) or nil
end

local function find_root(dir, markers)
  while dir do
    for _, marker in ipairs(markers) do
      if vim.uv.fs_stat(vim.fs.joinpath(dir, marker)) then
        return dir
      end
    end
    local parent = vim.fs.dirname(dir)
    dir = parent ~= dir and parent or nil
  end
end

---The real file or directory represented by a buffer, including Git previews.
---@param bufnr? integer
---@return string?
function M.path(bufnr)
  bufnr = buffer(bufnr)
  local name = vim.api.nvim_buf_get_name(bufnr)
  local source = vim.b[bufnr].diffhead_source
  if source and source ~= bufnr and vim.api.nvim_buf_is_valid(source) then
    return M.path(source)
  end
  -- Also support previews that were opened before this module was reloaded.
  local historical = name:match("^diffhead://%d+/HEAD(/.*)$")
  if historical then
    return normalize(historical)
  end
  if name:match("^oil://") then
    local ok, oil = pcall(require, "oil")
    local dir = ok and oil.get_current_dir(bufnr)
    return dir and normalize(dir) or nil
  end
  if name == "" or vim.bo[bufnr].buftype ~= "" or name:match("^%w[%w+.-]*://") then
    return nil
  end
  return normalize(name)
end

local markers = {
  "pyproject.toml",
  "pyrefly.toml",
  "package.json",
  "Cargo.toml",
  "go.mod",
  ".luarc.json",
  ".luarc.jsonc",
  "Makefile",
}

local function root_for(bufnr, path)
  local stat = vim.uv.fs_stat(path)
  local dir = stat and stat.type == "directory" and path or vim.fs.dirname(path)
  -- A .git file marks a linked worktree or submodule just as a directory does.
  local git = find_root(dir, { ".git" })
  if git then
    return git
  end
  local closest
  local function consider(root)
    if type(root) == "string" then
      root = normalize(root)
      if relative(root, path) and (not closest or #root > #closest) then
        closest = root
      end
    end
  end
  local source = vim.b[bufnr].diffhead_source
  source = source and vim.api.nvim_buf_is_valid(source) and source or bufnr
  for _, client in ipairs(vim.lsp.get_clients({ bufnr = source })) do
    consider(client.config.root_dir)
    for _, workspace in ipairs(client.workspace_folders or {}) do
      if workspace.uri:match("^file://") then
        consider(vim.uri_to_fname(workspace.uri))
      end
    end
  end
  return closest or find_root(dir, markers) or dir
end

---@param bufnr? integer
---@return string
function M.root(bufnr)
  bufnr = buffer(bufnr)
  local path = M.path(bufnr)
  return path and root_for(bufnr, path) or normalize(vim.fn.getcwd())
end

---@param bufnr? integer
---@return string? relative_path, string? root
function M.relative_path(bufnr)
  bufnr = buffer(bufnr)
  local path = M.path(bufnr)
  if not path then
    return nil, nil
  end
  local root = root_for(bufnr, path)
  return relative(root, path) or path, root
end

return M
