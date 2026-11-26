# Neovim configuration

Personal Lua configuration for Lua and Python development. Requires Neovim 0.12 or newer; validated with 0.12.6.

## Setup

Place this repository at `~/.config/nvim`, then start `nvim`. The first launch bootstraps lazy.nvim and installs configured plugins.

- Install Git, `curl`, and `tar` for plugin and parser downloads.
- Install Python 3 with `venv` and `pip` support for Mason's Pyrefly installation.
- Install the `tree-sitter` CLI (0.26.1+) and a C compiler for parser builds.
- Install `ripgrep` and `fd` for Snacks search and file picking.
- Use a Nerd Font for the configured icons. Tmux pane navigation also needs the vim-tmux-navigator configuration on the tmux side.
- Allow the initial plugin, Mason, and Blink binary downloads to finish, then restart Neovim.

Mason manages `lua-language-server`, `pyrefly`, `ruff`, and `stylua`. The configuration requests them automatically; they can also be installed explicitly:

```vim
:MasonInstall lua-language-server pyrefly ruff stylua
```

## Layout and behavior

| Path | Purpose |
| --- | --- |
| `init.lua` | Checks the Neovim version and loads the configuration. |
| `lua/core/` | Editor options, shared mappings, and autocommands. |
| `lua/config/lazy.lua` | Bootstraps lazy.nvim and imports plugin specifications. |
| `lua/plugins/` | Individual plugin settings; Snacks has its own subdirectory. |
| `after/lsp/` | Overrides for Neovim's native LSP configuration. |
| `lazy-lock.json` | Records the exact managed plugin revisions. |

Pyrefly provides Python language intelligence; Ruff supplies linting and fixes. BasedPyright is no longer configured. LuaLS receives Neovim-specific libraries only when its workspace is this configuration directory, so unrelated Lua projects retain their own settings.

The Pyrefly override normalizes watcher directory URIs to work around Neovim 0.12's trailing-slash matching bug, keeping imports current after file changes and renames while preserving external dependency watches.

Conform formats Lua with StyLua and Python with Ruff. Formatting is explicit through `<leader>cf`; there is no format-on-save hook.

`<leader>cf` respects project/global StyLua TOML configuration and matching EditorConfig indentation, with two spaces as the default for projects without a TOML configuration. StyLua LSP respects project configuration when present and editor indentation otherwise.

Blink tracks stable `1.*` releases and uses the downloaded Rust fuzzy matcher with LSP, path, and buffer completion sources. Treesitter ensures the Lua parser is installed, automatically installs other supported languages as needed, and enables highlighting through treesitter-modules. Treesitter textobjects provide argument, function, class, and scope selections. Tmux files use Neovim's bundled syntax highlighting.

Python keeps its native function motions (`]m`, `[m`, `]]`, `[[`) and filetype indentation defaults. Continuation lines use the buffer's indentation width, with closing brackets aligned as Ruff formats them. Project indentation overrides still apply. The scope textobject uses `aS`, leaving the standard `as` / `is` sentence textobjects available.

Completion does not preselect or insert suggestions automatically. `Enter` accepts an explicitly selected item and otherwise inserts a newline; `Ctrl-e` cancels completion. `Tab` and `Shift-Tab` first navigate completion choices, then snippet placeholders, then fall back to neotab pair navigation.

File search, grep, and Snacks explorer use the active buffer's project without changing Neovim's working directory. The root is the nearest Git repository or worktree, then an applicable LSP workspace, then a project marker such as `pyproject.toml`; standalone files use their parent directory. Oil and HEAD buffers retain the represented file's project, while unnamed and other special buffers use the working directory. The statusline shows the project name and relative file path. Uppercase search/explorer mappings explicitly use the working directory instead.

The cursor keeps an eight-line scrolling margin; `zz` centers the current line when needed. Multi-key mappings use a 450 ms timeout. Diagnostic virtual lines can be toggled separately from signs and other diagnostics.

Swap files provide recovery for unsaved changes and live under Neovim's state directory (`:echo stdpath('state')`), outside project folders. Persistent undo remains enabled for editing history across sessions.

Snacks renders the initial file early with Quickfile. Bigfile reduces expensive editor features for files larger than 1.5 MiB or with an average line length above 1,000 bytes, retaining basic syntax highlighting. Detection also handles symlink aliases such as macOS's `/var` and `/private/var` paths.

## Useful keys

The leader is **Space**. These mappings apply in normal mode unless indicated otherwise.

| Keys | Action |
| --- | --- |
| `jj` (insert) | Leave insert mode. |
| `<leader>ff` / `<leader>fg` | Smart Files / search text within the active project. |
| `<leader>fF` / `<leader>fG` | Smart Files / search text within the working directory. |
| `<leader><leader>` / `<leader>bd` | Browse buffers / close the current buffer. |
| `<leader>e` / `<leader>E` | Open Snacks explorer at the project / working directory. |
| `<leader>o` | Open Oil at the current file's directory. |
| `Ctrl-h/j/k/l` | Navigate windows and tmux panes, including from Oil and terminal input mode. |
| `Esc Esc` (terminal) | Leave terminal input mode. |
| `<leader>wv` / `<leader>wh` | Create a vertical / horizontal split. |
| `<leader>we` / `<leader>wx` | Equalize / close splits. |
| `gd` | Find definitions through Snacks. |
| `<leader>cr` / `<leader>ca` | LSP rename / code action. |
| `<leader>cf` | Format the current buffer with Conform. |
| `gs` (normal or visual, code buffers) | Split or join arguments. |
| `Enter` / `Ctrl-e` (insert) | Accept an explicitly selected completion / cancel completion. |
| `Tab` / `Shift-Tab` (insert/select) | Navigate completion choices, snippet placeholders, then pairs. |
| `Ctrl-s` (normal/insert) | Save the current buffer, including Oil's pending file operations. |
| `<leader>yf` | Copy the project-relative file path and line number. |
| `<leader>fl` | Search lines in the current buffer. |
| `<leader>M` / `<leader>cR` | Open Mason / restart attached language servers. |
| `aa` / `ia`, `af` / `if`, `ac` / `ic` (visual/operator) | Select around / inside an argument, function, or class. |
| `aS` (visual/operator) | Select the enclosing Treesitter scope. |
| `<leader>sk` / `<leader>sh` | Browse mappings / help pages. |
| `<leader>sR` / `<leader>sd` | Resume the previous picker / browse diagnostics. |
| `<leader>td` / `<leader>th` / `<leader>tH` | Toggle diagnostics / Treesitter / Hardtime. |
| `<leader>tv` | Toggle diagnostic virtual lines while keeping other diagnostics enabled. |
| `<leader>qq` / `<leader>qa` | Quit with unsaved-change confirmation / save all and quit. |

Normal-mode `gs` detects the enclosing brackets. For visual `gs`, select exactly the bracketed expression, including both delimiters: put the cursor inside a Lua table and type `va{gs`.

In Oil, `Enter` opens an entry, `Ctrl-x` opens it in a horizontal split, `Ctrl-v` opens it in a vertical split, `Ctrl-s` saves pending file operations, `gR` refreshes, and `-` opens the parent directory. Use `g?` for Oil's full mapping list. `Ctrl-h` and `Ctrl-l` remain available for window navigation.

`<leader>bd`, `<leader>qq`, and `<leader>qa` wait for Oil's file operations to finish. When any Oil directory has pending edits, `<leader>qq` offers a combined **Save all / Discard all / Cancel** choice covering all buffers. Canceling either confirmation keeps the edits open.

Buffer-picker deletion (`Ctrl-x`, or `dd` in the list) uses the same Oil safeguards, including when `Alt-h` reveals unlisted Oil buffers. Selected buffers close one at a time; canceling or a save error stops the remaining deletions.

Snacks explorer renaming uses Neovim's native rename helper to preserve loaded buffers. Renaming a modified file saves its current contents under the new filename; existing targets and source symbolic links are refused. Filenames containing spaces or literal `$` characters are preserved. The rename prompt accepts both relative and absolute destinations.

Explorer deletion explicitly confirms discarding unsaved edits in affected buffers, including files inside a selected directory or reached through a symlinked parent. After successful deletion, those buffers close without disrupting the split layout. Deleting only a symlink keeps its target's buffers open. Canceling or a deletion error preserves their edits; further edits made while the confirmation is open require another confirmation.

## Diff the current file

Run `:DiffHead` from a tracked file to compare its current buffer, including unsaved edits, with Git HEAD. A new tab shows the read-only committed version on the left and your live buffer on the right, with the source filetype on both sides. The comparison includes staged and unstaged edits because the baseline is HEAD, not the index.

Both panes retain syntax/Treesitter and LSP semantic highlighting. The HEAD buffer gets separate instances of the live file's language servers, using the same project root, settings, launch configuration, and Python interpreter configuration. Each snapshot server sees the original filename with the HEAD text, so relative imports, hover, and definitions work without replacing the live server's document. Definitions within the historical file return to the HEAD buffer. HEAD diagnostics stay in that buffer, and formatting, rename, code actions, and server-applied workspace edits are blocked there.

HEAD is analyzed in the **current project environment**, with other project files read from disk; this does not recreate historical dependencies or mirror unsaved edits in other buffers. Each preview starts extra server processes and waits for their normal initialization. Custom RPC factories (including shared server connections) retain syntax highlighting with a warning because they cannot be safely assumed to provide an isolated server. Files without an attached language server still get syntax highlighting. A server that attaches to the live file later is also started for HEAD.

Use `]c` / `[c` to move between changes, `K` for hover, `gd` for definitions, and `:tabclose` to return to your original layout. From HEAD, `gd` opens its result in a new tab to preserve the diff. Closing the HEAD buffer removes it and stops its dedicated servers. The preview does not save your file. Files absent from HEAD (including untracked files), repositories without a commit, and Git errors produce a message without opening a diff tab.

`<leader>cR` restarts the live file's language servers from either pane and rebuilds the HEAD analysis while preserving focus. Direct `:lsp restart` in the HEAD pane is also cleaned up correctly when the preview closes.

## Updating

1. Update Neovim through your system package manager before upgrading plugins that require a newer release.
2. Run `:Lazy update` and wait for completion. Review and commit the resulting `lazy-lock.json` changes with configuration changes.
3. Run `:MasonUpdate` to refresh package registries, then open `:Mason` and press `U` to update installed tools. `:MasonUpdate` alone does not update the tools.
4. Parser updates run automatically through nvim-treesitter's `:TSUpdate` build hook. Run `:TSUpdate` manually when needed and wait for all builds to finish.
5. Restart Neovim, wait for any Blink binary download, and run `:checkhealth vim.lsp`. After using `<leader>cf` to load Conform, `:ConformInfo` shows formatter status.

Use `:Lazy restore` to restore plugin revisions from `lazy-lock.json`. Mason tools and compiled parsers have separate state and are not restored by that command.

Run the local regression checks from this repository after installing plugins:

```sh
NVIM_LOG_FILE=/tmp/nvim-buffer-actions.log nvim --headless -u NONE -i NONE -l tests/buffer_actions.lua
NVIM_LOG_FILE=/tmp/nvim-snacks-rename.log nvim --headless -u NONE -i NONE -l tests/snacks_rename.lua
NVIM_LOG_FILE=/tmp/nvim-pyrefly-watchers.log nvim --headless -u NONE -i NONE -l tests/pyrefly_watchers.lua
NVIM_LOG_FILE=/tmp/nvim-diff-head.log nvim --headless -u NONE -i NONE -l tests/diff_head.lua
NVIM_LOG_FILE=/tmp/nvim-project-navigation.log nvim --headless -u NONE -i NONE -l tests/project_navigation.lua
NVIM_LOG_FILE=/tmp/nvim-bigfile.log nvim --headless -u NONE -i NONE -l tests/bigfile.lua
NVIM_LOG_FILE=/tmp/nvim-snacks-delete.log nvim --headless -u NONE -i NONE -l tests/snacks_delete.lua
NVIM_LOG_FILE=/tmp/nvim-editing-workflows.log nvim --headless -i NONE '+luafile tests/editing_workflows.lua'
TMUX=/tmp/nvim-terminal-test,0,0 NVIM_LOG_FILE=/tmp/nvim-terminal-test.log nvim --headless -i NONE '+luafile tests/terminal_navigation.lua'
```
