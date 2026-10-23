-- Run from this repository; no plugins or language server are required:
-- NVIM_LOG_FILE=/tmp/nvim-pyrefly-watchers.log nvim --headless -u NONE -i NONE -l tests/pyrefly_watchers.lua
local method = "client/registerCapability"
local canonical = vim.lsp.handlers[method]
local calls = {}
vim.lsp.handlers[method] = function(err, params, ctx, config)
  calls[#calls + 1] = { err = err, params = params, ctx = ctx, config = config }
  return "delegated"
end
local handler = dofile("after/lsp/pyrefly.lua").handlers[method]
local folder = { uri = "file:///external/dependencies/", name = "Dependencies" }
local watchers = {
  { globPattern = { baseUri = "file:///project/", pattern = "**/*.py" }, kind = 7 },
  { globPattern = { baseUri = folder, pattern = "**/*.pyi" } },
  { globPattern = { baseUri = "file:///project%20space/$HOME/", pattern = "**/*.py" } },
  { globPattern = { baseUri = "file:///", pattern = "**/*.py" } },
  { globPattern = { baseUri = "file:///C:/", pattern = "**/*.py" } },
  { globPattern = { baseUri = "file:///C:/project/", pattern = "**/*.py" } },
  { globPattern = { baseUri = "file://server/share/", pattern = "**/*.py" } },
  { globPattern = { baseUri = "untitled:buffer/", pattern = "**/*.py" } },
  { globPattern = "/already/absolute/**/*.py" },
  { globPattern = { pattern = "**/*.py" } },
}
local untouched = {
  method = "textDocument/hover",
  registerOptions = { watchers = { { globPattern = { baseUri = "file:///untouched/" } } } },
}
local params = {
  registrations = {
    { method = "workspace/didChangeWatchedFiles", registerOptions = { watchers = watchers } },
    untouched,
    { method = "workspace/didChangeWatchedFiles" },
  },
}
local ctx, config = { client_id = 17 }, { marker = true }
assert(handler(nil, params, ctx, config) == "delegated")
assert(calls[1].params == params and calls[1].ctx == ctx and calls[1].config == config)
assert(watchers[1].globPattern.baseUri == "file:///project" and watchers[1].kind == 7)
assert(folder.uri == "file:///external/dependencies" and folder.name == "Dependencies")
assert(watchers[3].globPattern.baseUri == "file:///project%20space/$HOME")
assert(watchers[4].globPattern.baseUri == "file:///" and watchers[5].globPattern.baseUri == "file:///C:/")
assert(watchers[6].globPattern.baseUri == "file:///C:/project")
assert(watchers[7].globPattern.baseUri == "file://server/share/")
assert(watchers[8].globPattern.baseUri == "untitled:buffer/")
assert(watchers[9].globPattern == "/already/absolute/**/*.py" and watchers[10].globPattern.baseUri == nil)
assert(untouched.registerOptions.watchers[1].globPattern.baseUri == "file:///untouched/")
-- Use Neovim's actual registration and filtering, replacing only the OS watcher
-- so this test also runs without platform file events or an installed server.
local watchfiles = require("vim.lsp._watchfiles")
local original_watch, original_client = watchfiles._watchfunc, vim.lsp.get_client_by_id
local watches, events = {}, {}
local client = {
  id = 17,
  name = "pyrefly",
  workspace_folders = { { uri = "file:///project", name = "Project" } },
  capabilities = { workspace = { didChangeWatchedFiles = { dynamicRegistration = true } } },
  notify = function(_, notification, changes)
    assert(notification == "workspace/didChangeWatchedFiles")
    vim.list_extend(events, changes.changes)
  end,
}
vim.lsp.get_client_by_id = function(id)
  assert(id == client.id)
  return client
end
watchfiles._watchfunc = function(base, opts, callback)
  watches[base] = { opts = opts, callback = callback }
  return function() end
end
local registration = {
  id = "pyrefly-regression",
  method = "workspace/didChangeWatchedFiles",
  registerOptions = { watchers = { watchers[1], watchers[2] } },
}
watchfiles.register(registration, client.id)
for _, fixture in ipairs({ { "/project", "module.py" }, { "/external/dependencies", "module.pyi" } }) do
  local watch = assert(watches[fixture[1]], "External dependency watch root must be retained")
  local file = fixture[1] .. "/" .. fixture[2]
  assert(watch.opts.include_pattern:match(file), "Registered watcher must accept the real file path")
  assert(not watch.opts.include_pattern:match(fixture[1] .. "/ignored.txt"))
  watch.callback(file, vim._watch.FileChangeType.Created)
end
assert(
  vim.wait(1000, function()
    return #events == 2
  end),
  "Both workspace and external file changes must reach the server"
)
assert(events[1].uri == "file:///project/module.py" and events[1].type == 1)
assert(events[2].uri == "file:///external/dependencies/module.pyi" and events[2].type == 1)
watchfiles.unregister({ id = registration.id, method = registration.method }, client.id)
watchfiles._watchfunc, vim.lsp.get_client_by_id = original_watch, original_client
handler(nil, params, ctx, config)
assert(#calls == 2 and folder.uri == "file:///external/dependencies", "Normalization must be idempotent")
handler({ message = "failed" }, params, ctx, config)
handler(nil, nil, ctx, config)
handler(nil, {}, ctx, config)
assert(#calls == 2, "Invalid responses must not reach the standard registration handler")
vim.lsp.handlers[method] = canonical
print("Pyrefly watcher regression passed")
vim.cmd("qa!")
