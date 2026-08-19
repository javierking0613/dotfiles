# AGENTS.md

Neovim configuration in Lua. Uses Neovim's built-in `vim.pack` — **requires Neovim 0.12+**. No external plugin manager (lazy.nvim/packer) and no build/test/lint/CI tooling; verification is manual (`:checkhealth`, `:PackStatus`).

## Layout

- `init.lua` — entrypoint; loads modules in order: `config` → `plugins` → `lsp`, each wrapped in `pcall` with a `vim.notify` on failure.
- `lua/config/` — `options`, `keymap`, `autocmds`, `functions`. Editor settings + global keymaps.
- `lua/plugins/init.lua` — hand-rolled plugin manager (see contract below).
- `lua/plugins/<name>.lua` — optional per-plugin config, invoked by the manager.
- `lua/plugins/nvim-treesitter.lua` — installs parsers and enables `vim.treesitter.start()` highlighting on `FileType`.
- `lua/lsp/init.lua` — LSP entrypoint. Aggregates per-language modules, registers native servers + `efm`, and auto-installs required mason packages. See "LSP wiring" below.
- `nvim-pack-lock.json` — pinned plugin revisions, managed by `vim.pack`. Do not hand-edit.

## Plugin manager contract (`lua/plugins/init.lua`)

The one non-obvious area. To add/remove a plugin, edit the `plugins` table at the top of this file; per-plugin files are config only.

- **Naming**: a plugin's `name` is the last `/`-segment of `src` with `.git` stripped, unless `spec.name` overrides it (e.g. `yazi` overrides `yazi.nvim`, `dressing` overrides `dressing.nvim`). This name is the `vim.pack.add` name, the lock-file key, and the require path for config.
- **Config loading**: after `vim.pack.add`, the manager runs `require('plugins.' .. name)`. A config file is invoked only if its filename matches the derived `name`. The module may be: a function (called with `name`), a table with a `setup` function (called with `mod.opts`), or a table with a `config` function (called with `(name, mod.opts)`). A table with only `opts` (no `setup`/`config`) is ignored — such files should call `require('<plugin>').setup(...)` directly instead.
- Consequence: the config filename must resolve to `require('plugins.' .. name)`. Plugins whose derived name contains a dot (e.g. `img-clip.nvim`) need a `name = '...'` override so the require path maps to a flat `.lua` file (dots become directory separators in `require`).
- Lazy-load triggers: `event`, `ft`, `cmd`, `keys`, or `lazy = true`. Missing plugins install silently (`confirm=false`, no prompt): a clone runs synchronously on first trigger (brief pause; a notify is shown first).
- **Dependencies**: a spec may declare `deps = { 'owner/repo', ... }` (or a single string). Deps are auto-registered via `M.add` and loaded before the parent; declared deps are also protected from orphan cleanup.
- **Disabling**: `enabled = false` on a spec, or `{ disabled = { 'name', ... } }` passed to `M.setup`, keeps the entry but never loads it (`:PackStatus` shows disabled).
- `build`: a string starting with `:` runs as a vim command; otherwise runs as a shell job in the plugin dir. A `.build_done` stamp prevents re-runs; failed builds write `.build_failed` so they are **not retried every startup** — only a `PackChanged` (install/update) clears both stamps and rebuilds.
- **Orphan cleanup**: `M.sync()` runs at startup and passes plugins no longer in specs/disabled/deps to `vim.pack.del`, which only affects plugins with lockfile entries. Put a `.keep` file in a plugin's pack dir to exempt it from cleanup (e.g. manually managed plugins). Caveat: any non-git directory in the pack dir (e.g. leftover junk) makes `vim.pack`'s own `lock_repair` fatal at startup — remove such dirs manually.
- Caveat: a plugin dir whose worktree was never checked out (interrupted clone: `.git` present but no index/files) makes installs time out (`vim/_async.lua` timeout) and startup fail. Fix: `rm -rf` the dir and let `vim.pack` reinstall from the lockfile, or manually full-clone and `git checkout` the locked rev.

## Commands

- `:PackUpdate [name ...]` — update plugins (`!` skips confirmation). Tab-completes plugin names.
- `:PackStatus` — show loaded / lazy-pending / disabled (`!` opens `vim.pack.update` review UI).

## LSP wiring (`lua/lsp/`)

Strictly `vim.lsp` + `mason` — **no** `nvim-lspconfig`, `mason-lspconfig`, or `mason-tool-installer`. Add a language by creating `lua/lsp/<lang>.lua` and listing it in `lang_modules` in `init.lua` as `'lsp.<lang>'` (note the `lsp.` require prefix).

- Each per-language module returns `{ servers = { [name] = cfg }, efm = { [filetype] = {entries} }, packages = { 'mason-pkg', ... } }`.
- `init.lua` loops modules: `vim.lsp.config(name, cfg)` + `vim.lsp.enable(name)` for each server; merges all `efm` entries by filetype; registers one `efm-langserver` over the union of those filetypes.
- **Formatters and linters are CLI tools wrapped by efm** (an LSP server), so they also flow through `vim.lsp` — not via a dedicated formatter/linter plugin.
- **Format-on-save** runs on `BufWritePre` and is filtered to the `efm` client only (`<leader>lf` formats manually). Native servers' own formatting is intentionally bypassed to avoid conflicts.
- Mason auto-install uses `mason-registry` directly: missing packages in the aggregated list are installed in the background at startup (registry refresh is skipped when nothing is missing, so no network on every boot; install failures are silent). The full list is exposed as `require('lsp').required_packages`.
- Covered: C/C++ (`clangd`/`clang-format`/`cppcheck`), JS/TS (`ts_ls`/`prettier`/`eslint_d`), bash (`bashls`/`shfmt`/`shellcheck`), HTML (`html`/`prettier`/`htmlhint`), CSS (`cssls`/`prettier`/`stylelint`), Python (`pyright`/`black`/`ruff`), Lua (`lua_ls`/`stylua`/`selene`), JSON (`jsonls`/`prettier`; jsonc 仅诊断不格式化).
- Caveat: `selene` (Lua linter) needs `selene.toml` + `neovim.toml` at the repo root to whitelist the `vim` stdlib (std = "neovim"); selene 0.31+ uses `--display-style=Quiet` (the old `concise` is gone).

## Conventions

- Leader is **space**.
- Indent: 4 spaces, `expandtab`.
- Code comments are written in **Chinese** — preserve this style when editing.
- Lua linter is `selene` (configured in `lua/lsp/lua.lua`, runs through efm); `vim` stdlib is whitelisted via `selene.toml` + `neovim.toml` at the repo root.
- JSON/JSONC buffers use 2-space indent and plain `text` buffers disable completion (`vim.b.completion = false`, blink reads it) — both in `lua/config/autocmds.lua`.
