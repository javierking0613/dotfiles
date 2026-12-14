# AGENTS.md

Personal Neovim config in Lua, using Neovim's built-in `vim.pack` — **requires Neovim 0.13+** (0.13.0 here). No external plugin manager and no README/tests/CI. Lint/format binaries are in mason's bin dir, not on `PATH` (see "Conventions"). This directory is **not a git repo**, so back up before large rewrites. Verify by starting nvim and checking `:checkhealth` / `:PackStatus`.

## Layout

- `init.lua` — loads `config` → `plugins` → `lsp`; each is wrapped in `pcall`, so one failure notifies but startup continues.
- `lua/config/` — `options`, `keymap`, `autocmds`, `functions`, aggregated by `config/init.lua`.
- `lua/config/keymap.lua` sets `mapleader` and the global maps. Plugin keymaps can live there (flash) or in `lua/plugins/<name>.lua` (opencode), so search both before changing a binding.
- `lua/plugins/init.lua` — hand-rolled plugin manager; its top-level `plugins` table is the single source of truth (see below).
- `lua/plugins/<name>.lua` — optional per-plugin config; the filename must equal the plugin's derived name.
- `lua/plugins/nvim-treesitter.lua` — installs a fixed parser list (`c`/`lua`/`markdown`/`vim` come from the runtime, so they are not listed); highlighting is enabled per buffer with `vim.treesitter.start()` on `FileType` (current nvim-treesitter no longer does this automatically). Add a new language's parser to the `install({...})` list, not via an `ensure_installed` option.
- `lua/lsp/init.lua` — LSP entrypoint; per-language modules live in `lua/lsp/<lang>.lua` (see "LSP").
- `nvim-pack-lock.json` — pinned revisions written by `vim.pack`; do not hand-edit.
- `selene.toml` — selene config; `std = "neovim"` + `std_dirs = ["."]` means a `neovim.toml` stdlib whitelist **must sit at the repo root**. It is currently **missing**, so `selene lua/` fails with "Could not find all standard library files" — restore it before trusting Lua lint output.
- `lua/plugins/snacks.lua` — dashboard config; see "Plugin quirks".

## Plugin manager (`lua/plugins/init.lua`)

The one non-obvious area. Add/remove plugins by editing the `plugins` table at the top; per-plugin files are config only.

- **Name**: last `/` segment of `src` minus `.git`, unless `spec.name` overrides it. This name is the `vim.pack` name, the lockfile key, and the `require('plugins.' .. name)` path. A config file only works for a dot-free name, so dotted repos with config files (`img-clip.nvim`, `yazi.nvim`, `snacks.nvim`, …) need a `name` override — dots in `require` are path separators.
- **Config module shapes**: a function is called as `(name)`; a table with `setup` gets `mod.setup(mod.opts)`; a table with `config` gets `(name, mod.opts)`. A table with only `opts` (no `setup`/`config`) is silently skipped — such files must call `require('<plugin>').setup(...)` directly. Most files here do that at require time and return nothing, which is fine.
- **No config file**: only `spec.setup = true` makes the manager `require(name)` and call `mod.setup(mod.opts)`; it passes the *module's* `opts`, not `spec.opts`. `spec.opts` alone is ignored. Used by `nvim-autopairs`, `nvim-ts-autotag`, and `trouble` (module is probed by stripping `.nvim` from the repo name).
- **Install flow**: `M.setup` runs `vim.pack.add(collect_specs(...), { load = false, confirm = false })` for **every** enabled spec and dep synchronously during `require('plugins')` (no `VimEnter` deferral). Missing plugins install silently at startup, not on first trigger. Then `M.add` runs per spec: non-lazy specs load immediately, lazy ones just register triggers.
- **Loading**: `M.load` recursively loads `deps`, does `vim.cmd.packadd` (everything is already installed by `M.setup`), checks build stamps, then runs the config. A plugin is marked loaded only if its config ran successfully (failures stay in `:PackStatus` as pending).
- **Lazy triggers**: `event`, `ft` (FileType), `cmd` (placeholder user command, deleted and replayed after load). Laziness is decided by the presence of a trigger, **not** by `lazy`: bare `lazy = true` with no trigger just warns and loads immediately; `lazy = false` forces immediate load even with a trigger.
- **Dependencies**: `deps = { 'owner/repo', ... }` (or one string); auto-registered and loaded before the parent. Use `deps` for load-time `require` dependencies rather than relying on table order.
- **Disabling**: `enabled = false` or `M.setup(specs, { disabled = { 'name' } })` keeps the spec out of `M.specs`, out of the `vim.pack.add` batch (so it is not installed), and never loads it (`:PackStatus` lists it separately).
- **Builds**: `build` may be a string or list. A command starting with `:` runs as a Vim command after `packadd`; otherwise it runs as a shell command (`vim.system`, cwd = plugin dir, path from `vim.pack.get`). `.build_done` / `.build_failed` stamps stop retries. One global `PackChanged` listener looks the plugin up in `M.builds` and, on install/update, clears both stamps and rebuilds. `M.builds` must be filled before `vim.pack.add` (done in `M.setup`) so first-install events find it. Only `blink` needs this (no `pkg.json`).
- **No automatic orphan cleanup**: startup never deletes unregistered plugins; remove them with `:packdel[!] {name}` / `:packdel[!] ++all` (loaded/active plugins need `!`), then `:restart`.
- **Stray dirs break startup**: the first `vim.pack.add` call runs lockfile repair, which executes `git` in **every** directory under `site/pack/core/opt`. A non-repo dir, or a repo without valid `HEAD`/`origin`, makes `vim.pack.add` throw; `init.lua`'s `pcall` then skips the whole plugin manager (nvim starts, but no plugins load). Fix: `rm -rf` that dir and restart so it reinstalls at the locked rev; `:checkhealth vim.pack` flags such dirs.

## Commands

- Use the **built-in** 0.13 commands; the old custom `:PackUpdate` was removed: `:packupdate [!] [++offline] [++lockfile] [name]` (review buffer, `:write` confirms, `:restart` to apply), `:packdel [!] {name}|++all`, `:checkhealth vim.pack`.
- `:PackStatus` — read-only custom view of loaded / pending (lazy or failed) / disabled; takes no arguments.
- Headless smoke test (first run after adding a plugin needs a longer delay, e.g. 8000, to clone it): `nvim --headless '+lua vim.defer_fn(function() vim.cmd("qa!") end, 3000)'` — covers batch install and non-lazy configs; startup errors go to stderr. Lazy triggers can be exercised in a headless script via `doautocmd FileType markdown` / `InsertEnter` / running the `cmd`, then reading `require('plugins').loaded`. `:checkhealth` results go to the `health://` buffer and its checks run async, so `-c 'checkhealth ...' -c 'qa!'` exits before anything is shown; headless, read that buffer from a `defer_fn`, or run it in a real session.

## LSP (`lua/lsp/`)

Strictly `vim.lsp` + `mason` — **no** `nvim-lspconfig`, `mason-lspconfig`, or `mason-tool-installer`.

- Add a language: create `lua/lsp/<lang>.lua` returning `{ servers = { [name] = cfg }, efm = { [filetype] = { entries } }, packages = { 'mason-pkg', ... } }`, then list `'lsp.<lang>'` in `lang_modules` in `init.lua` (note the `lsp.` prefix).
- `init.lua` sets `vim.lsp.config('*', { position_encoding = 'utf-16' })` once, registers each server with `vim.lsp.config` + `vim.lsp.enable`, merges `efm` entries by filetype, and registers one `efm-langserver` over the union of those filetypes.
- **Formatters and linters are CLI tools run through efm**, not native servers and not a separate formatter/linter plugin. Native servers set `provideFormatter = false` where applicable. `lsp/init.lua` prepends mason's `bin` to `vim.env.PATH` (nvim only), which is how efm finds those CLIs.
- **Format-on-save** runs on `BufWritePre`; it and `<leader>lf` are filtered to the `efm` client, so other clients never format.
- Mason auto-install uses the `mason-registry` API: missing packages install in the background, registry refresh is skipped when nothing is missing (no network on normal boots), and failures are swallowed. `require('lsp').required_packages` is the full list.
- Covered: C/C++ (`clangd`/`clang-format`), JS/TS (`ts_ls`/`prettier`/`eslint_d`), bash (`bashls`/`shfmt`/`shellcheck`), HTML (`html`/`prettier`/`htmlhint`), CSS/SCSS/LESS (`cssls`/`prettier`/`stylelint`), Python (`pyright`/`black`/`ruff`), Lua (`lua_ls`/`stylua`/`selene`), JSON/JSONC (`jsonls`/`prettier`).

## Plugin quirks

- **snacks dashboard** (`lua/plugins/snacks.lua`): `sections` and `formats` are top-level keys on `dashboard`, **not** inside `preset` (only `keys`/`header`/`pick` belong to `preset`). Nesting them under `preset` silently falls back to the default sections, whose `startup` section calls `require("lazy.stats")` and errors on this config (no lazy.nvim). The custom startup-stat section reads `require("plugins").loaded`/`.specs` and caches `ms` once; `vim.g.start_time` is set in `init.lua:1`.
- **opencode** (`lua/plugins/opencode.lua`, `nickjvandyke/opencode.nvim`, name override `opencode`): tracks `main`, which targets OpenCode v2 (local CLI is v2.x); do **not** pin `version = vim.version.range('*')` (that is the v1 line). Config is `vim.g.opencode_opts` and must be set before the first `require('opencode')`. `server.start` opens `opencode` in a snacks right-side terminal when no running server is found; `server.connect` stays default (auto-connect, permission/edit events surface in nvim). Keys: `<leader>oa` ask, `<leader>os` select, `<leader>oo` operator, `<C-.>` toggle terminal (n/t). OpenCode reads files from disk, so these keymaps `:update` the buffer first; a `User OpencodeEvent:session.execution.started` autocmd auto-shows the terminal. Run `:checkhealth opencode` after changes.
- **flash** (`lua/plugins/flash.lua`): flash does **not** use `s` here. `config/keymap.lua` maps `f` → `flash.jump()` (n/x/o), `S` → treesitter select, `r` (o) / `<leader>fr` (x) → remote, `R` → treesitter search. Both `modes.search` and `modes.char` are disabled, so `/` `?` `t` `T` `F` `;` `,` stay native; only `f` is overridden. `visual-surround` binds just its surround chars in `x` mode, so it does not clash.

## Conventions

- Leader is **space**; indent is 4 spaces with `expandtab`.
- Code comments are in **Chinese** — preserve this when editing.
- `selene` lints Lua through efm. `selene.toml` intentionally allows `mixed_table`, `multiple_statements`, `global_usage`, and `incorrect_standard_library_use` (e.g. the plugin table mixes array/keyed entries) — don't "fix" those patterns. selene ≥0.31 uses `--display-style=Quiet`; the old `concise` is gone.
- Check changes with mason's binaries (not on shell `PATH`): `~/.local/share/nvim/mason/bin/selene --display-style=Quiet lua/` and `~/.local/share/nvim/mason/bin/stylua --indent-type Spaces --indent-width 4 --check <file>`. There is no `stylua.toml`, so its default is tabs — always pass the flags. The repo is **not** stylua-clean (single quotes, hand formatting), so check only the files you touched and never bulk-format.
- JSON/JSONC buffers use 2-space indent, and plain `text` buffers set `vim.b.completion = false` (blink reads it). Both autocmds are registered at startup in `lua/config/autocmds.lua`, independent of plugin load order.
- Autocmds that must apply to already-open or very early buffers belong in `lua/config/autocmds.lua`, not a plugin config file — most plugins are lazy and their config runs only on trigger.
- Use the 0.13 APIs already present (`vim.hl.hl_op`, `vim.diagnostic.jump`, `vim.pack`). `vim.hl.on_yank` is deprecated in favor of `vim.hl.hl_op` in 0.13, so don't "modernize" it back.
