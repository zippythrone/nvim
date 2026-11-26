-- NVIM_LOG_FILE=/tmp/nvim-bigfile.log nvim --headless -u NONE -i NONE -l tests/bigfile.lua
vim.opt.rtp:prepend(vim.fn.getcwd())
vim.opt.rtp:prepend(vim.fn.stdpath("data") .. "/lazy/snacks.nvim")
vim.o.swapfile = false
require("snacks").setup({ bigfile = { enabled = true, notify = false, size = 2048, line_length = 100 } })
require("config.bigfile").setup()
vim.cmd("filetype on")

local fixture = vim.fn.tempname()
vim.fn.mkdir(fixture .. "/real", "p")
fixture = assert(vim.uv.fs_realpath(fixture))
assert(vim.uv.fs_symlink(fixture .. "/real", fixture .. "/alias", { dir = true }))
vim.fn.writefile(vim.fn["repeat"]({ "value = 123" }, 250), fixture .. "/real/large.py")
vim.fn.writefile({ string.rep("x", 200) }, fixture .. "/real/minified.py")
vim.fn.writefile({ "value = 1", "print(value)" }, fixture .. "/real/small.py")

local buffers = {}
local ok, err = xpcall(function()
  for _, prefix in ipairs({ "/real/", "/alias/" }) do
    for _, file in ipairs({ "large.py", "minified.py", "small.py" }) do
      vim.cmd.edit(vim.fn.fnameescape(fixture .. prefix .. file))
      local buf = vim.api.nvim_get_current_buf()
      buffers[#buffers + 1] = buf
      local expected = file == "small.py" and "python" or "bigfile"
      assert(vim.bo.filetype == expected, prefix .. file .. ": " .. vim.bo.filetype)
      if expected == "bigfile" then
        assert(vim.b.completion == false, "Bigfile setup did not disable completion")
        -- The FileType handler must still recover syntax for the original type.
        assert(
          vim.wait(1000, function()
            return vim.bo[buf].syntax == "python"
          end),
          "Original syntax was not restored"
        )
      else
        assert(vim.b.completion ~= false)
      end
      vim.api.nvim_buf_delete(buf, { force = true })
    end
  end

  -- Alternate filename guesses must not inherit the original buffer's size.
  vim.cmd.edit(fixture .. "/real/large.py")
  local buf = vim.api.nvim_get_current_buf()
  vim.bo.filetype = ""
  assert(vim.filetype.match({ buf = buf, filename = fixture .. "/real/small.py" }) == "python")
  vim.api.nvim_buf_delete(buf, { force = true })
end, debug.traceback)
for _, buf in ipairs(buffers) do
  if vim.api.nvim_buf_is_valid(buf) then
    vim.api.nvim_buf_delete(buf, { force = true })
  end
end
vim.fn.delete(fixture, "rf")
if not ok then
  io.stderr:write(err .. "\n")
  vim.cmd("cquit 1")
end
print("PASS: canonical/symlink big files, minified files, normal files, and original syntax fallback")
vim.cmd("qa!")
