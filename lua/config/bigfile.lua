local M = {}

function M.configure_buffer(ctx)
  -- Snacks' default :NoMatchParen disables highlighting in every buffer.
  -- Bound the search here while keeping pair navigation available.
  local b = vim.b[ctx.buf]
  b.matchparen_timeout = 10
  b.matchparen_insert_timeout = 10
  b.completion = false
  b.snacks_indent = false
  b.snacks_scope = false
  Snacks.util.wo(0, { foldmethod = "manual", statuscolumn = "", conceallevel = 0 })
  vim.schedule(function()
    if vim.api.nvim_buf_is_valid(ctx.buf) and vim.bo[ctx.buf].filetype == "bigfile" then
      vim.bo[ctx.buf].syntax = ctx.ft
    end
  end)
end

function M.setup()
  local opts = Snacks.config.get("bigfile", { size = 1.5 * 1024 * 1024, line_length = 1000 })
  if opts.enabled == false then
    return
  end

  -- Snacks compares the filetype candidate with the buffer's literal name.
  -- Neovim can canonicalize one but not the other when opening a symlink.
  -- Register a distinct, higher-priority pattern so Snacks' later setup cannot
  -- replace this detector; its normal bigfile FileType handler still runs.
  vim.filetype.add({
    pattern = {
      [".+"] = {
        function(path, buf)
          if not path or not buf or vim.bo[buf].filetype == "bigfile" then
            return
          end
          local name = vim.api.nvim_buf_get_name(buf)
          local normalize = function(value)
            return vim.fs.normalize(value, { expand_env = false })
          end
          if normalize(path) ~= normalize(name) then
            local candidate, actual = vim.uv.fs_realpath(path), vim.uv.fs_realpath(name)
            if not candidate or candidate ~= actual then
              return
            end
          end
          local stat = vim.uv.fs_stat(name)
          if not stat or stat.type ~= "file" or stat.size <= 0 then
            return
          end
          local lines = vim.api.nvim_buf_line_count(buf)
          if stat.size > opts.size or (stat.size - lines) / lines > opts.line_length then
            return "bigfile"
          end
        end,
        { priority = 1 },
      },
    },
  })
end

return M
