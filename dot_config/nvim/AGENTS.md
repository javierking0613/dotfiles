# AGENTS.md

这是个人的 Neovim 配置，使用 Lua 编写，插件管理基于 Neovim 0.13+ 内置的 `vim.pack`，**不使用 lazy.nvim 等外部插件管理器**。配置位于 dotfiles 仓库的 `dot_config/nvim`，部署后通常对应 `~/.config/nvim`；它不是独立的 git 仓库。这里没有 README、测试或 CI。修改前先确认工作区状态；**除非用户明确要求，否则不要提交**，改动留待人工 diff 和实际测试。可以使用 `:checkhealth`、`:PackStatus` 验证。

## 目录与启动流程

- `init.lua`：记录 `vim.g.start_time`，然后依次用 `pcall` 加载 `config` → `plugins` → `lsp`。单个模块失败只提示，不中断启动。
- `lua/config/`：`options`、`keymap`、`autocmds`、`functions`，由 `config/init.lua` 聚合；`notify.lua` 是独立的消息封装。
- `lua/config/keymap.lua`：设置 leader，并集中保存**所有显式键位**，包括 LSP 格式化、flash、opencode、yazi 窗口内键位、snacks 仪表盘菜单项等。插件配置文件只读取这里导出的数据，不得再自行定义绑定。
  - `require('config.keymap').yazi`：供 `plugins/yazi.lua` 使用。
  - `require('config.keymap').snacks_dashboard`：供 `plugins/snacks.lua` 的仪表盘 `preset.keys` 使用。
  - `require('config.keymap').lazy_keys`：按键触发的懒加载描述符，供 `plugins/core/lazy.lua` 注册分发映射。每个描述符包含 `mode`、`lhs`、`desc` 和 `action` 函数；当前只支持 `n`/`x`/`o` 模式下的非 `expr` 函数映射。插件规格用 `keys = true` 使用同名分组。
  - 插件自带的默认键位或预设（如 visual-surround 默认的包围字符、which-key 内置的说明预设）属于插件行为，不在 `keymap.lua` 中重复实现。
- `lua/plugins/init.lua`：插件管理器入口，require 时调用 `M.setup(require('plugins.core.list'))`，并定义 `:PackStatus`。**`require('plugins')` 有副作用（立即安装、清理、加载）**；只需要读清单或规格时，直接 require `plugins.core.list` / `plugins.core.spec`。实现拆在 `lua/plugins/core/`：
  - `list.lua`：唯一插件清单，增删插件只改这里；`lua/plugins/<name>.lua` 只放配置。
  - `state.lua`：共享状态表（`specs`/`loaded`/`disabled`/`triggers`/构建状态等）；`load`/`add`/`load_config` 由 `loader.lua` 在 require 时迟绑定挂到该表上，避免模块间循环 require。
  - `spec.lua`：纯规格函数（命名、URL、依赖、懒加载判断、批量收集）；`loader.lua` 管安装与加载；`cleanup.lua` 按清单及其递归依赖清理未注册插件；`lazy.lua` 管触发器与加载失败后的重建；`build.lua` 管构建与 `:PackBuild`。
- `lua/plugins/<name>.lua`：可选的插件配置，文件名必须等于插件的派生名（即 `spec.name`）；loader 用 `nvim_get_runtime_file` 探测该文件是否存在，存在才执行配置。没有该文件时，只有 `spec.setup = true` 才会自动调用插件的 `setup()`。
  - 当前 `visual-surround`、`gitsigns`、`nvim-autopairs`、`nvim-ts-autotag`、`todo-comments`、`trouble`、`mini.comment` 使用 `setup = true`；其余无配置文件的插件（如 `barbar.nvim`、`rainbow-delimiters.nvim`）只 `packadd`，不调用 `setup()`。不要为已经和默认值完全一致的配置重新创建一个只重复默认值的文件。
  - `lua/plugins/nvim-treesitter.lua`：安装固定 parser 列表（`c`/`lua`/`markdown`/`vim` 来自运行时，不重复列出；新增 parser 首次启动要联网下载并编译，已安装则跳过），并在 `FileType` 时用 `vim.treesitter.start()` 启用高亮。新增语言应加到 `install({...})`，不要用旧的 `ensure_installed` 选项。检查 parser 是否存在用 `vim.treesitter.language.inspect`——0.13 的 `language.add` 不校验。
- `lua/lsp/init.lua`：LSP 入口；各语言配置位于 `lua/lsp/<lang>.lua`，`lua/lsp/rustfmt_server.lua` 是 Rust 专用的进程内 LSP 格式化服务。
- `nvim-pack-lock.json`：由 `vim.pack` 写入的固定版本，**不要手动编辑**。

## 插件管理器（`lua/plugins/core/`）

这是配置中最不直观的部分，改动前先读 `init.lua` 和 `core/` 下对应模块。

- **名称**：默认取 `src` 最后一段并去掉 `.git`，可用 `spec.name` 覆盖。该名称同时是 `vim.pack` 名称、锁文件键和配置路径 `lua/plugins/<name>.lua`。带点的仓库名需要配置文件时必须显式覆盖成无点名（如 `img-clip.nvim` → `img-clip`、`tokyonight.nvim` → `tokyonight`），否则 `require` 中的点会被当成路径分隔符；无配置文件的插件（如 `barbar.nvim`）可以保留点，`setup = true` 会尝试去掉 `.nvim` 后的模块名。
- **配置文件形态**：函数会被调用为 `(name)`；带 `setup` 的表会调用 `mod.setup(mod.opts)`（`opts` 非 table 时传 nil）；带 `config` 的表会调用 `(name, mod.opts)`。只有 `opts` 而没有 `setup`/`config` 的表会被静默跳过，这类文件需在加载时直接 `require(...).setup(...)`。当前所有插件配置文件都在 require 时直接调用 `setup`，不返回值。
- **没有配置文件**：只有 `spec.setup = true` 才会让管理器 `require` 插件并调用 `mod.setup`；传入的是**模块自己的** `opts`，不是 `spec.opts`，`spec.opts` 会被忽略。模块名按 `spec.module` → 去掉 `.nvim` 的仓库名 → 仓库名的顺序探测。
- **安装流程**：`M.setup` 在首次 `require('plugins')` 时同步对全部启用的插件及依赖执行 `vim.pack.add(..., { load = function() end, confirm = false })`。**不能用 `load = false`**：0.13 中它等价于 `:packadd!`，会把插件目录提前加入 runtimepath，并在启动收尾时执行 `plugin/` 脚本（晚于 init.lua，会覆盖 `cmd` 占位命令、让懒加载插件提前 `setup`）；回调形式只登记不加载，插件目录到 `M.load` 执行 `vim.cmd.packadd` 时才加入。缺失插件在启动时静默安装，不是在首次触发时安装。随后 `M.add` 登记每个插件：非懒加载的立即加载，懒加载的只登记触发器。`build.lua` 在 require 时就注册 `PackChanged` 监听器，必须先于 `M.setup` 中的 `vim.pack.add` 加载，才能捕获首次安装；不要调整入口顶部 `core` 模块的加载顺序。
- **加载流程**：`M.load` 递归加载 `deps`，执行 `vim.cmd.packadd`（插件已在此前安装），然后运行配置。需要构建的插件在产物就绪前不会挂载，加载请求会登记为等待，构建成功后再继续。加载前会清理该插件的 `event`/`ft`/`cmd` 触发器；配置完成后会重新应用 `keys` 分发映射，覆盖插件新定义的同名映射以保持 `keymap.lua` 优先。配置成功执行后才会记入 `M.loaded`；失败会留在 `:PackStatus` 的 pending 中。
- **失败与重试**：任何一步失败（`packadd` 报错、插件目录未进入 runtimepath、`require` 或配置报错）都不会记入 `M.loaded`，并会由 `M.load` 重建该插件及失败依赖的触发器（`lazy.lua` 的 `restore_triggers`），之后的触发会再次尝试加载；keys 分发映射始终保留。`require` 失败后要清掉 LuaJIT 留在 `package.loaded` 里的哨兵，否则重试只会得到 `loop or previous error loading module`。0.13 的 `:packadd` 对不存在的插件不报错，所以加载器会校验插件目录确实进入了 runtimepath。
- **懒加载触发**：支持 `event`、`ft`（FileType）、`cmd`（占位用户命令，加载前删除、成功后重放 `fargs`/`bang`/`range`）和 `keys`（读取 `config.keymap.lazy_keys[name]`，注册分发映射；首次按键时加载插件并执行 `action`，映射本身不删除）。是否懒加载由是否存在触发器决定，不是由 `lazy` 决定；单独写 `lazy = true` 且没有触发器只会警告并立即加载，`lazy = false` 可强制立即加载。`mini.comment` 的表达式操作符映射和 `opencode` 的启动期集成不适合改为 keys 懒加载。
- **依赖**：`deps = { 'owner/repo', ... }` 或单个字符串，会自动登记并在父插件之前加载。安装阶段也会递归收集依赖；运行期遇到未在清单顶层声明的依赖会隐式登记。加载时需要 `require` 的依赖应写进 `deps`，不要依赖表顺序。
- **禁用**：`enabled = false` 或 `M.setup(specs, { disabled = { 'name' } })` 会让插件不进入 `M.specs`、不进入 `vim.pack.add` 批次，也不加载。
- **构建**：`build` 可以是字符串或列表。首项以 `:` 开头时作为 Vim 命令在独立的 headless Neovim 子进程中执行：字符串去掉 `:` 后整条作为命令；列表首项是命令名，其余元素原样作为参数（不是按空格拼接）。否则用 `vim.system` 执行：字符串按空白切分，列表原样作为 argv（保留含空格参数）。两种方式都异步运行，不会阻塞启动或界面；构建串行排队，主进程在启动后才启动队列。worker 会把插件及依赖路径加入 runtimepath（`arg[1]` 是插件路径，`arg[2]` 是命令）。构建标记写入 `vim.fn.stdpath('state')/pack-build/`，不写插件目录；标记记录提交版本，安装/更新后自动失效，旧插件目录中的 `.build_done`/`.build_failed` 会在首次读取时迁移并删除。构建中的插件不会加载，`M.load` 返回 `false`，构建成功后继续等待中的加载请求。目前只有 `blink` 需要构建。
- **自动清理未注册插件**：`M.setup` 在 `vim.pack.add` 之后、`M.add` 之前调用 `core/cleanup.lua`。允许集合由清单顶层条目经 `S.collect_specs` 递归展开，包含禁用但仍在清单中的条目及其依赖；`vim.pack.get(nil, { info = false })` 返回的其他插件会通过 `vim.pack.del(..., { force = true })` 删除并从锁文件移除。移除清单条目后重启即可自动清理，仍可用 `:packdel[!] {name}` 或 `:packdel[!] ++all` 手动删除。
- **异常的残留目录会导致启动失败**：第一次 `vim.pack.add` 会运行锁文件修复，并在 `site/pack/core/opt` 下每个目录执行 git。不是仓库、或没有有效 `HEAD`/`origin` 的目录会让 `vim.pack.add` 抛错，`init.lua` 的 `pcall` 随后会跳过整个插件管理器（nvim 能启动，但插件都不加载）。自动清理发生在 `vim.pack.add` 之后，无法挽救这类目录；处理方式仍是先删除该目录并重启，让它按锁定版本重新安装；`:checkhealth vim.pack` 会提示这类目录。

## 命令

- 使用 Neovim 0.13 的内置命令；旧的 `:PackUpdate` 已移除：`:packupdate [!] [++offline] [++lockfile] [name]`（打开审核缓冲区，`:write` 确认，`:restart` 生效）、`:packdel [!] {name}|++all`、`:checkhealth vim.pack`。
- `:PackStatus`：只读的自定义视图，显示已加载、待加载（懒加载或失败）、已禁用的插件，以及构建状态，不接受参数。
- `:PackBuild {name}`：清理失败/完成标记并在后台重新构建指定插件，用于构建失败后的显式重试。
- 无头冒烟测试（没有测试套件，只能手动验证）：`nvim --headless '+lua vim.defer_fn(function() vim.cmd("qa!") end, 3000)'`；首次添加插件、需要构建或下载 parser 时把延迟加长（如 8000ms）。启动错误会输出到 stderr。
  - 触发懒加载：`doautocmd FileType markdown`、`doautocmd InsertEnter`、执行占位 `cmd`（`:Trouble`、`:Yazi`），然后检查 `require('plugins').loaded`（以及 `.specs`、`.triggers`、`.build_status`、`.build_errors`）。`UIEnter` 在无头模式下不会自动触发，要测 which-key 需手动 `vim.api.nvim_exec_autocmds('UIEnter')`。
  - `keys` 触发器在无头脚本里不能靠 `nvim_input()` + `vim.wait`（输入队列不被处理），`feedkeys(..., 'x')` 也有副作用（随后的 `<Esc>` 会再次调用同一个映射回调）；直接取 `vim.fn.maparg(lhs, mode, false, true).callback` 调用，必要时先用 `vim.api.nvim_feedkeys('<Esc>', 'n', false)` 预放取消键（flash 的跳转提示会读取它）。
  - 启动 nvim 会真实执行缺失插件、mason 包和 treesitter parser 的安装（需要联网）并写入真实的 state/data；只验证配置改动时留意这些副作用。`vim.notify` 的 ERROR 在 `-c` 脚本里会以 `Error in command line` 形式出现。
  - 构建状态读 `require('plugins').build_status`，等待构建时 `M.load` 返回 `false`。`:checkhealth` 的结果异步出现在 `health://` 缓冲区，`-c 'checkhealth ...' -c 'qa!'` 可能赶不上；应在 `defer_fn` 中读取该缓冲区，或在实际会话中查看。

## LSP（`lua/lsp/`）

只使用 `vim.lsp` + `mason`，**不要引入** `nvim-lspconfig`、`mason-lspconfig` 或 `mason-tool-installer`。

- 添加语言：创建 `lua/lsp/<lang>.lua`，返回 `{ servers = { [name] = cfg }, efm = { [filetype] = { entries } }, packages = { 'mason-pkg', ... } }`，然后在 `init.lua` 的 `lang_modules` 中加上 `'lsp.<lang>'`（注意 `lsp.` 前缀）。
- `init.lua` 一次性设置 `vim.lsp.config('*', { position_encoding = 'utf-16' })`，用 `vim.lsp.config` + `vim.lsp.enable` 注册并启用每个服务器，按 filetype 合并 `efm` 条目，再注册一个覆盖这些 filetype 的 `efm-langserver`。0.13 中 `vim.lsp.config` 是可调用表：读取解析后的配置用 `vim.lsp.config[name]`，直接写 `vim.lsp.config(name)` 会报 cfg 必须为 table。
- **格式化器和 linter 都应该是经 `vim.lsp` 驱动的命令行工具**，一般统一经 efm 交由 `vim.lsp`，Rust 属例外情况；不要用原生语言服务器的格式化能力，也不要另加独立的格式化/linter 插件；原生服务器在适用时设置 `provideFormatter = false`。Lua 也遵循这一规则：`lua_ls` 负责诊断等语言功能，不参与本配置的格式化流程；格式化由 `stylua` 经 efm 完成。Rust 有两处例外：`rustfmt` 不经过 efm，而是由 `lua/lsp/rustfmt_server.lua`（`cmd` 为函数的进程内 LSP 客户端 `rustfmt`）调用 `config.functions.rustfmt_edition` 解析 edition 后异步运行 `rustfmt`；clippy 通过 `rust_analyzer` 的 `settings['rust-analyzer'].check.command = 'clippy'` 运行。`lsp/init.lua` 会把 mason 的 `bin` 前置到 `vim.env.PATH`（只影响 nvim），efm 依赖这一点找到这些 CLI。
- **保存时格式化**在 `BufWritePre` 执行；它和 `<leader>lf` 只接受专用格式化客户端（`efm` 与 `rustfmt`），原生语言服务不会触发格式化。`<leader>lf` 定义在 `lua/config/keymap.lua`，调用 `require('lsp').format(0)`。
- Mason 自动安装通过 `mason-registry` API 完成：缺失包在后台安装，没有任何缺失时跳过注册表刷新（正常启动不联网），安装失败会被吞掉；安装的包名必须与 mason registry 一致。`require('lsp').required_packages` 是完整列表。
- 当前覆盖的语言与工具：C/C++（`clangd`/`clang-format`）、JS/TS（`ts_ls`/`prettierd`/`eslint_d`）、bash（`bashls`/`shfmt`/`shellcheck`）、HTML（`html`/`prettierd`/`htmlhint`）、CSS/SCSS/LESS（`cssls`/`prettierd`/`stylelint`）、Python（`pyright`/`ruff` 同时做格式化与 lint）、Lua（`lua_ls`/`stylua`）、JSON/JSONC（`jsonls`/`prettierd`）、Rust（`rust_analyzer`/`rustfmt`/clippy；`rustfmt` 由进程内 LSP 服务 `rustfmt` 承载，经 `config.functions.rustfmt_edition` 内置的纯 Lua TOML 解析器按最近一层 `.rustfmt.toml`/`rustfmt.toml` 的顶层 `edition`（或非法配置交给 `rustfmt` 报错）→ 最近 `Cargo.toml` 的 `[package].edition`（含 `edition.workspace = true`、`[package].workspace` 与 `[workspace.package]`）→ `2024` 兜底解析 edition，`style_edition` 等其余格式项仍由 `rustfmt` 在文件所在目录下自行读取；mason 只安装 `rust-analyzer`，rustfmt/clippy 依赖系统工具链）。

## 插件相关注意事项

- **snacks 仪表盘**（`lua/plugins/snacks.lua`）：`sections` 和 `formats` 是 `dashboard` 的顶层键，**不是** `preset` 的子键；`preset` 只放 `keys`/`header`/`pick`。把它们放到 `preset` 下面会静默回退到默认 sections，而默认的 `startup` section 会调用 `require("lazy.stats")`，在本配置（没有 lazy.nvim）下报错。自定义的启动统计 section 读取 `require('plugins').loaded`/`.specs`，并缓存一次 `ms`；`vim.g.start_time` 在 `init.lua` 中设置。仪表盘菜单项的键位由 `config/keymap.lua` 的 `M.snacks_dashboard` 提供。
- **opencode**（`lua/plugins/opencode.lua`，仓库 `nickjvandyke/opencode.nvim`，名称覆盖为 `opencode`）：对应 OpenCode v2（本地 CLI 是 v2.x）；**不要**加 `version = vim.version.range('*')`（那是 v1 分支）。配置通过 `vim.g.opencode_opts` 设置，必须在首次 `require('opencode')` 之前完成。`server.start` 在没有运行中的服务时用 snacks 右侧终端打开 `opencode`；`server.connect` 保持默认（自动连接，权限和编辑事件会反馈到 nvim）。键位在 `lua/config/keymap.lua`：`<leader>oa` 提问、`<leader>os` 选择操作、`<leader>oo` 发送范围（expr 操作符）、`<C-.>` 切换终端（n/t）。OpenCode 从磁盘读取文件，所以这些键位会先调用 `config.functions.save()` 执行 `:update`；`User OpencodeEvent:session.execution.started` autocmd 会自动显示终端。修改后运行 `:checkhealth opencode`。
- **flash**（`lua/plugins/flash.lua`）：插件规格声明 `keys = true`，按键描述符位于 `config/keymap.lua` 的 `M.lazy_keys.flash`：`s` 到 `flash.jump()`（n/x/o），`S` 到 treesitter select（n/x/o），`r` 到 remote（o），`R` 到 treesitter search（o/x）。首次按键时才加载插件。`modes.search` 和 `modes.char` 都禁用，所以 `/`、`?`、`t`、`T`、`F`、`;`、`,` 保持原生行为。`visual-surround` 使用插件默认的包围字符，仅作用于 visual 模式，不会与上面的映射冲突。
- **yazi**（`lua/plugins/yazi.lua`）：由清单的 `cmd = "Yazi"` 懒加载，`<leader>e` 在 `keymap.lua` 中调用 `:Yazi`；窗口内键位由 `config/keymap.lua` 的 `M.yazi` 提供，不要在插件文件里再写一份键位表。

## 约定

- Leader 是**空格**；缩进 4 个空格，`expandtab`。
- 代码注释使用**中文**，编辑时保持这一约定。
- 用户通知统一通过 `require('config.notify')` 的 `info`/`warn`/`error(tag, msg, err?)` 发送：格式为 `[<模块>] <主体/动作> <结果>[: <原因>]`，正文用中文、标识符原样保留；固定标签为 `nvim`/`config`/`keymap`/`plugins`/`build`/`lsp`/`mason`。`ERROR` 必须携带底层错误，`WARN` 表示降级或忽略，`INFO` 只用于后台或自动行为的状态变化。
- JSON/JSONC 缓冲区使用 2 空格缩进；纯 `text` 文件设置 `vim.b.completion = false`（blink 读取它）。这两个 autocmd 都在启动期注册于 `lua/config/autocmds.lua`，不依赖插件加载顺序。
- 需要作用于已打开缓冲区或非常早期缓冲区的通用 autocmd 应放在 `lua/config/autocmds.lua`，不要依赖懒加载插件的配置——大多数插件是懒加载的，其配置可能到触发后才执行；插件专属事件（如 `OpencodeEvent`）留在对应插件文件。
- 使用现有的 0.13 API（`vim.hl.hl_op`、`vim.diagnostic.jump`、`vim.pack`）。`vim.hl.on_yank` 在 0.13 已弃用，改用 `vim.hl.hl_op`，不要改回去。
- 检查 Lua 改动使用 mason 的 `stylua`（不在 shell `PATH` 中）：`~/.local/share/nvim/mason/bin/stylua --indent-type Spaces --indent-width 4 --check <file>`。这里没有 `stylua.toml`，默认缩进是 tab，所以必须带这些参数。仓库本身不是 stylua-clean（使用单引号、手工排版），只检查改动过的文件，**不要批量格式化**。
- 不要手动修改 `nvim-pack-lock.json`；不要在没有用户要求时提交改动。
