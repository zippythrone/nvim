-- Exercise the installed configuration and actual normal/visual/operator keys:
-- NVIM_LOG_FILE=/tmp/nvim-editing-workflows.log nvim --headless -i NONE '+luafile tests/editing_workflows.lua'
assert(package.loaded["lazy"], "Run this test with the full Neovim configuration")
-- Deletions in disposable buffers must not overwrite the system clipboard.
vim.opt.clipboard = ""
local fixture = vim.fn.tempname()
vim.fn.mkdir(fixture, "p")
local buffers = {}

local function keys(input)
  vim.api.nvim_feedkeys(vim.keycode(input), "xt", false)
end

local function open(name, lines)
  vim.cmd("enew!")
  local path = fixture .. "/" .. name
  vim.fn.writefile(lines, path)
  vim.cmd.edit(path)
  buffers[#buffers + 1] = vim.api.nvim_get_current_buf()
  return path
end

local function selected_lines()
  local first, last = vim.fn.getpos("v")[2], vim.fn.line(".")
  return math.min(first, last), math.max(first, last)
end

local ok, err = xpcall(function()
  local python = {
    "def first(value):",
    "    return value",
    "",
    "def second():",
    "    return 2",
  }
  open("example.py", python)
  assert(vim.bo.shiftwidth == 4 and vim.bo.expandtab, "Python indentation must retain its filetype defaults")
  keys("gg]m")
  assert(vim.fn.line(".") == 4, "Python next-function navigation was disabled")
  keys("[m")
  assert(vim.fn.line(".") == 1, "Python previous-function navigation was disabled")
  keys("]]")
  assert(vim.fn.line(".") == 4, "Python next top-level definition navigation was disabled")

  vim.treesitter.get_parser(0):parse()
  vim.api.nvim_win_set_cursor(0, { 2, 8 })
  keys("vaf")
  local first, last = selected_lines()
  assert(vim.fn.mode() == "V" and first == 1 and last == 2, "Function textobject selected the wrong range")
  keys("<Esc>")
  vim.api.nvim_win_set_cursor(0, { 2, 8 })
  keys("vaS")
  first, last = selected_lines()
  assert(vim.fn.mode() == "v" and first == 1 and last == 2, "Scope textobject did not select the function")
  keys("<Esc>")
  vim.api.nvim_win_set_cursor(0, { 1, 11 })
  keys("ciaargument<Esc>")
  assert(vim.api.nvim_get_current_line() == "def first(argument):", "Argument textobject replacement failed")
  keys("u")
  assert(vim.deep_equal(vim.api.nvim_buf_get_lines(0, 0, -1, false), python), "Argument edit undo failed")

  local continuations = {
    {
      "dictionary",
      'ivalue = {<CR>"key": 1,',
      { "value = {", '    "key": 1,', "}" },
    },
    {
      "list",
      "ivalues = [<CR>1,<CR>2,",
      { "values = [", "    1,", "    2,", "]" },
    },
    {
      "signature",
      "idef greet(<CR>name: str,<CR>age: int,<Down><End>:<CR>return name",
      { "def greet(", "    name: str,", "    age: int,", "):", "    return name" },
    },
    {
      "call",
      'iresult = greet(<CR>"Ada",<CR>42,',
      { "result = greet(", '    "Ada",', "    42,", ")" },
    },
    {
      "condition",
      "iif (<CR>ready<CR>and enabled<Down><End>:<CR>pass",
      { "if (", "    ready", "    and enabled", "):", "    pass" },
    },
  }
  for _, case in ipairs(continuations) do
    open(case[1] .. ".py", { "" })
    keys(case[2] .. "<Esc>")
    assert(
      vim.deep_equal(vim.api.nvim_buf_get_lines(0, 0, -1, false), case[3]),
      "Python " .. case[1] .. " continuation/closing indentation is inconsistent"
    )
  end
  open("custom_width.py", { "" })
  vim.bo.shiftwidth, vim.bo.softtabstop = 2, 2
  keys('ivalue = {<CR>"key": 1,<Esc>')
  assert(vim.api.nvim_buf_get_lines(0, 1, 2, false)[1] == '  "key": 1,', "Project indentation width ignored")

  local sentence = "First sentence. Second sentence."
  open("notes.txt", { sentence })
  keys("das")
  assert(
    vim.api.nvim_get_current_line() == "Second sentence.",
    "Scope mapping shadowed Vim's sentence textobject"
  )
  keys("u")
  assert(vim.api.nvim_get_current_line() == sentence, "Sentence edit undo failed")

  local table_line = "local settings = { enabled = true, count = 1 }"
  open("example.lua", { table_line })
  vim.api.nvim_win_set_cursor(0, { 1, 21 })
  keys("gs")
  assert(
    vim.deep_equal(vim.api.nvim_buf_get_lines(0, 0, -1, false), {
      "local settings = {",
      "  enabled = true,",
      "  count = 1",
      "}",
    }),
    "Lua split/join failed"
  )
  keys("u")
  assert(vim.api.nvim_get_current_line() == table_line, "Split/join undo failed")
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
print(
  "PASS: Python motions/indentation, function/scope/argument selections, sentence edits, split/join, and undo"
)
vim.cmd("qa!")
