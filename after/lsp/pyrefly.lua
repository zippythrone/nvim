local function normalize_base_uri(base)
  local uri = type(base) == "table" and base.uri or base
  if type(uri) ~= "string" or not vim.startswith(uri, "file:///") then
    return base
  end
  -- Normalize paths instead of trimming URI slashes, preserving filesystem roots.
  local path = vim.fs.normalize(vim.uri_to_fname(uri), {
    expand_env = false,
    win = uri:match("^file:///%a:") ~= nil,
  })
  local normalized = vim.uri_from_fname(path)
  if type(base) == "table" then
    base.uri = normalized
    return base
  end
  return normalized
end

return {
  handlers = {
    ["client/registerCapability"] = function(err, params, ctx, config)
      if err or type(params) ~= "table" or type(params.registrations) ~= "table" then
        return
      end
      -- Neovim 0.12 appends '/' to RelativePattern roots without normalizing
      -- Pyrefly's trailing slash, so file changes never match the resulting '//'.
      for _, registration in ipairs(params.registrations or {}) do
        if registration.method == "workspace/didChangeWatchedFiles" then
          for _, watcher in ipairs(vim.tbl_get(registration, "registerOptions", "watchers") or {}) do
            local pattern = watcher.globPattern
            if type(pattern) == "table" then
              pattern.baseUri = normalize_base_uri(pattern.baseUri)
            end
          end
        end
      end
      return vim.lsp.handlers["client/registerCapability"](err, params, ctx, config)
    end,
  },
}
