local M = {}
local deleting = setmetatable({}, { __mode = "k" })

---@param picker snacks.Picker
function M.bufdelete(picker)
  if picker.closed or deleting[picker] then
    return
  end
  local buffers = {}
  for _, item in ipairs(picker:selected({ fallback = true })) do
    if item.buf then
      buffers[#buffers + 1] = item.buf
    else
      Snacks.notify.warn("Only open buffers can be deleted", { title = "Snacks Picker" })
    end
  end
  deleting[picker] = true
  picker.preview:reset()

  local function finish()
    deleting[picker] = nil
    if not picker.closed then
      picker:refresh()
    end
  end

  -- Wait for each Oil save; canceling stops the remaining selected deletions.
  local function close_next(index)
    if picker.closed or not buffers[index] then
      finish()
      return
    end
    require("core.buffer_actions").close(buffers[index], function(closed)
      if closed then
        vim.schedule(function()
          close_next(index + 1)
        end)
      else
        finish()
      end
    end)
  end
  close_next(1)
end

return M
