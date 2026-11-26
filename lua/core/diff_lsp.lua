local M = {}

local uri_fields = {
  uri = true,
  targetUri = true,
  oldUri = true,
  newUri = true,
  scopeUri = true,
  documentUri = true,
  target = true,
}

-- Translate protocol locations, never document text, hover prose, or commands.
local function translate(value, from, to, field)
  if type(value) ~= "table" then
    return uri_fields[field] and value == from and to or value
  end
  local result = setmetatable({}, getmetatable(value))
  for key, item in pairs(value) do
    result[key == from and to or key] = translate(item, from, to, key)
  end
  return result
end

local blocked_methods = {
  ["textDocument/rename"] = true,
  ["textDocument/prepareRename"] = true,
  ["textDocument/codeAction"] = true,
  ["codeAction/resolve"] = true,
  ["textDocument/formatting"] = true,
  ["textDocument/rangeFormatting"] = true,
  ["textDocument/rangesFormatting"] = true,
  ["textDocument/onTypeFormatting"] = true,
  ["textDocument/willSaveWaitUntil"] = true,
  ["workspace/executeCommand"] = true,
  ["workspace/willCreateFiles"] = true,
  ["workspace/willRenameFiles"] = true,
  ["workspace/willDeleteFiles"] = true,
}

local function readonly_capabilities(capabilities)
  for _, key in ipairs({
    "renameProvider",
    "codeActionProvider",
    "documentFormattingProvider",
    "documentRangeFormattingProvider",
    "documentOnTypeFormattingProvider",
    "executeCommandProvider",
  }) do
    capabilities[key] = nil
  end
  if capabilities.workspace then
    capabilities.workspace.fileOperations = nil
  end
  if type(capabilities.textDocumentSync) == "table" then
    capabilities.textDocumentSync.willSave = nil
    capabilities.textDocumentSync.willSaveWaitUntil = nil
    capabilities.textDocumentSync.save = nil
  end
end

local function filter_diagnostics(result, head_uri, workspace)
  if type(result) ~= "table" then
    return result
  end
  if workspace and result.items then
    result.items = vim.tbl_filter(function(item)
      return item.uri == head_uri
    end, result.items)
  end
  if result.relatedDocuments then
    for uri in pairs(result.relatedDocuments) do
      if uri ~= head_uri then
        result.relatedDocuments[uri] = nil
      end
    end
  end
  return result
end

local function transport(command, file_uri, head_uri, record, closed)
  return function(dispatchers, config)
    -- A native restart may have been queued just before the preview closed.
    if closed() then
      vim.schedule(function()
        dispatchers.on_exit(0, 0)
      end)
      return {
        request = function()
          return false
        end,
        notify = function()
          return false
        end,
        is_closing = function()
          return true
        end,
        terminate = function() end,
      }
    end
    local instance = {}
    local function inactive()
      return instance.exited or closed()
    end
    local wrapped = vim.tbl_extend("force", dispatchers, {
      on_exit = function(...)
        instance.exited = true
        record.instances[instance.rpc] = nil
        return dispatchers.on_exit(...)
      end,
      notification = function(method, params)
        if inactive() then
          return
        end
        -- A second workspace analysis must not publish diagnostics into live files.
        if method == "textDocument/publishDiagnostics" and params.uri ~= file_uri then
          return
        end
        params = translate(params, file_uri, head_uri)
        if method == "$/progress" and type(params.value) == "table" then
          params.value = filter_diagnostics(params.value, head_uri, true)
        end
        return dispatchers.notification(method, params)
      end,
      server_request = function(method, params)
        if method == "workspace/applyEdit" then
          return { applied = false, failureReason = "Git HEAD is a read-only snapshot." }
        end
        if inactive() then
          return nil, { code = -32800, message = "The HEAD preview is closed." }
        end
        if method == "client/registerCapability" then
          params = vim.deepcopy(params)
          params.registrations = vim.tbl_filter(function(registration)
            return not blocked_methods[registration.method]
          end, params.registrations or {})
        end
        local result, err = dispatchers.server_request(method, translate(params, file_uri, head_uri))
        return translate(result, head_uri, file_uri), err
      end,
    })
    local rpc = vim.lsp.rpc.start(command, wrapped, {
      cwd = config.cmd_cwd,
      env = config.cmd_env,
      detached = config.detached,
    })
    instance.rpc = rpc
    record.instances[rpc] = instance
    local request, notify = rpc.request, rpc.notify
    rpc.request = function(method, params, callback, on_reply)
      if blocked_methods[method] then
        vim.schedule(function()
          callback({ code = -32600, message = "Git HEAD is a read-only snapshot." }, nil)
        end)
        return false
      end
      return request(method, translate(params, head_uri, file_uri), function(err, result, ...)
        -- Late diagnostic/location handlers can recreate a wiped virtual buffer.
        -- Shutdown must still complete so the dedicated process exits normally.
        if inactive() and method ~= "shutdown" then
          return
        end
        result = translate(result, file_uri, head_uri)
        if method == "initialize" and result and result.capabilities then
          readonly_capabilities(result.capabilities)
        elseif method == "textDocument/diagnostic" or method == "workspace/diagnostic" then
          result = filter_diagnostics(result, head_uri, method == "workspace/diagnostic")
        end
        return callback(err, result, ...)
      end, on_reply)
    end
    rpc.notify = function(method, params)
      return notify(method, translate(params, head_uri, file_uri))
    end
    return rpc
  end
end

--- Analyze the snapshot at the original path in separate language-server processes.
--- Imports, settings and interpreter come from the current project; only this
--- document is replaced by HEAD. Never send historical text to the live server.
function M.attach(source, baseline)
  local clients, seen, autocmds = {}, {}, {}
  local closed = false
  local file_uri, head_uri = vim.uri_from_bufnr(source), vim.uri_from_bufnr(baseline)
  vim.b[baseline].diffhead_source = source

  local function stop(source_id)
    local record = clients[source_id]
    clients[source_id], seen[source_id] = nil, nil
    if not record then
      return
    end
    record.closed = true
    for _, instance in pairs(record.instances) do
      if instance.client then
        instance.client:stop()
      else
        -- Native restart creates a new ID before initialization finishes.
        instance.rpc.terminate()
      end
    end
  end

  local function attach(client)
    if closed or seen[client.id] or client.config._diffhead_snapshot or not client.initialized then
      return
    end
    seen[client.id] = true
    -- A custom RPC factory could connect to the SAME backend. Sending HEAD to
    -- that backend as the original file would overwrite its live document.
    if type(client.config.cmd) ~= "table" then
      vim.notify(
        "HEAD keeps syntax highlighting: " .. client.name .. " uses a custom/shared LSP transport.",
        vim.log.levels.WARN,
        { title = "DiffHead" }
      )
      return
    end
    local config = vim.deepcopy(client.config)
    config.name = client.name .. " (HEAD)"
    config._diffhead_snapshot = true
    config.settings = vim.deepcopy(client.settings)
    config.workspace_folders = vim.deepcopy(client.workspace_folders)
    local record = { closed = false, instances = {} }
    clients[client.id] = record
    config.cmd = transport(config.cmd, file_uri, head_uri, record, function()
      return closed or record.closed
    end)
    local on_init = config.on_init
    config.on_init = function(snapshot, result)
      local instance = record.instances[snapshot.rpc]
      if instance then
        instance.client = snapshot
      end
      if on_init then
        for _, callback in ipairs(type(on_init) == "table" and on_init or { on_init }) do
          callback(snapshot, result)
        end
      end
    end
    -- Normal preview closure is quiet; preserve configured error reporting.
    local on_exit = config.on_exit
    config.on_exit = function(code, signal, id)
      if not closed and not record.closed and code ~= 0 and on_exit then
        for _, callback in ipairs(type(on_exit) == "table" and on_exit or { on_exit }) do
          callback(code, signal, id)
        end
      end
    end
    local ok, id, err = pcall(vim.lsp.start, config, {
      bufnr = baseline,
      reuse_client = function()
        return false
      end,
    })
    if ok and id then
      local snapshot = vim.lsp.get_client_by_id(id)
      local instance = snapshot and record.instances[snapshot.rpc]
      if instance then
        instance.client = snapshot
      end
      if closed or record.closed then
        if snapshot then
          snapshot:stop()
        end
      end
    else
      clients[client.id] = nil
      record.closed = true
      vim.notify(
        "Could not start " .. client.name .. " for HEAD: " .. tostring(ok and err or id),
        vim.log.levels.WARN,
        { title = "DiffHead" }
      )
    end
  end

  autocmds[#autocmds + 1] = vim.api.nvim_create_autocmd("LspAttach", {
    buffer = source,
    desc = "Attach HEAD language services when the live file's server is ready",
    callback = function(event)
      local client = vim.lsp.get_client_by_id(event.data.client_id)
      if client then
        attach(client)
      end
    end,
  })
  autocmds[#autocmds + 1] = vim.api.nvim_create_autocmd("LspDetach", {
    buffer = source,
    desc = "Stop the matching HEAD server when the live server detaches",
    callback = function(event)
      stop(event.data.client_id)
    end,
  })
  vim.api.nvim_create_autocmd("BufWipeout", {
    buffer = baseline,
    once = true,
    desc = "Stop language services for the closed HEAD snapshot",
    callback = function()
      closed = true
      for _, id in ipairs(autocmds) do
        pcall(vim.api.nvim_del_autocmd, id)
      end
      for _, source_id in ipairs(vim.tbl_keys(clients)) do
        stop(source_id)
      end
    end,
  })
  for _, client in ipairs(vim.lsp.get_clients({ bufnr = source })) do
    attach(client)
  end
end

--- Restart the live file's servers from either side of a HEAD comparison.
function M.restart()
  local current = vim.api.nvim_get_current_buf()
  local source = vim.b[current].diffhead_source or current
  if not vim.api.nvim_buf_is_valid(source) or not vim.api.nvim_buf_is_loaded(source) then
    vim.notify("The live file is no longer open.", vim.log.levels.WARN, { title = "DiffHead" })
    return
  end
  vim.api.nvim_buf_call(source, function()
    vim.cmd("lsp restart")
  end)
end

return M
