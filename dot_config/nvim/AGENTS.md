# AGENTS.md

Personal Neovim config in Lua, using Neovim's built-in `vim.pack` — **requires Neovim 0.12+** (0.12.6 here). No external plugin manager, and no repo tests/CI/build: verify by starting nvim and checking `:checkhealth` / `:PackStatus`.

## Layout

- `init.lua` — loads `config` → `plugins` → `lsp`; each is wrapped in `pcall`, so one failure notifies but startup continues.
- `lua/config/` — `options`, `keymap`, `autocmds`, `functions`, aggregated by `config/init.lua`.
- `lua/plugins/init.lua` — hand-rolled plugin manager; its top-level `plugins` table is the single source of truth (see below).
- `lua/plugins/<name>.lua` — optional per-plugin config; the filename must equal the plugin's derived name.
- `lua/plugins/nvim-treesitter.lua` — installs a fixed parser list; highlighting is enabled per buffer with `vim.treesitter.start()` on `FileType` (current nvim-treesitter no longer does this automatically).
- `lua/lsp/init.lua` — LSP entrypoint; per-language modules live in `lua/lsp/<lang>.lua` (see "LSP").
- `nvim-pack-lock.json` — pinned revisions written by `vim.pack`; do not hand-edit.
- `selene.toml` / `neovim.toml` — selene config + `vim` stdlib whitelist; both needed for Lua linting.
- `lua/plugins/snacks.lua` — dashboard config; see "Plugin quirks".

## Plugin manager (`lua/plugins/init.lua`)

The one non-obvious area. Add/remove plugins by editing the `plugins` table at the top; per-plugin files are config only.

- **Name**: last `/` segment of `src` minus `.git`, unless `spec.name` overrides it. This name is the `vim.pack` name, the lockfile key, and the `require('plugins.' .. name)` path. A config file only works for a dot-free name, so dotted repos with config files (`img-clip.nvim`, `yazi.nvim`, `snacks.nvim`, …) need a `name` override — dots in `require` are path separators.
- **Config module shapes**: a function is called as `(name)`; a table with `setup` gets `mod.setup(mod.opts)`; a table with `config` gets `(name, mod.opts)`. A table with only `opts` (no `setup`/`config`) is ignored — such files must call `require('<plugin>').setup(...)` directly.
- **No config file**: `spec.setup = true` (or any non-nil `spec.opts`) makes the manager `require(name)` and call `mod.setup(mod.opts)`. It passes the *module's* `opts`, not `spec.opts`. Used by `nvim-autopairs` and `nvim-ts-autotag`.
- **Install flow**: at `VimEnter`, `M.setup` batch-adds **every** spec and dep with `vim.pack.add(..., { load = false, confirm = false })`. Missing plugins install silently at startup, not on first trigger. `M.add` runs earlier: non-lazy specs load immediately, lazy ones just register triggers.
- **Loading**: `M.load` first tries `vim.cmd.packadd`; only on failure does it fall back to a synchronous single-spec `vim.pack.add`. A plugin is marked loaded only if its config ran successfully (failures stay visible in `:PackStatus`).
- **Lazy triggers**: `event`, `ft` (FileType), `cmd` (placeholder user command, deleted and replayed after load), `keys` (placeholder mapping, deleted then `feedkeys`-replayed), or `lazy = true`.
- **Dependencies**: `deps = { 'owner/repo', ... }` (or one string); auto-registered, loaded before the parent, and protected from orphan cleanup.
- **Disabling**: `enabled = false` or `M.setup(specs, { disabled = { 'name' } })` keeps the spec out of `M.specs` and never loads it (`:PackStatus` lists it separately).
- **Builds**: a `build` string starting with `:` runs as a Vim command; otherwise a shell command (`vim.system`, cwd = plugin dir). `.build_done` / `.build_failed` stamps stop retries; a `PackChanged` install/update clears both and rebuilds.
- **Orphan cleanup**: `M.sync()` runs at startup and `vim.pack.del` removes lockfile-managed plugins that are not in specs or deps (deleting from disk and lockfile). There is **no `.keep` exemption** — add the plugin to the table or remove its dir manually. Also: any non-git directory left in the pack dir makes `vim.pack`'s startup `lock_repair` fail (it runs `git` in every plugin dir).
- **Interrupted clone**: a plugin dir with `.git` but no checked-out worktree can make installs time out (`vim/_async.lua`) and startup fail. Fix: `rm -rf` that dir and let `vim.pack` reinstall, or clone and `git checkout` the locked rev.

## Commands

- `:PackUpdate [name ...]` — update plugins (`!` skips confirmation); tab-completes plugin names.
- `:PackStatus` — show loaded / lazy-pending / disabled. `!` (or passing names) opens the `vim.pack.update` review UI in offline mode instead.

## LSP (`lua/lsp/`)

Strictly `vim.lsp` + `mason` — **no** `nvim-lspconfig`, `mason-lspconfig`, or `mason-tool-installer`.

- Add a language: create `lua/lsp/<lang>.lua` returning `{ servers = { [name] = cfg }, efm = { [filetype] = { entries } }, packages = { 'mason-pkg', ... } }`, then list `'lsp.<lang>'` in `lang_modules` in `init.lua` (note the `lsp.` prefix).
- `init.lua` registers each server with `vim.lsp.config` + `vim.lsp.enable`, merges `efm` entries by filetype, and registers one `efm-langserver` over the union of those filetypes.
- **Formatters and linters are CLI tools run through efm**, not native servers and not a separate formatter/linter plugin. Native servers set `provideFormatter = false` where applicable.
- **Format-on-save** runs on `BufWritePre`; it and `<leader>lf` are filtered to the `efm` client, so other clients never format.
- Mason auto-install uses the `mason-registry` API: missing packages install in the background, registry refresh is skipped when nothing is missing (no network on normal boots), and failures are swallowed. `require('lsp').required_packages` is the full list.
- Covered: C/C++ (`clangd`/`clang-format`/`cppcheck`), JS/TS (`ts_ls`/`prettier`/`eslint_d`), bash (`bashls`/`shfmt`/`shellcheck`), HTML (`html`/`prettier`/`htmlhint`), CSS/SCSS/LESS (`cssls`/`prettier`/`stylelint`), Python (`pyright`/`black`/`ruff`), Lua (`lua_ls`/`stylua`/`selene`), JSON (`jsonls`/`prettier`; jsonc is diagnosed but never formatted).

## Plugin quirks

- **snacks dashboard** (`lua/plugins/snacks.lua`): `sections` and `formats` are top-level keys on `dashboard`, **not** inside `preset` (only `keys`/`header`/`pick` belong to `preset`). Nesting them under `preset` silently falls back to the default sections, whose `startup` section calls `require("lazy.stats")` and errors on this config (no lazy.nvim). The custom startup-stat section reads `require("plugins").loaded`/`.specs` and caches `ms` once; `vim.g.start_time` is set in `lua/config/options.lua`.

## Conventions

- Leader is **space**; indent is 4 spaces with `expandtab`.
- Code comments are in **Chinese** — preserve this when editing.
- `selene` lints Lua through efm; `neovim.toml` whitelists the `vim` stdlib. `selene.toml` intentionally allows `mixed_table`, `multiple_statements`, `global_usage`, and `incorrect_standard_library_use` (e.g. the plugin table mixes array/keyed entries) — don't "fix" those patterns. selene ≥0.31 uses `--display-style=Quiet`; the old `concise` is gone.
- JSON/JSONC buffers use 2-space indent, and plain `text` buffers set `vim.b.completion = false` (blink reads it). Both autocmds are registered at startup in `lua/config/autocmds.lua` because blink loads lazily.
