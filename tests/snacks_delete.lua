-- NVIM_LOG_FILE=/tmp/nvim-snacks-delete.log nvim --headless -u NONE -i NONE -l tests/snacks_delete.lua
vim.opt.rtp:prepend(vim.fn.getcwd())
for _, plugin in ipairs({ "snacks.nvim", "oil.nvim" }) do
  vim.opt.rtp:append(vim.fn.stdpath("data") .. "/lazy/" .. plugin)
end
vim.o.hidden, vim.o.swapfile = true, false
local Snacks = require("snacks")
Snacks.setup({ explorer = { trash = false } })
require("oil").setup()
local actions = require("snacks.explorer.actions")
local remove = require("config.snacks_delete").delete
local fixture = vim.fn.tempname()
vim.fn.mkdir(fixture, "p")
fixture = vim.uv.fs_realpath(fixture)
local pending, question, errors
Snacks.picker.util.confirm = function(prompt, callback)
  question, pending = prompt, callback
end
Snacks.notify.error = function(message)
  errors = message
end
actions.update = function() end
local function file(name, modified)
  local path = fixture .. "/" .. name
  vim.fn.mkdir(vim.fs.dirname(path), "p")
  vim.fn.writefile({ "disk" }, path)
  local buf = vim.fn.bufadd(path)
  vim.fn.bufload(buf)
  if modified then
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "unsaved" })
  end
  return path, buf
end
local function picker(paths)
  return {
    closed = false,
    list = { set_selected = function() end },
    selected = function()
      return vim.tbl_map(function(path)
        return { file = path }
      end, paths)
    end,
  }
end

local child, dirty = file("directory [1]/dirty.txt", true)
local clean_path, clean = file("directory [1]/clean.txt")
local outside_path, outside = file("directory [1]-other/keep.txt", true)
local directory = vim.fs.dirname(child)
local p = picker({ directory, child, directory })
vim.api.nvim_set_current_buf(dirty)
vim.cmd.vsplit()
vim.api.nvim_set_current_buf(clean)
local windows = vim.api.nvim_list_wins()
remove(p)
assert(question:find("discard unsaved changes in 1 open buffer", 1, true))
-- Canceling the confirmation performs no disk or buffer mutations.
assert(vim.fn.filereadable(child) == 1 and vim.bo[dirty].modified)
assert(vim.api.nvim_buf_is_loaded(clean) and vim.bo[outside].modified)
pending = nil
remove(p)
local original_trash, calls = actions.trash, 0
actions.trash = function(path)
  calls = calls + 1
  return original_trash(path)
end
pending()
assert(calls == 1, "Overlapping parent/child selections were deleted more than once")
assert(not vim.uv.fs_stat(directory))
assert(not vim.api.nvim_buf_is_loaded(dirty) and not vim.api.nvim_buf_is_loaded(clean))
assert(vim.api.nvim_buf_is_loaded(outside) and vim.bo[outside].modified)
assert(vim.fn.filereadable(outside_path) == 1)
for _, win in ipairs(windows) do
  assert(vim.api.nvim_win_is_valid(win), "Deleting files must preserve split layout")
end
actions.trash = original_trash

-- A failed deletion retains the file and its unsaved buffer.
local failed_path, failed = file("failed.txt", true)
actions.trash = function()
  return false, "simulated filesystem failure"
end
remove(picker({ failed_path }))
pending()
assert(errors:find("simulated filesystem failure", 1, true))
assert(vim.fn.filereadable(failed_path) == 1 and vim.bo[failed].modified)
actions.trash = original_trash

-- Edits made while the original prompt is open require a discard confirmation.
local late_path, late = file("late.txt")
p = picker({ late_path })
remove(p)
assert(not question:find("discard", 1, true))
vim.api.nvim_buf_set_lines(late, 0, -1, false, { "late unsaved" })
local first = pending
first()
assert(question:find("discard unsaved", 1, true) and pending ~= first)
assert(vim.fn.filereadable(late_path) == 1 and vim.bo[late].modified)
pending()
assert(not vim.uv.fs_stat(late_path) and not vim.api.nvim_buf_is_loaded(late))

-- A different dirty buffer or newer edits also renew the confirmation even
-- when the total number of modified buffers has not increased.
local changing_a, changing_a_buf = file("changing/a.txt", true)
local changing_b, changing_b_buf = file("changing/b.txt")
p = picker({ vim.fs.dirname(changing_a) })
remove(p)
first = pending
vim.bo[changing_a_buf].modified = false
vim.api.nvim_buf_set_lines(changing_b_buf, 0, -1, false, { "new dirty buffer" })
first()
assert(pending ~= first and vim.fn.filereadable(changing_b) == 1)
first = pending
vim.api.nvim_buf_set_lines(changing_b_buf, 0, -1, false, { "newer edits" })
first()
assert(pending ~= first and vim.fn.filereadable(changing_b) == 1)
pending()
assert(not vim.uv.fs_stat(vim.fs.dirname(changing_a)))

-- Closing the Explorer cancels an outstanding confirmation.
local abandoned_path, abandoned = file("abandoned.txt", true)
p = picker({ abandoned_path })
remove(p)
p.closed = true
pending()
assert(vim.fn.filereadable(abandoned_path) == 1 and vim.bo[abandoned].modified)

-- A path reached through a symlinked parent deletes the real entry. Neovim's
-- loaded buffer name is canonical, so its unsaved edits must still be confirmed.
for _, kind in ipairs({ "file", "directory" }) do
  local real_path, real_buf = file("alias-" .. kind .. "/real/nested/dirty.txt", true)
  local real_root = vim.fs.dirname(vim.fs.dirname(real_path))
  local alias = vim.fs.dirname(real_root) .. "/alias"
  assert(vim.uv.fs_symlink(real_root, alias))
  local target = kind == "file" and alias .. "/nested/dirty.txt" or alias .. "/nested"
  remove(picker({ target }))
  assert(question:find("discard unsaved changes in 1 open buffer", 1, true))
  assert(vim.fn.filereadable(real_path) == 1 and vim.bo[real_buf].modified)
  pending()
  assert(not vim.uv.fs_stat(target) and not vim.api.nvim_buf_is_loaded(real_buf))
  assert(vim.uv.fs_lstat(alias).type == "link", "Deleting a child must retain the parent alias")
end

-- A real directory and one of its children reached through another alias form
-- one deletion, so all descendants have the same successful deletion owner.
local overlap_path, overlap_buf = file("overlap-real/child.txt", true)
local overlap_other, overlap_other_buf = file("overlap-real/other.txt")
local overlap_dir = vim.fs.dirname(overlap_path)
local overlap_alias = fixture .. "/overlap-alias"
assert(vim.uv.fs_symlink(overlap_dir, overlap_alias))
calls = 0
actions.trash = function(path)
  calls = calls + 1
  return original_trash(path)
end
remove(picker({ overlap_dir, overlap_alias .. "/child.txt" }))
assert(question:find("discard unsaved changes in 1 open buffer", 1, true))
pending()
assert(calls == 1 and not vim.uv.fs_stat(overlap_dir))
assert(not vim.api.nvim_buf_is_loaded(overlap_buf) and not vim.api.nvim_buf_is_loaded(overlap_other_buf))
assert(vim.uv.fs_lstat(overlap_alias).type == "link")
actions.trash = original_trash

-- Deleting a symlink itself must retain buffers editing its intact referent,
-- including a buffer opened through the link rather than its canonical path.
for _, kind in ipairs({ "file", "directory" }) do
  local referent, referent_buf = file("link-" .. kind .. "/real/keep.txt", true)
  local link = fixture .. "/link-" .. kind .. "/link"
  assert(vim.uv.fs_symlink(kind == "file" and referent or vim.fs.dirname(referent), link))
  vim.cmd.edit(vim.fn.fnameescape(kind == "file" and link or link .. "/keep.txt"))
  local link_buf = vim.api.nvim_get_current_buf()
  vim.api.nvim_buf_set_lines(link_buf, 0, -1, false, { "linked unsaved" })
  remove(picker({ link }))
  assert(not question:find("discard", 1, true))
  pending()
  assert(not vim.uv.fs_lstat(link) and vim.fn.filereadable(referent) == 1)
  assert(vim.api.nvim_buf_is_loaded(referent_buf) and vim.bo[referent_buf].modified)
  assert(vim.api.nvim_buf_is_loaded(link_buf) and vim.bo[link_buf].modified)
end

print(
  "PASS: Explorer delete confirmation, dirty descendants, cancellation, failures, splits, aliases, and symlink referents"
)
vim.cmd("qa!")
