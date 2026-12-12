-- Run from this repository after installing Snacks:
-- NVIM_LOG_FILE=/tmp/nvim-snacks-rename.log nvim --headless -u NONE -i NONE -l tests/snacks_rename.lua
vim.opt.rtp:prepend(vim.fn.getcwd())
vim.opt.rtp:prepend(vim.fn.stdpath("data") .. "/lazy/snacks.nvim")
vim.o.hidden, vim.o.swapfile = true, false
local Snacks = require("snacks")
local notices = {}
Snacks.notify.error = function(message)
  notices[#notices + 1] = message
end
require("config.snacks_rename").setup()
local base = vim.fn.tempname()
vim.fn.mkdir(base, "p")
-- Native rename normalizes paths; compare canonical fixture names on macOS too.
base = assert(vim.uv.fs_realpath(base))
local request_count, did_count, response = 0, 0, { result = vim.NIL }
local client = { name = "probe", offset_encoding = "utf-16" }
function client:supports_method(method)
  assert(self == client)
  return method == "workspace/willRenameFiles" or method == "workspace/didRenameFiles"
end
function client:request_sync(method)
  assert(self == client and method == "workspace/willRenameFiles")
  request_count = request_count + 1
  return response
end
function client:notify(method)
  assert(self == client and method == "workspace/didRenameFiles")
  did_count = did_count + 1
end
vim.lsp.get_clients = function()
  return { client }
end
local n = 0
local function fixture()
  n = n + 1
  local from, to = base .. "/" .. n .. ".txt", base .. "/" .. n .. "-new.txt"
  vim.fn.writefile({ "disk" }, from)
  vim.cmd.edit(from)
  local buf = vim.api.nvim_get_current_buf()
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "unsaved" })
  request_count, did_count = 0, 0
  return from, to, buf
end
-- Visible and hidden source buffers retain their identity and unsaved contents.
for _, hidden in ipairs({ false, true }) do
  local from, to, buf = fixture()
  local win = vim.api.nvim_get_current_win()
  if hidden then
    vim.cmd.enew()
  end
  local success
  Snacks.rename.rename_file({
    from = from,
    to = to,
    on_rename = function(_, _, ok)
      success = ok
    end,
  })
  assert(success and not vim.uv.fs_stat(from) and vim.fn.readfile(to)[1] == "unsaved")
  assert(vim.api.nvim_buf_is_loaded(buf) and vim.api.nvim_buf_get_name(buf) == to)
  assert(vim.api.nvim_buf_get_lines(buf, 0, -1, false)[1] == "unsaved" and not vim.bo[buf].modified)
  if not hidden then
    assert(vim.api.nvim_win_get_buf(win) == buf)
  end
  assert(request_count == 1 and did_count == 1)
end
-- Conflicts are rejected before any server can change imports.
local from, to, buf = fixture()
vim.fn.writefile({ "destination" }, to)
Snacks.rename.rename_file({ from = from, to = to })
assert(
  vim.fn.readfile(from)[1] == "disk" and vim.fn.readfile(to)[1] == "destination" and vim.bo[buf].modified
)
assert(request_count == 0 and did_count == 0)
from, to, buf = fixture()
local target = vim.fn.bufadd(to)
vim.fn.bufload(target)
vim.api.nvim_buf_set_lines(target, 0, -1, false, { "target unsaved" })
Snacks.rename.rename_file({ from = from, to = to })
assert(vim.uv.fs_stat(from) and not vim.uv.fs_stat(to) and vim.bo[buf].modified)
assert(
  vim.api.nvim_buf_get_lines(target, 0, -1, false)[1] == "target unsaved"
    and request_count == 0
    and did_count == 0
)
-- Explorer can rename files that have never been opened. A new buffer at
-- the destination is still a conflict, even through an alias of its parent.
local alias = base .. "/alias"
assert(vim.uv.fs_symlink(base, alias))
local unopened = base .. "/unopened.txt"
vim.fn.writefile({ "original" }, unopened)
Snacks.rename.rename_file({ from = unopened, to = alias .. "/" .. vim.fs.basename(to) })
assert(vim.uv.fs_stat(unopened) and not vim.uv.fs_stat(to), "Unopened source replaced a buffer's path")
assert(request_count == 0 and did_count == 0 and vim.bo[target].modified)

local package_dir = base .. "/pkg"
vim.fn.mkdir(package_dir, "p")
vim.fn.writefile({ "original" }, package_dir .. "/child.txt")
local child = vim.fn.bufadd(alias .. "/destination/child.txt")
vim.fn.bufload(child)
vim.api.nvim_buf_set_lines(child, 0, -1, false, { "unsaved child" })
Snacks.rename.rename_file({ from = package_dir, to = base .. "/destination" })
assert(vim.uv.fs_stat(package_dir) and not vim.uv.fs_stat(base .. "/destination"))
assert(request_count == 0 and did_count == 0 and vim.bo[child].modified)

-- Server refusal and timeout retain source edits and emit no success notification.
for _, failure in ipairs({ { err = { message = "refused" } }, false }) do
  from, to, buf = fixture()
  response = failure or nil
  Snacks.rename.rename_file({ from = from, to = to })
  assert(vim.uv.fs_stat(from) and not vim.uv.fs_stat(to) and vim.bo[buf].modified and did_count == 0)
end
response = {}
from, to, buf = fixture()
local original = Snacks.rename._rename
Snacks.rename._rename = function()
  return false
end
Snacks.rename.rename_file({ from = from, to = to })
assert(vim.uv.fs_stat(from) and not vim.uv.fs_stat(to) and did_count == 0)
Snacks.rename._rename = original
from, to, buf = fixture()
vim.ui.input = function(_, cb)
  cb(nil)
end
Snacks.rename.rename_file({ from = from })
assert(vim.uv.fs_stat(from) and vim.bo[buf].modified and request_count == 0 and did_count == 0)
assert(#notices >= 4)
-- Invalid destination ancestors must be rejected before LSP import edits.
from, to, buf = fixture()
local importer = base .. "/importer.py"
vim.fn.writefile({ "import old" }, importer)
local import_buf = vim.fn.bufadd(importer)
vim.fn.bufload(import_buf)
vim.api.nvim_buf_set_lines(import_buf, 0, -1, false, { "import old", "# unsaved" })
response = {
  result = {
    changes = {
      [vim.uri_from_fname(importer)] = {
        {
          range = { start = { line = 0, character = 7 }, ["end"] = { line = 0, character = 10 } },
          newText = "new",
        },
      },
    },
  },
}
vim.fn.writefile({ "not a directory" }, to)
Snacks.rename.rename_file({ from = from, to = to .. "/nested/child.txt" })
assert(vim.uv.fs_stat(from) and vim.bo[buf].modified and request_count == 0 and did_count == 0)
assert(vim.deep_equal(vim.api.nvim_buf_get_lines(import_buf, 0, -1, false), { "import old", "# unsaved" }))
assert(vim.bo[import_buf].modified and vim.fn.readfile(importer)[1] == "import old")
-- A move inside the source directory would fail after creating directories
-- and editing imports. Reject it before contacting the server.
for _, parent in ipairs({ package_dir, alias .. "/pkg" }) do
  Snacks.rename.rename_file({ from = package_dir, to = parent .. "/new/subdir" })
  assert(not vim.uv.fs_stat(package_dir .. "/new") and request_count == 0 and did_count == 0)
  assert(vim.deep_equal(vim.api.nvim_buf_get_lines(import_buf, 0, -1, false), { "import old", "# unsaved" }))
end
response = {}
-- Existing dangling symlinks are still destinations and must not be replaced.
from, to, buf = fixture()
assert(vim.uv.fs_symlink(base .. "/missing-target", to))
Snacks.rename.rename_file({ from = from, to = to })
assert(vim.uv.fs_lstat(to).type == "link" and vim.uv.fs_stat(from) and request_count == 0 and did_count == 0)
-- Directory moves preserve modified descendant buffers too.
local dir = base .. "/directory"
vim.fn.mkdir(dir, "p")
vim.fn.writefile({ "disk" }, dir .. "/child.txt")
vim.cmd.edit(dir .. "/child.txt")
buf = vim.api.nvim_get_current_buf()
vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "directory unsaved" })
vim.cmd.enew()
Snacks.rename.rename_file({ from = dir, to = base .. "/moved-directory" })
assert(vim.api.nvim_buf_get_name(buf) == base .. "/moved-directory/child.txt")
assert(vim.fn.readfile(base .. "/moved-directory/child.txt")[1] == "directory unsaved")
-- Source symlinks must never cause native rename to move their referent.
for _, loaded in ipairs({ false, true }) do
  local label = loaded and "loaded-link" or "unloaded-link"
  local referent, link, destination =
    base .. "/" .. label .. "-referent.txt",
    base .. "/" .. label .. ".txt",
    base .. "/" .. label .. "-renamed.txt"
  vim.fn.writefile({ "referent disk" }, referent)
  assert(vim.uv.fs_symlink(referent, link))
  if loaded then
    vim.cmd.edit(link)
    buf = vim.api.nvim_get_current_buf()
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "link buffer unsaved" })
  end
  request_count, did_count = 0, 0
  local notices_before = #notices
  Snacks.rename.rename_file({ from = link, to = destination })
  assert(vim.uv.fs_lstat(link).type == "link" and vim.uv.fs_readlink(link) == referent)
  assert(vim.fn.readfile(referent)[1] == "referent disk" and not vim.uv.fs_lstat(destination))
  assert(request_count == 0 and did_count == 0 and #notices == notices_before + 1)
  assert(notices[#notices]:find("symbolic links", 1, true))
  if loaded then
    assert(vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].modified)
    assert(vim.api.nvim_buf_get_lines(buf, 0, -1, false)[1] == "link buffer unsaved")
  end
end
local dirlink = base .. "/directory-link"
assert(vim.uv.fs_symlink(base .. "/moved-directory", dirlink))
request_count, did_count = 0, 0
assert(Snacks.rename._rename(dirlink .. "/", base .. "/renamed-directory-link") == false)
assert(vim.uv.fs_lstat(dirlink).type == "link" and vim.uv.fs_stat(base .. "/moved-directory"))
assert(not vim.uv.fs_lstat(base .. "/renamed-directory-link") and request_count == 0 and did_count == 0)

-- Paths containing dollar signs and spaces are literal filesystem names.
local literal_dir = base .. "/$HOME space"
vim.fn.mkdir(literal_dir, "p")
local literal_from, literal_to = literal_dir .. "/original.txt", literal_dir .. "/$USER renamed.txt"
vim.fn.writefile({ "literal disk" }, literal_from)
vim.cmd.edit(vim.fn.fnameescape(literal_from))
local literal_buf = vim.api.nvim_get_current_buf()
vim.api.nvim_buf_set_lines(literal_buf, 0, -1, false, { "literal unsaved" })
Snacks.rename.rename_file({ from = literal_from, to = literal_to })
assert(not vim.uv.fs_stat(literal_from) and vim.fn.readfile(literal_to)[1] == "literal unsaved")
assert(vim.api.nvim_buf_get_name(literal_buf) == literal_to)
local literal_next = literal_dir .. "/$SHELL next.txt"
vim.ui.input = function(opts, cb)
  assert(opts.default == "$USER renamed.txt")
  cb("$SHELL next.txt")
end
Snacks.rename.rename_file({ from = literal_to })
assert(not vim.uv.fs_stat(literal_to) and vim.fn.readfile(literal_next)[1] == "literal unsaved")
assert(vim.api.nvim_buf_get_name(literal_buf) == literal_next)
local absolute_next = base .. "/absolute destination.txt"
vim.ui.input = function(_, cb)
  cb(absolute_next)
end
Snacks.rename.rename_file({ from = literal_next })
assert(not vim.uv.fs_stat(literal_next) and vim.fn.readfile(absolute_next)[1] == "literal unsaved")
assert(vim.api.nvim_buf_get_name(literal_buf) == absolute_next)
local literal_link = literal_dir .. "/$PATH link"
assert(vim.uv.fs_symlink(absolute_next, literal_link))
assert(Snacks.rename._rename(literal_link, literal_dir .. "/renamed-link") == false)
assert(vim.uv.fs_lstat(literal_link).type == "link" and vim.uv.fs_stat(absolute_next))
print(
  "PASS: Snacks rename preserves edits and buffers, rejects conflicts/symlinks, handles null/LSP errors, and honors cancellation"
)
vim.cmd("qa!")
