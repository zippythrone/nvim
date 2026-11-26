-- Use a fake TMUX value to exercise the plugin's tmux-specific setup without
-- connecting to the user's server. All movement stays between Neovim windows.
-- TMUX=/tmp/nvim-terminal-test,0,0 NVIM_LOG_FILE=/tmp/nvim-terminal-test.log nvim --headless -i NONE '+luafile tests/terminal_navigation.lua'
assert(package.loaded["lazy"], "Run with the full configuration")
assert(vim.env.TMUX and vim.env.TMUX ~= "", "Set TMUX to exercise the tmux-specific mappings")

local job
local function step(callback)
  vim.defer_fn(function()
    local ok, err = xpcall(callback, debug.traceback)
    if not ok then
      if job then
        vim.fn.jobstop(job)
      end
      io.stderr:write(err .. "\n")
      vim.cmd("cquit 1")
    end
  end, 150)
end

vim.cmd.enew()
local left = vim.api.nvim_get_current_win()
vim.cmd.vsplit()
local right = vim.api.nvim_get_current_win()
vim.cmd.enew()
job = vim.fn.jobstart({ "cat" }, { term = true })
assert(job > 0)
vim.cmd.startinsert()
step(function()
  assert(vim.fn.mode() == "t", "Terminal input mode did not start")
  vim.api.nvim_input(vim.keycode("<C-h>"))
  step(function()
    assert(vim.api.nvim_get_current_win() == left, "Ctrl-h was overwritten by the plugin's Vim mapping")
    vim.api.nvim_input(vim.keycode("<C-l>"))
    step(function()
      assert(vim.api.nvim_get_current_win() == right, "Normal-mode Ctrl-l did not return to the terminal")
      vim.cmd.startinsert()
      step(function()
        vim.api.nvim_input(vim.keycode("<Esc><Esc>"))
        step(function()
          assert(vim.fn.mode():sub(1, 1) == "n", "Double Escape did not leave terminal input mode")
          assert(vim.fn.jobwait({ job }, 0)[1] == -1, "Navigation terminated the terminal job")
          vim.fn.jobstop(job)
          print("PASS: terminal navigation inside tmux, normal-mode return, and terminal mode exit")
          vim.cmd("qa!")
        end)
      end)
    end)
  end)
end)
