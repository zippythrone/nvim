-- Run from this repository; Git and Neovim are required, but no LSP executable:
-- NVIM_LOG_FILE=/tmp/nvim-diff-head.log nvim --headless -u NONE -i NONE -l tests/diff_head.lua
vim.opt.rtp:prepend(vim.fn.getcwd())
vim.o.hidden, vim.o.swapfile = true, false
local notices = {}
vim.notify = function(message)
  notices[#notices + 1] = message
end
local function wait_for(predicate, message)
  assert(vim.wait(2000, predicate), message or "Timed out")
end
local function equal(actual, expected, message)
  assert(vim.deep_equal(actual, expected), (message or "Values differ") .. "\n" .. vim.inspect(actual))
end
local base = vim.fn.tempname()
vim.fn.mkdir(base, "p")
base = assert(vim.uv.fs_realpath(base))
local function git(...)
  local args = { "git", "-C", base }
  vim.list_extend(args, { ... })
  local result = vim.system(args, { text = true }):wait()
  assert(result.code == 0, result.stderr)
  return result.stdout
end
git("init", "-q")
local file = base .. "/module space [x].lua"
vim.fn.writefile({ "local answer = 1" }, file)
local bom_file, link = base .. "/bom.lua", base .. "/link.lua"
vim.fn.writefile({ "\239\187\191return 42" }, bom_file)
assert(vim.uv.fs_symlink("bom.lua", link))
git("add", "--", file, bom_file, link)
git("-c", "user.name=DiffHead Test", "-c", "user.email=diff-head@example.invalid", "commit", "-qm", "fixture")
vim.fn.writefile({ "local answer = 2" }, file)
git("add", "--", file)
vim.cmd.edit(file)
local source = vim.api.nvim_get_current_buf()
vim.bo[source].filetype = "lua"
vim.api.nvim_buf_set_lines(source, 0, -1, false, { "local answer = 3" })
local source_uri = vim.uri_from_bufnr(source)
local other_file = base .. "/other.lua"
vim.fn.writefile({ "return {}" }, other_file)
local other = vim.fn.bufadd(other_file)
vim.fn.bufload(other)
local other_uri = vim.uri_from_bufnr(other)
local range = { start = { line = 0, character = 0 }, ["end"] = { line = 0, character = 5 } }

-- Exercise Neovim's real client lifecycle; replace only the server transport.
local original_start = vim.lsp.rpc.start
local servers, hover_text = {}, ""
local defer_next_initialize = false
vim.lsp.rpc.start = function(cmd, dispatchers, extra)
  equal(cmd, { "diff-head-test-server", "--stdio" })
  local server = {
    dispatchers = dispatchers,
    spawn = vim.deepcopy(extra),
    requests = {},
    notifications = {},
    documents = {},
  }
  servers[#servers + 1] = server
  local next_id, closed = 0, false
  local function stop()
    if closed then
      return
    end
    closed, server.closed = true, true
    vim.schedule(function()
      dispatchers.on_exit(0, 0)
    end)
  end
  return {
    request = function(method, params, callback, notify_reply)
      next_id = next_id + 1
      local id = next_id
      server.requests[#server.requests + 1] = { method = method, params = vim.deepcopy(params) }
      local result = vim.NIL
      if method == "initialize" then
        server.initialize = vim.deepcopy(params)
        result = {
          capabilities = {
            textDocumentSync = { openClose = true, change = 1 },
            definitionProvider = true,
            hoverProvider = true,
            semanticTokensProvider = {
              legend = { tokenTypes = { "variable" }, tokenModifiers = {} },
              full = true,
            },
            renameProvider = { prepareProvider = true },
            codeActionProvider = true,
            documentFormattingProvider = true,
            documentRangeFormattingProvider = true,
            executeCommandProvider = { commands = { "test.mutate" } },
            diagnosticProvider = { interFileDependencies = true, workspaceDiagnostics = true },
          },
        }
      elseif method == "textDocument/definition" then
        result = {
          { uri = params.textDocument.uri, range = range },
          { uri = other_uri, range = range },
        }
      elseif method == "textDocument/hover" then
        result = { contents = { kind = "markdown", value = hover_text } }
      elseif method == "textDocument/semanticTokens/full" then
        result = { data = { 0, 6, 6, 0, 0 } }
      elseif method == "textDocument/diagnostic" then
        result = {
          kind = "full",
          items = { { range = range, message = "pull diagnostic" } },
          relatedDocuments = {
            [source_uri] = { kind = "full", items = {} },
            [other_uri] = { kind = "full", items = {} },
          },
        }
      elseif method == "workspace/diagnostic" then
        result = {
          items = {
            { uri = source_uri, kind = "full", items = {} },
            { uri = other_uri, kind = "full", items = {} },
          },
        }
      end
      local function reply()
        callback(nil, result, id)
        if notify_reply then
          notify_reply(id)
        end
      end
      if method == "initialize" and defer_next_initialize then
        defer_next_initialize = false
        server.pending_initialize = reply
      elseif method == "workspace/diagnostic" and server.defer_workspace then
        server.pending_workspace = reply
      else
        vim.schedule(reply)
      end
      return true, id
    end,
    notify = function(method, params)
      server.notifications[#server.notifications + 1] = { method = method, params = vim.deepcopy(params) }
      if method == "textDocument/didOpen" then
        server.documents[params.textDocument.uri] = params.textDocument.text
      elseif method == "textDocument/didChange" then
        server.documents[params.textDocument.uri] = params.contentChanges[1].text
      elseif method == "exit" then
        stop()
      end
      return true
    end,
    is_closing = function()
      return closed
    end,
    terminate = stop,
  }
end

local initialized, attached = {}, {}
local registrations = 0
local native_register = vim.lsp.handlers["client/registerCapability"]
local function start_live(buf, name, cmd)
  local id = assert(vim.lsp.start({
    name = name or "diff-head-probe",
    cmd = cmd or { "diff-head-test-server", "--stdio" },
    root_dir = base,
    workspace_folders = { { uri = vim.uri_from_fname(base), name = "Fixture" } },
    cmd_cwd = base,
    cmd_env = { DIFF_HEAD_TEST_ENV = "preserved" },
    detached = false,
    settings = { Probe = { enabled = true } },
    init_options = { marker = "preserved" },
    before_init = function(params)
      params.initializationOptions.before_init = true
    end,
    on_init = function(client)
      initialized[client.id] = true
    end,
    on_attach = function(client, attached_buf)
      attached[client.id] = attached_buf
    end,
    flags = { debounce_text_changes = 0 },
    handlers = {
      ["client/registerCapability"] = function(...)
        registrations = registrations + 1
        return native_register(...)
      end,
    },
  }, {
    bufnr = buf,
    reuse_client = function()
      return false
    end,
  }))
  wait_for(function()
    return attached[id] == buf
  end, "Source LSP did not attach")
  return assert(vim.lsp.get_client_by_id(id))
end
local live = start_live(source)
local live_server = servers[1]
wait_for(function()
  return live_server.documents[source_uri] ~= nil
end)
local original_win, original_tab = vim.api.nvim_get_current_win(), vim.api.nvim_get_current_tabpage()
local tab_count = #vim.api.nvim_list_tabpages()
require("core.diff").setup()
vim.cmd.DiffHead()
assert(#vim.api.nvim_list_tabpages() == tab_count + 1)
assert(vim.api.nvim_get_current_buf() == source, "The working pane must reuse the live buffer")
local baseline, head_win
for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
  local buf = vim.api.nvim_win_get_buf(win)
  assert(vim.wo[win].diff)
  if buf ~= source then
    baseline, head_win = buf, win
  end
end
assert(baseline and head_win)
equal(
  vim.api.nvim_buf_get_lines(baseline, 0, -1, false),
  { "local answer = 1" },
  "HEAD must not use the index"
)
equal(vim.api.nvim_buf_get_lines(source, 0, -1, false), { "local answer = 3" })
equal(vim.fn.readfile(file), { "local answer = 2" }, "DiffHead must not save the source")
assert(vim.bo[source].modified and vim.api.nvim_win_get_buf(original_win) == source)
assert(vim.bo[baseline].buftype == "nofile" and vim.bo[baseline].filetype == "lua")
assert(vim.bo[baseline].readonly and not vim.bo[baseline].modifiable)
assert(not pcall(vim.api.nvim_buf_set_lines, baseline, 0, -1, false, { "overwrite" }))
local baseline_uri = vim.uri_from_bufnr(baseline)
wait_for(function()
  return #vim.lsp.get_clients({ bufnr = baseline }) == 1
end, "HEAD LSP did not attach")
local head_client = vim.lsp.get_clients({ bufnr = baseline })[1]
local head_server = servers[2]
assert(head_client.id ~= live.id and not head_client.attached_buffers[source])
assert(not live.attached_buffers[baseline])
wait_for(function()
  return head_server.documents[source_uri] ~= nil
end)
assert(head_server.documents[source_uri] == "local answer = 1\n")
assert(live_server.documents[source_uri] == "local answer = 3\n")
assert(head_server.documents[baseline_uri] == nil, "The server must see the original file URI")
equal(head_server.spawn.env, live_server.spawn.env, "Server environment was lost")
assert(head_server.spawn.cwd == base and head_server.spawn.detached == false)
equal(head_client.settings, live.settings)
equal(head_client.workspace_folders, live.workspace_folders)
assert(head_server.initialize.rootUri == vim.uri_from_fname(base))
equal(head_server.initialize.initializationOptions, live_server.initialize.initializationOptions)
assert(initialized[head_client.id] and attached[head_client.id] == baseline)
assert(head_client:supports_method("textDocument/semanticTokens/full", baseline))
assert(
  live:supports_method("textDocument/rename", source),
  "HEAD guards must not change the live client's capabilities"
)

local function request(client, method, params, buf)
  local done, response, response_error = false, nil, nil
  client:request(method, params, function(err, result)
    done, response, response_error = true, result, err
  end, buf)
  wait_for(function()
    return done
  end, "Request did not complete: " .. method)
  return response, response_error
end
local definition = request(head_client, "textDocument/definition", {
  textDocument = { uri = baseline_uri },
  position = { line = 0, character = 0 },
}, baseline)
assert(definition[1].uri == baseline_uri and definition[2].uri == other_uri)
hover_text = "Literal URI text: " .. source_uri .. " and " .. baseline_uri
local hover = request(
  head_client,
  "textDocument/hover",
  { textDocument = { uri = baseline_uri }, position = { line = 0, character = 0 } },
  baseline
)
assert(hover.contents.value == hover_text, "URI-shaped prose must not be rewritten")
local workspace = request(head_client, "workspace/diagnostic", { previousResultIds = {} }, baseline)
assert(#workspace.items == 1 and workspace.items[1].uri == baseline_uri)
local diagnostic =
  request(head_client, "textDocument/diagnostic", { textDocument = { uri = baseline_uri } }, baseline)
assert(
  #diagnostic.items == 1 and diagnostic.items[1].message == "pull diagnostic",
  "Pull diagnostics must retain their non-URI items"
)
assert(diagnostic.relatedDocuments[baseline_uri] and not diagnostic.relatedDocuments[other_uri])
live_server.dispatchers.notification(
  "textDocument/publishDiagnostics",
  { uri = source_uri, diagnostics = { { range = range, message = "live diagnostic" } } }
)
head_server.dispatchers.notification(
  "textDocument/publishDiagnostics",
  { uri = source_uri, diagnostics = { { range = range, message = "HEAD diagnostic" } } }
)
head_server.dispatchers.notification(
  "textDocument/publishDiagnostics",
  { uri = other_uri, diagnostics = { { range = range, message = "unrelated HEAD diagnostic" } } }
)
local function has_diagnostic(buf, message)
  for _, item in ipairs(vim.diagnostic.get(buf)) do
    if item.message == message then
      return true
    end
  end
  return false
end
wait_for(function()
  return has_diagnostic(baseline, "HEAD diagnostic")
end)
assert(has_diagnostic(source, "live diagnostic") and not has_diagnostic(source, "HEAD diagnostic"))
assert(#vim.diagnostic.get(other) == 0, "HEAD diagnostics must not leak into other files")

local edit = { changes = { [source_uri] = { { range = range, newText = "CORRUPT" } } } }
local applied = head_server.dispatchers.server_request("workspace/applyEdit", { edit = edit })
assert(applied.applied == false, "A baseline server must not apply workspace edits")
equal(vim.api.nvim_buf_get_lines(source, 0, -1, false), { "local answer = 3" })
for _, method in ipairs({
  "textDocument/rename",
  "textDocument/codeAction",
  "textDocument/formatting",
  "textDocument/rangeFormatting",
  "workspace/executeCommand",
}) do
  assert(not head_client:supports_method(method, baseline), "Mutable capability advertised: " .. method)
end
head_server.dispatchers.server_request("client/registerCapability", {
  registrations = {
    { id = "rename-must-remain-disabled", method = "textDocument/rename", registerOptions = {} },
    { id = "format-must-remain-disabled", method = "textDocument/formatting", registerOptions = {} },
  },
})
assert(not head_client:supports_method("textDocument/rename", baseline))
assert(not head_client:supports_method("textDocument/formatting", baseline))
for _, method in ipairs({
  "textDocument/rename",
  "textDocument/prepareRename",
  "textDocument/codeAction",
  "textDocument/formatting",
  "textDocument/rangeFormatting",
  "textDocument/onTypeFormatting",
  "textDocument/willSaveWaitUntil",
  "workspace/executeCommand",
  "workspace/willRenameFiles",
}) do
  local count = #head_server.requests
  head_client:request(method, { textDocument = { uri = baseline_uri } }, function() end, baseline)
  assert(#head_server.requests == count, "Read-only request reached the server: " .. method)
end

vim.api.nvim_buf_set_lines(source, 0, -1, false, { "local answer = 4" })
wait_for(function()
  return live_server.documents[source_uri] == "local answer = 4\n"
end)
assert(head_server.documents[source_uri] == "local answer = 1\n")
-- Bypass the buffer lock only to exercise didChange URI translation.
local literal = "-- " .. baseline_uri
vim.bo[baseline].modifiable = true
vim.api.nvim_buf_set_lines(baseline, 0, -1, false, { literal })
vim.bo[baseline].modifiable = false
wait_for(function()
  return head_server.documents[source_uri] == literal .. "\n"
end)
assert(live_server.documents[source_uri] == "local answer = 4\n")
-- A pending native workspace-diagnostic handler would recreate a wiped URI.
head_server.defer_workspace = true
vim.lsp.diagnostic._workspace_diagnostics({ client_id = head_client.id })
assert(head_server.pending_workspace, "Expected a pending workspace diagnostic request")
vim.cmd.tabclose()
assert(not vim.api.nvim_buf_is_valid(baseline))
head_server.pending_workspace()
wait_for(function()
  return head_server.closed
end, "Closing HEAD must stop its dedicated server")
for _, buf in ipairs(vim.api.nvim_list_bufs()) do
  assert(vim.api.nvim_buf_get_name(buf) ~= baseline_uri, "Late diagnostics recreated the closed HEAD buffer")
end
local function assert_registration_rejected(server)
  local before_registration = registrations
  local late_result, late_error = server.dispatchers.server_request("client/registerCapability", {
    registrations = {
      {
        id = "late-watch-must-not-start",
        method = "workspace/didChangeWatchedFiles",
        registerOptions = { watchers = { { globPattern = "**/*.lua" } } },
      },
    },
  })
  assert(
    late_result == nil and late_error and late_error.code == -32800,
    "Retired HEAD must cancel server requests"
  )
  assert(registrations == before_registration, "Late capability registration reached the handler")
end
assert_registration_rejected(head_server)
assert(not vim.api.nvim_buf_is_valid(baseline) and not live:is_stopped())
assert(vim.api.nvim_get_current_tabpage() == original_tab and not vim.wo[original_win].diff)
equal(vim.api.nvim_buf_get_lines(source, 0, -1, false), { "local answer = 4" })
assert(vim.bo[source].modified)

local function empty_pair(label)
  local path = base .. "/" .. label .. ".lua"
  vim.fn.writefile({ "return 1" }, path)
  local src = vim.fn.bufadd(path)
  vim.fn.bufload(src)
  vim.bo[src].filetype = "lua"
  local head = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_name(head, "diffhead://" .. head .. "/HEAD" .. path)
  vim.api.nvim_buf_set_lines(head, 0, -1, false, { "return 0" })
  vim.bo[head].filetype = "lua"
  require("core.diff_lsp").attach(src, head)
  return src, head
end
local late_source, late_head = empty_pair("late")
local count = #servers
assert(#vim.lsp.get_clients({ bufnr = late_head }) == 0)
local late_live = start_live(late_source, "late-probe")
wait_for(function()
  return #vim.lsp.get_clients({ bufnr = late_head }) == 1
end, "Late source attachment was missed")
assert(#servers == count + 2)
local late_clone = vim.lsp.get_clients({ bufnr = late_head })[1]
local retired_server = servers[#servers]
vim.lsp.buf_detach_client(late_source, late_live.id)
wait_for(function()
  return late_clone:is_stopped()
end, "Source detach must stop its HEAD client")
assert(not late_live:is_stopped())
assert_registration_rejected(retired_server)
assert(vim.lsp.buf_attach_client(late_source, late_live.id))
wait_for(function()
  local clients = vim.lsp.get_clients({ bufnr = late_head })
  return #clients == 1 and clients[1].id ~= late_clone.id
end, "Reattaching the source must restart HEAD services")
assert_registration_rejected(retired_server)
late_clone = vim.lsp.get_clients({ bufnr = late_head })[1]
vim.api.nvim_buf_delete(late_head, { force = true })
wait_for(function()
  return late_clone:is_stopped()
end)
assert(not late_live:is_stopped())

-- Restart from HEAD must refresh the live file and its associated snapshot.
local restart_source, restart_head = empty_pair("restart")
local restart_live = start_live(restart_source, "restart-probe")
wait_for(function()
  return #vim.lsp.get_clients({ bufnr = restart_head }) == 1
end)
local restart_clone = vim.lsp.get_clients({ bufnr = restart_head })[1]
local before_window = vim.api.nvim_get_current_win()
vim.api.nvim_buf_call(restart_head, function()
  require("core.diff_lsp").restart()
  assert(vim.api.nvim_get_current_buf() == restart_head, "Restart moved out of the HEAD pane")
end)
assert(vim.api.nvim_get_current_win() == before_window)
wait_for(function()
  local active = vim.lsp.get_clients({ bufnr = restart_source })
  local snapshot = vim.lsp.get_clients({ bufnr = restart_head })
  return #active == 1
    and active[1].id ~= restart_live.id
    and #snapshot == 1
    and snapshot[1].id ~= restart_clone.id
end, "HEAD restart must rebuild both the live server and its snapshot")
assert(restart_live:is_stopped() and restart_clone:is_stopped())
restart_live = vim.lsp.get_clients({ bufnr = restart_source })[1]
restart_clone = vim.lsp.get_clients({ bufnr = restart_head })[1]

-- Direct native restart in HEAD is supported too; its new ID must be tracked.
vim.api.nvim_buf_call(restart_head, function()
  vim.cmd("lsp restart")
end)
wait_for(function()
  local snapshot = vim.lsp.get_clients({ bufnr = restart_head })
  return #snapshot == 1 and snapshot[1].id ~= restart_clone.id
end, "Native HEAD restart did not finish")
restart_clone = vim.lsp.get_clients({ bufnr = restart_head })[1]
local restarted_server = servers[#servers]
assert(restarted_server.documents[vim.uri_from_bufnr(restart_source)] == "return 0\n")
vim.api.nvim_buf_delete(restart_head, { force = true })
wait_for(function()
  return restart_clone:is_stopped() and restarted_server.closed
end, "Closing HEAD leaked the replacement server")
assert(not restart_live:is_stopped())
assert_registration_rejected(restarted_server)

-- Closing while the replacement initializes must terminate it, without waiting
-- for an initialization callback that the retired preview deliberately ignores.
local pending_source, pending_head = empty_pair("pending-restart")
local pending_live = start_live(pending_source, "pending-restart-probe")
wait_for(function()
  return #vim.lsp.get_clients({ bufnr = pending_head }) == 1
end)
defer_next_initialize = true
vim.api.nvim_buf_call(pending_head, function()
  vim.cmd("lsp restart")
end)
wait_for(function()
  return servers[#servers].pending_initialize ~= nil
end)
local pending_server = servers[#servers]
vim.api.nvim_buf_delete(pending_head, { force = true })
wait_for(function()
  return pending_server.closed
end, "Uninitialized replacement leaked")
pending_server.pending_initialize()
wait_for(function()
  return #vim.lsp.get_clients({ name = "pending-restart-probe (HEAD)", _uninitialized = true }) == 0
end, "Retired initialization revived the replacement client")
assert(not pending_live:is_stopped())

-- A restart queued before a wipe must not launch another backend afterward.
local queued_source, queued_head = empty_pair("queued-restart")
local queued_live = start_live(queued_source, "queued-restart-probe")
wait_for(function()
  return #vim.lsp.get_clients({ bufnr = queued_head }) == 1
end)
count = #servers
vim.api.nvim_buf_call(queued_head, function()
  vim.cmd("lsp restart")
end)
vim.api.nvim_buf_delete(queued_head, { force = true })
vim.wait(100)
assert(#servers == count, "A queued native restart launched a server for a closed preview")
assert(#vim.lsp.get_clients({ name = "queued-restart-probe (HEAD)", _uninitialized = true }) == 0)
assert(not queued_live:is_stopped())

local abandoned_source, abandoned_head = empty_pair("abandoned")
vim.api.nvim_buf_delete(abandoned_head, { force = true })
count = #servers
start_live(abandoned_source, "abandoned-probe")
vim.wait(50)
assert(#servers == count + 1, "A wiped baseline must not start a delayed clone")

-- A custom transport can share a backend, so it must never receive HEAD text.
local shared_source, shared_head = empty_pair("shared")
local factories = 0
count = #servers
local shared_live = start_live(shared_source, "shared-probe", function(dispatchers, config)
  factories = factories + 1
  return vim.lsp.rpc.start({ "diff-head-test-server", "--stdio" }, dispatchers, {
    cwd = config.cmd_cwd,
    env = config.cmd_env,
    detached = config.detached,
  })
end)
assert(factories == 1 and #servers == count + 1)
assert(#vim.lsp.get_clients({ bufnr = shared_head }) == 0)
assert(servers[#servers].documents[vim.uri_from_bufnr(shared_source)] == "return 1\n")
vim.api.nvim_buf_delete(shared_head, { force = true })
assert(not shared_live:is_stopped())

-- Git includes a UTF-8 BOM in the blob, while Neovim keeps it outside the text.
vim.cmd.edit(bom_file)
local bom_source = vim.api.nvim_get_current_buf()
assert(vim.bo[bom_source].bomb)
vim.cmd.DiffHead()
assert(#vim.api.nvim_list_tabpages() == tab_count + 1)
local bom_head = vim.fn.winbufnr(vim.fn.winnr("h"))
assert(bom_head ~= bom_source and vim.bo[bom_head].bomb)
equal(vim.api.nvim_buf_get_lines(bom_head, 0, -1, false), { "return 42" })
assert(vim.fn.diff_hlID(1, 1) == 0, "A clean UTF-8 BOM file must not show a change")
vim.cmd.tabclose()
vim.api.nvim_buf_delete(bom_source, {})

-- Git stores the link text, but Neovim edits the target contents.
vim.cmd.edit(link)
assert(vim.api.nvim_buf_get_name(0) == link)
local before_link = #notices
vim.cmd.DiffHead()
assert(#vim.api.nvim_list_tabpages() == tab_count, "A symbolic link must not open a misleading diff")
assert(#notices > before_link and notices[#notices]:find("target", 1, true))

vim.cmd.edit(base .. "/untracked.lua")
tab_count = #vim.api.nvim_list_tabpages()
local notice_count = #notices
vim.cmd.DiffHead()
assert(#vim.api.nvim_list_tabpages() == tab_count and #notices > notice_count)
for _, client in ipairs(vim.lsp.get_clients()) do
  client:stop(true)
end
vim.lsp.rpc.start = original_start
print(
  "PASS: DiffHead snapshot, isolated LSP documents/config/URIs, read-only guards, diagnostics, and client lifecycle"
)
vim.cmd("qa!")
