-- Run from this repo after installing plugins:
-- NVIM_LOG_FILE=/tmp/nvim-buffer-actions.log nvim --headless -u NONE -i NONE -l tests/buffer_actions.lua
local root = vim.fn.getcwd()
vim.opt.rtp:prepend(root)
for _, plugin in ipairs({ "snacks.nvim", "oil.nvim", "mini.icons" }) do
  vim.opt.rtp:prepend(vim.fn.stdpath("data") .. "/lazy/" .. plugin)
end
vim.o.hidden = true
vim.o.swapfile = false
require("snacks")
require("mini.icons").setup()
local oil = require("oil")
oil.setup(dofile(root .. "/lua/plugins/oil.lua").opts)
local actions = require("core.buffer_actions")
local notifications = {}
vim.notify = function(message)
  notifications[#notifications + 1] = message
end
local choice = 1
vim.fn.confirm = function()
  return choice
end

local function wait_for(predicate)
  assert(vim.wait(2000, predicate), "Timed out waiting for Oil")
end

local base = vim.fn.tempname()
local case = 0
local function open_oil()
  case = case + 1
  local dir = base .. "/" .. case
  vim.fn.mkdir(dir, "p")
  vim.fn.writefile({ "original" }, dir .. "/original.txt")
  local loaded = false
  oil.open(dir, {}, function(err)
    assert(not err, err)
    loaded = true
  end)
  wait_for(function()
    return loaded
  end)
  return vim.api.nvim_get_current_buf(), dir
end

local function rename(buf)
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  for i, line in ipairs(lines) do
    lines[i] = line:gsub("original.txt", "renamed.txt")
  end
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  return lines
end

local function answer_oil(key)
  local preview
  wait_for(function()
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
      if vim.bo[buf].filetype == "oil_preview" then
        preview = buf
        return true
      end
    end
    return false
  end)
  for _, map in ipairs(vim.api.nvim_buf_get_keymap(preview, "n")) do
    if map.lhs == key then
      map.callback()
      return
    end
  end
  error("Oil confirmation mapping missing")
end

local function discard(buf)
  vim.api.nvim_buf_delete(buf, { force = true })
end

-- Cancel after choosing to save must retain the edited directory buffer.
local buf, dir = open_oil()
local edited = rename(buf)
actions.close()
assert(vim.api.nvim_buf_is_loaded(buf), "Closed before save completed")
answer_oil("n")
assert(vim.bo[buf].modified)
assert(vim.deep_equal(edited, vim.api.nvim_buf_get_lines(buf, 0, -1, false)))
assert(vim.fn.filereadable(dir .. "/original.txt") == 1)

-- Successful close waits until the mutation is on disk and keeps split windows.
vim.cmd.vsplit()
local wins = vim.fn.win_findbuf(buf)
actions.close()
answer_oil("y")
wait_for(function()
  return not vim.api.nvim_buf_is_loaded(buf)
end)
assert(vim.fn.filereadable(dir .. "/renamed.txt") == 1)
for _, win in ipairs(wins) do
  assert(vim.api.nvim_win_is_valid(win), "Split window was closed")
end

-- Parse errors retain the buffer and edits, and report the error.
buf = open_oil()
vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "/9999999 missing.txt" })
actions.close()
assert(vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].modified)
assert(vim.api.nvim_buf_get_lines(buf, 0, -1, false)[1] == "/9999999 missing.txt")
assert(#notifications > 0, "Save error was not reported")
discard(buf)

-- No and Cancel at the initial prompt preserve their normal meanings.
for _, answer in ipairs({ 0, 3, 2 }) do
  buf, dir = open_oil()
  rename(buf)
  choice = answer
  actions.close()
  assert(vim.fn.filereadable(dir .. "/original.txt") == 1)
  assert(vim.api.nvim_buf_is_loaded(buf) == (answer ~= 2))
  if answer ~= 2 then
    assert(vim.bo[buf].modified)
    discard(buf)
  end
end
choice = 1

-- An unchanged Oil buffer closes without a save prompt.
buf = open_oil()
vim.fn.confirm = function()
  error("Unchanged buffer should not prompt")
end
actions.close()
assert(not vim.api.nvim_buf_is_loaded(buf))

-- Quit must wait for every pending directory, even from a regular file.
local first, first_dir = open_oil()
local first_lines = rename(first)
local second, second_dir = open_oil()
local second_lines = rename(second)
vim.cmd.enew()
local regular = vim.api.nvim_get_current_buf()
local quits = 0
vim.cmd.wqall = function()
  quits = quits + 1
  assert(not vim.bo[first].modified and not vim.bo[second].modified)
  assert(vim.fn.filereadable(first_dir .. "/renamed.txt") == 1)
  assert(vim.fn.filereadable(second_dir .. "/renamed.txt") == 1)
end
actions.save_and_quit()
assert(quits == 0)
answer_oil("n")
assert(quits == 0 and vim.api.nvim_get_current_buf() == regular)
assert(vim.deep_equal(first_lines, vim.api.nvim_buf_get_lines(first, 0, -1, false)))
assert(vim.deep_equal(second_lines, vim.api.nvim_buf_get_lines(second, 0, -1, false)))
local error_count = #notifications
vim.api.nvim_buf_set_lines(second, 0, -1, false, { "/9999999 missing.txt" })
actions.save_and_quit()
assert(quits == 0 and #notifications > error_count)
assert(vim.api.nvim_buf_is_loaded(first) and vim.api.nvim_buf_is_loaded(second))
assert(vim.bo[first].modified and vim.bo[second].modified)
vim.api.nvim_buf_set_lines(second, 0, -1, false, second_lines)
actions.save_and_quit()
answer_oil("y")
wait_for(function()
  return quits == 1
end)
-- With no pending Oil edits, normal save-and-quit proceeds immediately.
vim.cmd.wqall = function()
  quits = quits + 1
end
actions.save_and_quit()
assert(quits == 2)

-- Ordinary buffers still use Snacks' Yes/No/Cancel behavior.
for _, answer in ipairs({ 3, 1, 2 }) do
  local path = base .. "/regular-" .. answer .. ".txt"
  vim.fn.writefile({ "disk" }, path)
  vim.cmd.edit(path)
  buf = vim.api.nvim_get_current_buf()
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "edited" })
  vim.fn.confirm = function()
    return answer
  end
  actions.close()
  assert(vim.fn.readfile(path)[1] == (answer == 1 and "edited" or "disk"))
  assert(vim.api.nvim_buf_is_loaded(buf) == (answer == 3))
  if answer == 3 then
    assert(vim.bo[buf].modified)
    discard(buf)
  end
end

-- Confirmed quit covers both ordinary file edits and pending Oil operations.
local normal_path = base .. "/quit-normal.txt"
vim.fn.writefile({ "disk" }, normal_path)
vim.cmd.edit(normal_path)
local normal = vim.api.nvim_get_current_buf()
vim.api.nvim_buf_set_lines(normal, 0, -1, false, { "unsaved normal" })
buf, dir = open_oil()
edited = rename(buf)
vim.api.nvim_set_current_buf(normal)
local quit_calls = {}
vim.cmd.quitall = function(opts)
  quit_calls[#quit_calls + 1] = { force = opts and opts.bang or false }
end
vim.fn.confirm = function(_, buttons, default)
  assert(buttons == "&Save all\n&Discard all\n&Cancel" and default == 3)
  return choice
end
for _, answer in ipairs({ 0, 3 }) do
  choice = answer
  actions.quit()
  assert(#quit_calls == 0 and vim.bo[buf].modified and vim.bo[normal].modified)
  assert(vim.deep_equal(edited, vim.api.nvim_buf_get_lines(buf, 0, -1, false)))
  assert(vim.api.nvim_buf_get_lines(normal, 0, -1, false)[1] == "unsaved normal")
end
choice = 1
local saved_quits = quits
actions.quit()
answer_oil("n")
assert(quits == saved_quits and #quit_calls == 0)
assert(vim.bo[buf].modified and vim.bo[normal].modified)
assert(vim.fn.readfile(normal_path)[1] == "disk")
assert(vim.fn.filereadable(dir .. "/original.txt") == 1)
choice = 2
actions.quit()
assert(#quit_calls == 1 and quit_calls[1].force, "Discard all needs an explicit forced quit")
choice = 1
actions.quit()
answer_oil("y")
wait_for(function()
  return quits == saved_quits + 1
end)
assert(vim.fn.filereadable(dir .. "/renamed.txt") == 1)
-- Without pending Oil edits, delegate the existing per-buffer prompts to Neovim.
vim.fn.confirm = function()
  error("No Oil edits: use native quit confirmation")
end
actions.quit()
assert(#quit_calls == 2 and not quit_calls[2].force)

-- Exercise the configured picker action with real Oil saves and confirmations.
local picker_delete = dofile(root .. "/lua/plugins/snacks/init.lua").opts.picker.actions.bufdelete
local function make_picker(buffers)
  local picker = { refreshes = 0, resets = 0 }
  picker.preview = {
    reset = function()
      picker.resets = picker.resets + 1
    end,
  }
  function picker:selected()
    return vim.tbl_map(function(buffer)
      return { buf = buffer }
    end, buffers)
  end
  function picker:refresh()
    assert(not self.closed, "Refreshed a closed picker")
    self.refreshes = self.refreshes + 1
  end
  return picker
end
local function unchanged_buffer()
  local buffer = vim.api.nvim_create_buf(true, false)
  vim.api.nvim_buf_set_lines(buffer, 0, -1, false, { "unchanged" })
  vim.bo[buffer].modified = false
  return buffer
end
vim.fn.confirm = function()
  return choice
end
choice = 1
buf, dir = open_oil()
edited = rename(buf)
local next_buf = unchanged_buffer()
local picker = make_picker({ buf, next_buf })
picker_delete(picker)
assert(vim.api.nvim_buf_is_loaded(buf) and vim.api.nvim_buf_is_loaded(next_buf))
assert(picker.refreshes == 0, "Picker refreshed before Oil finished")
picker_delete(picker)
assert(picker.resets == 1, "Started a second deletion while saving")
answer_oil("n")
wait_for(function()
  return picker.refreshes == 1
end)
assert(vim.api.nvim_buf_is_loaded(buf) and vim.api.nvim_buf_is_loaded(next_buf))
assert(vim.deep_equal(edited, vim.api.nvim_buf_get_lines(buf, 0, -1, false)))
assert(vim.fn.filereadable(dir .. "/original.txt") == 1)

-- A canceled batch can be retried, and successful saves precede later deletions.
picker_delete(picker)
answer_oil("y")
wait_for(function()
  return picker.refreshes == 2
end)
assert(vim.fn.filereadable(dir .. "/renamed.txt") == 1)
assert(not vim.api.nvim_buf_is_loaded(buf) and not vim.api.nvim_buf_is_loaded(next_buf))

-- Cancel, escape, and save errors stop the batch and leave later buffers open.
for _, answer in ipairs({ 0, 3, 1 }) do
  buf = open_oil()
  if answer == 1 then
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "/9999999 missing.txt" })
  else
    rename(buf)
  end
  next_buf = unchanged_buffer()
  picker = make_picker({ buf, next_buf })
  choice = answer
  picker_delete(picker)
  wait_for(function()
    return picker.refreshes == 1
  end)
  assert(vim.bo[buf].modified and vim.api.nvim_buf_is_loaded(next_buf))
  -- Discard can still be chosen after a failed or canceled attempt.
  choice = 2
  picker_delete(picker)
  wait_for(function()
    return picker.refreshes == 2
  end)
  assert(not vim.api.nvim_buf_is_loaded(buf) and not vim.api.nvim_buf_is_loaded(next_buf))
end

-- Closing the picker during a save must not refresh it or delete later items.
choice = 1
buf, dir = open_oil()
rename(buf)
next_buf = unchanged_buffer()
picker = make_picker({ buf, next_buf })
picker_delete(picker)
picker.closed = true
answer_oil("y")
wait_for(function()
  return not vim.api.nvim_buf_is_loaded(buf)
end)
vim.wait(20, function()
  return false
end)
assert(picker.refreshes == 0 and vim.api.nvim_buf_is_loaded(next_buf))
assert(vim.fn.filereadable(dir .. "/renamed.txt") == 1)
discard(next_buf)

-- A regular-file write error also stops the batch without losing edits.
buf = unchanged_buffer()
vim.api.nvim_buf_set_name(buf, base .. "/write-error.txt")
vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "unsaved" })
local write_error = vim.api.nvim_create_autocmd("BufWriteCmd", {
  buffer = buf,
  callback = function()
    error("Simulated write failure")
  end,
})
next_buf = unchanged_buffer()
picker = make_picker({ buf, next_buf })
picker_delete(picker)
assert(picker.refreshes == 1 and vim.bo[buf].modified and vim.api.nvim_buf_is_loaded(next_buf))
vim.api.nvim_del_autocmd(write_error)
choice = 2
picker_delete(picker)
wait_for(function()
  return picker.refreshes == 2
end)
assert(not vim.api.nvim_buf_is_loaded(buf) and not vim.api.nvim_buf_is_loaded(next_buf))

print(
  "PASS: Oil close/quit, ordinary buffers, and picker deletion save/cancel/error, batches, reentry, and picker closure"
)
vim.cmd("qa!")
