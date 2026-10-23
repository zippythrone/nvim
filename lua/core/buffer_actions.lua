local M = {}

local function pending_oil()
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.bo[buf].filetype == "oil" and vim.bo[buf].modified then
      return buf
    end
  end
end

local function save_oil(on_saved, on_failed)
  local pending = pending_oil()
  if not pending then
    on_saved()
    return
  end

  -- Oil saves all edited directories asynchronously, including hidden buffers.
  local ok, err = pcall(vim.api.nvim_buf_call, pending, function()
    require("oil").save(nil, function(save_err)
      if save_err then
        if save_err ~= "Canceled" then
          vim.notify(save_err, vim.log.levels.ERROR, { title = "Oil" })
        end
        if on_failed then
          on_failed()
        end
        return
      end
      on_saved()
    end)
  end)
  if not ok then
    vim.notify(tostring(err), vim.log.levels.ERROR, { title = "Oil" })
    if on_failed then
      on_failed()
    end
  end
end

---@param buf? integer
---@param on_done? fun(closed: boolean) Called after closing, cancellation, or a save error.
function M.close(buf, on_done)
  buf = buf or vim.api.nvim_get_current_buf()
  local done = on_done or function() end
  if not vim.api.nvim_buf_is_valid(buf) then
    done(true)
    return
  end

  local function delete(force)
    local ok, err = pcall(Snacks.bufdelete, { buf = buf, force = force })
    if not ok then
      vim.notify(tostring(err), vim.log.levels.ERROR, { title = "Close buffer" })
    end
    done(ok and not vim.api.nvim_buf_is_loaded(buf))
  end

  if vim.bo[buf].filetype ~= "oil" or not vim.bo[buf].modified then
    delete(false)
    return
  end

  local ok, choice = pcall(vim.fn.confirm, "Save pending Oil changes?", "&Yes\n&No\n&Cancel", 3)
  if not ok then
    done(false)
    return
  end
  if choice == 1 then
    save_oil(function()
      -- Recheck in case another edit was made before the save completed.
      M.close(buf, done)
    end, function()
      done(false)
    end)
  elseif choice == 2 then
    delete(true)
  else
    done(false)
  end
end

function M.save_and_quit()
  save_oil(function()
    vim.cmd.wqall()
  end)
end

function M.quit()
  if not pending_oil() then
    vim.cmd.quitall()
    return
  end

  local ok, choice = pcall(vim.fn.confirm, "Quit with unsaved changes?", "&Save all\n&Discard all\n&Cancel", 3)
  if not ok then
    return
  end
  if choice == 1 then
    M.save_and_quit()
  elseif choice == 2 then
    vim.cmd.quitall({ bang = true })
  end
end

return M
