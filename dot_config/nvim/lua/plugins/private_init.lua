local M = {}

-- ═══════════════════════════
-- 状态
-- ═══════════════════════════

M.specs = {} -- 已注册的插件规格表 { [name] = spec }
M.loaded = {} -- 已加载的插件标记   { [name] = true }
M.disabled = {} -- 禁用插件名单       { [name] = true }
M.triggers = {} -- 懒加载触发器       { [name] = { augroup, cmds } }
M.is_building = {} -- 构建中状态         { [name] = true }
M.builds = {} -- 构建命令表         { [name] = build }

-- ═══════════════════════════
-- 插件列表
-- ═══════════════════════════

local plugins = {
    { "folke/tokyonight.nvim", name = "tokyonight" },
    { "nvim-tree/nvim-web-devicons" },
    { "nvim-lualine/lualine.nvim", name = "lualine" },
    { "romgrk/barbar.nvim" },
    { "folke/which-key.nvim", name = "which-key", event = "UIEnter" },
    { "folke/snacks.nvim", name = "snacks" },
    { "HakonHarnes/img-clip.nvim", name = "img-clip", ft = { "markdown", "tex" } },
    { "nvim-treesitter/nvim-treesitter" },
    { "NStefan002/visual-surround.nvim", name = "visual-surround", setup = true },
    { "mason-org/mason.nvim", name = "mason" },
    { "folke/noice.nvim", name = "noice", deps = { "MunifTanjim/nui.nvim" } },
    { "lewis6991/gitsigns.nvim", name = "gitsigns", event = "BufReadPost", setup = true },
    { "hiphish/rainbow-delimiters.nvim", event = "BufReadPost" },
    { "windwp/nvim-autopairs", event = "InsertEnter", setup = true },
    { "windwp/nvim-ts-autotag", ft = { "html", "javascript", "typescript", "vue", "xml" }, setup = true },
    {
        "saghen/blink.cmp",
        name = "blink",
        build = ":lua local ok, err = require('blink.cmp').build():pwait(); if not ok then error(err) end",
        deps = { "saghen/blink.lib", "rafamadriz/friendly-snippets" },
    },
    { "folke/todo-comments.nvim", name = "todo-comments", deps = { "nvim-lua/plenary.nvim" }, setup = true },
    { "MeanderingProgrammer/render-markdown.nvim", ft = { "markdown" } },
    { "folke/trouble.nvim", cmd = "Trouble", setup = true },
    { "nvim-mini/mini.comment", setup = true },
    { "mikavilpas/yazi.nvim", name = "yazi", cmd = "Yazi", deps = { "nvim-lua/plenary.nvim" } },
    { "nickjvandyke/opencode.nvim", name = "opencode" },
    { "folke/flash.nvim", name = "flash" },
}

-- ═══════════════════════════
-- 辅助函数
-- ═══════════════════════════

-- URL 解析辅助函数
local function resolve_src(src)
    if type(src) ~= "string" then
        return src
    end
    if src:match("^https?://") or src:match("^git@") or src:match("^/") then
        return src
    end
    if src:match("^[%w_.-]+/[%w_.-]+$") then
        return "https://github.com/" .. src
    end
    return src
end

-- 插件名获取函数
local function plugin_name(spec)
    if spec.name then
        return spec.name
    end
    local src = spec.src or ""
    local name = src:match("([^/]+)$") or src
    return name:gsub("%.git$", "")
end

-- 判断是否懒加载
-- 懒加载由触发器决定：有 event/ft/cmd 即懒加载；lazy=false 可强制立即加载
local function is_lazy(spec)
    if spec.lazy == false then
        return false
    end
    return spec.event ~= nil or spec.ft ~= nil or spec.cmd ~= nil
end

-- 获取插件磁盘路径（vim.pack 为唯一来源）
local function get_path(name)
    local ok, res = pcall(vim.pack.get, { name }, { info = false })
    return ok and res and res[1] and res[1].path or nil
end

-- ═══════════════════════════
-- 构建系统
-- ═══════════════════════════

local function write_stamp(path)
    local f = io.open(path, "w")
    if f then
        f:close()
    end
end

-- 构建结果落盘：成功写 .build_done，失败写 .build_failed，避免每次启动重试
local function finish_build(name, path, ok, err)
    M.is_building[name] = false
    if ok then
        os.remove(path .. "/.build_failed")
        write_stamp(path .. "/.build_done")
        vim.notify("[]" .. name .. " build success.", vim.log.levels.INFO)
    else
        write_stamp(path .. "/.build_failed")
        vim.notify("[]" .. name .. " build failed:\n" .. tostring(err), vim.log.levels.ERROR)
    end
end

-- 执行构建命令：以 ":" 开头为 Vim 命令，否则为 shell 命令（cwd = 插件目录）
local function run_build(name, path, build_cmd)
    if not build_cmd or not path or M.is_building[name] then
        return
    end
    M.is_building[name] = true

    local is_table = type(build_cmd) == "table"
    local first = is_table and build_cmd[1] or build_cmd
    local is_vim_cmd = type(first) == "string" and first:sub(1, 1) == ":"

    if is_vim_cmd then
        local vim_cmd = is_table and table.concat(build_cmd, " ") or build_cmd
        vim.schedule(function()
            vim.notify("Running " .. name .. " build command...", vim.log.levels.INFO)
            pcall(vim.cmd.packadd, name)
            local ok, err = pcall(vim.cmd, vim_cmd:sub(2))
            finish_build(name, path, ok, err)
        end)
        return
    end

    -- 字符串按空白切分；表格原样作为 argv，保留含空格的参数
    local argv = is_table and build_cmd or vim.split(build_cmd, "%s+", { trimempty = true })
    vim.notify("Building " .. name .. " (Background)...", vim.log.levels.INFO)
    vim.system(argv, { cwd = path }, function(out)
        vim.schedule(function()
            finish_build(name, path, out.code == 0, out.stderr or "Unknown Error")
        end)
    end)
end

-- 健康检查：已构建或已失败均跳过，避免每次启动重试
local function check_health(name, build_cmd)
    if not build_cmd then
        return
    end
    local path = get_path(name)
    if not path then
        return
    end
    if vim.fn.filereadable(path .. "/.build_done") == 1 or vim.fn.filereadable(path .. "/.build_failed") == 1 then
        return
    end
    run_build(name, path, build_cmd)
end

-- 单一 PackChanged 监听器：安装/更新后按 M.builds 重建
-- 必须先于 vim.pack.add 注册，才能响应首次安装
vim.api.nvim_create_autocmd("PackChanged", {
    group = vim.api.nvim_create_augroup("pack_build_listener", { clear = true }),
    callback = function(ev)
        local data = ev.data
        local build_cmd = data.spec and M.builds[data.spec.name]
        if build_cmd and (data.kind == "update" or data.kind == "install") then
            os.remove(data.path .. "/.build_done")
            os.remove(data.path .. "/.build_failed")
            run_build(data.spec.name, data.path, build_cmd)
        end
    end,
})

-- ═══════════════════════════
-- 懒加载触发器管理
-- ═══════════════════════════

-- 注册懒加载触发器并记录到 M.triggers
local function setup_lazy(name, spec)
    local group = vim.api.nvim_create_augroup("lazy_" .. name, { clear = true })

    -- 记录触发器信息
    local info = { augroup = group, cmds = {} }
    M.triggers[name] = info
    local function trigger()
        M.load(name)
    end

    -- 事件触发 (event)
    if spec.event then
        local events = type(spec.event) == "table" and spec.event or { spec.event }
        for _, event in ipairs(events) do
            vim.api.nvim_create_autocmd(event, {
                group = group,
                once = true,
                callback = trigger,
            })
        end
    end

    -- 文件类型触发 (ft)
    if spec.ft then
        local fts = type(spec.ft) == "table" and spec.ft or { spec.ft }
        for _, ft in ipairs(fts) do
            vim.api.nvim_create_autocmd("FileType", {
                group = group,
                pattern = ft,
                once = true,
                callback = trigger,
            })
        end
    end

    -- 命令触发 (cmd)
    if spec.cmd then
        local cmds = type(spec.cmd) == "table" and spec.cmd or { spec.cmd }
        for _, cmd in ipairs(cmds) do
            table.insert(info.cmds, cmd)
            vim.api.nvim_create_user_command(cmd, function(args)
                pcall(vim.api.nvim_del_user_command, cmd)
                M.load(name)
                local ok, err = pcall(vim.api.nvim_cmd, {
                    cmd = cmd,
                    args = args.fargs,
                    bang = args.bang,
                    range = args.range > 0 and { args.line1, args.line2 } or nil,
                }, {})
                if not ok then
                    vim.notify("Command " .. cmd .. " error: " .. tostring(err), vim.log.levels.WARN)
                end
            end, {
                nargs = "*",
                bang = true,
                range = true,
                desc = "Lazy: " .. name,
            })
        end
    end
end

-- 懒加载触发器清理
local function cleanup_triggers(name)
    local info = M.triggers[name]
    if not info then
        return
    end

    -- 清理 augroup (event + ft)
    if info.augroup then
        pcall(vim.api.nvim_clear_autocmds, { group = info.augroup })
    end

    -- 清理占位 user command
    for _, cmd in ipairs(info.cmds or {}) do
        pcall(vim.api.nvim_del_user_command, cmd)
    end

    M.triggers[name] = nil
end

-- ═══════════════════════════
-- 插件管理
-- ═══════════════════════════

-- 加载插件自定义配置，返回是否成功
-- 失败时不抛出，仅通知并返回 false，避免阻断后续插件加载
function M.load_config(name)
    local spec = M.specs[name] or {}
    local ok, mod = pcall(require, "plugins." .. name)

    -- 存在配置文件
    local has_conf = #vim.api.nvim_get_runtime_file("lua/plugins/" .. name .. ".lua", false) > 0
    if has_conf then
        if not ok then
            vim.notify("[] load plugins." .. name .. "'s config failed: " .. tostring(mod), vim.log.levels.ERROR)
            return false
        end
        local conf_ok = true
        if type(mod) == "function" then
            conf_ok = pcall(mod, name)
        elseif type(mod) == "table" then
            if type(mod.setup) == "function" then
                conf_ok = pcall(mod.setup, type(mod.opts) == "table" and mod.opts or nil)
            elseif type(mod.config) == "function" then
                conf_ok = pcall(mod.config, name, mod.opts or {})
            end
        end
        if not conf_ok then
            vim.notify("[] run plugins." .. name .. "'s config failed", vim.log.levels.ERROR)
            return false
        end
        return true
    end

    -- 不存在配置文件
    if spec.setup ~= true then
        return true
    end
    -- 模块名解析：显式 module > 仓库名去掉 .nvim > 仓库名，逐个探测
    local candidates = {}
    if spec.module then
        table.insert(candidates, spec.module)
    end
    local stripped = name:gsub("%.nvim$", "")
    if stripped ~= name then
        table.insert(candidates, stripped)
    end
    table.insert(candidates, name)

    local plugin_ok, last_err = false, nil
    for _, cand in ipairs(candidates) do
        local ok, m = pcall(require, cand)
        if ok then
            plugin_ok, mod = true, m
            break
        end
        last_err = last_err or m
    end
    if not plugin_ok then
        vim.notify("[nvim] require " .. name .. " failed: " .. tostring(last_err), vim.log.levels.ERROR)
        return false
    end
    if type(mod.setup) == "function" then
        local s_ok = pcall(mod.setup, type(mod.opts) == "table" and mod.opts or nil)
        if not s_ok then
            vim.notify("[] run " .. name .. ".setup failed", vim.log.levels.ERROR)
            return false
        end
    end
    return true
end

-- 加载单个插件
function M.load(name)
    local spec = M.specs[name]
    if not spec or M.loaded[name] then
        return
    end
    if M.disabled[name] then
        return
    end

    -- 递归加载依赖
    if spec.deps then
        local deps = type(spec.deps) == "table" and spec.deps or { spec.deps }
        for _, dep in ipairs(deps) do
            if type(dep) == "string" then
                local dep_name = plugin_name({ src = dep })
                if not M.specs[dep_name] and not M.loaded[dep_name] then
                    M.add({ dep })
                end
                M.load(dep_name)
            end
        end
    end

    -- 清理触发器
    cleanup_triggers(name)

    -- 挂载插件（全部插件已在 M.setup 中由 vim.pack.add 安装）
    local ok, err = pcall(vim.cmd.packadd, name)
    if not ok then
        vim.notify("[] packadd " .. name .. " failed: " .. tostring(err), vim.log.levels.ERROR)
        return
    end

    -- 构建检查
    check_health(name, spec.build)

    -- 加载插件自定义配置；仅当成功才标记已加载，便于 :PackStatus 反映失败
    if not M.load_config(name) then
        return
    end
    M.loaded[name] = true
end

-- ═══════════════════════════
-- 公开 API
-- ═══════════════════════════

-- 注册单个插件规格
function M.add(spec)
    if type(spec[1]) == "string" and not spec.src then
        spec.src = spec[1]
        spec[1] = nil
    end

    local name = plugin_name(spec)
    spec.name = name

    -- 检查是否禁用
    if spec.enabled == false or M.disabled[name] then
        M.disabled[name] = true
        return
    end

    M.specs[name] = spec

    -- 登记构建命令（由全局 PackChanged 监听器使用）
    if spec.build then
        M.builds[name] = spec.build
    end

    -- 是否懒加载
    if is_lazy(spec) then
        setup_lazy(name, spec)
    else
        if spec.lazy == true and spec.event == nil and spec.ft == nil and spec.cmd == nil then
            vim.notify(
                "[nvim] " .. name .. " 声明了 lazy=true 但没有任何触发器，已改为立即加载",
                vim.log.levels.WARN
            )
        end
        M.load(name)
    end
end

-- 递归收集规格及其依赖，用于启动时一次性注册
local function collect_specs(specs)
    local list, seen = {}, {}
    local function push(src, spec)
        local name = plugin_name({ src = src, name = spec and spec.name })
        if seen[name] then
            return
        end
        seen[name] = true
        table.insert(list, {
            src = resolve_src(src),
            name = name,
        })
    end
    for _, spec in ipairs(specs) do
        push(spec.src, spec)
        if spec.deps then
            local deps = type(spec.deps) == "table" and spec.deps or { spec.deps }
            for _, dep in ipairs(deps) do
                if type(dep) == "string" then
                    push(dep, nil)
                end
            end
        end
    end
    return list
end

-- 批量注册插件 + 启动流程
function M.setup(specs, opts)
    opts = opts or {}

    -- 注册禁用名单
    if opts.disabled then
        for _, name in ipairs(opts.disabled) do
            M.disabled[name] = true
        end
    end

    -- 规范化
    for _, spec in ipairs(specs) do
        if type(spec[1]) == "string" and not spec.src then
            spec.src = spec[1]
            spec[1] = nil
        end
        spec.name = plugin_name(spec)
    end

    -- 先登记构建命令，保证首次安装触发的 PackChanged 能找到它
    for _, spec in ipairs(specs) do
        if spec.build and spec.enabled ~= false and not M.disabled[spec.name] then
            M.builds[spec.name] = spec.build
        end
    end

    -- 批量注册：一次性装好全部插件（含依赖），只登记不加载
    local to_add = vim.tbl_filter(function(spec)
        return spec.enabled ~= false and not M.disabled[spec.name]
    end, specs)
    vim.pack.add(collect_specs(to_add), { load = false, confirm = false })

    -- 逐个注册规格（此处只登记触发器/加载非懒加载插件，不再触发安装）
    for _, spec in ipairs(specs) do
        M.add(spec)
    end
end

-- 获取已加载插件名列表
function M.list_loaded()
    local names = {}
    for name in pairs(M.loaded) do
        table.insert(names, name)
    end
    table.sort(names)
    return names
end

-- :PackStatus 插件状态（只读）；更新/清理/健康检查请用内置命令：
--   :packupdate [++offline] [name]  :packdel ++all  :checkhealth vim.pack
pcall(vim.api.nvim_del_user_command, "PackStatus") -- 重复加载时先删除，保证幂等
vim.api.nvim_create_user_command("PackStatus", function()
    local loaded = M.list_loaded()
    local pending = {}
    for name in pairs(M.specs) do
        if not M.loaded[name] then
            table.insert(pending, name)
        end
    end
    table.sort(pending)
    local disabled = vim.tbl_keys(M.disabled)
    table.sort(disabled)

    local lines = { string.format("插件状态 (%d loaded / %d pending)", #loaded, #pending) }
    local function section(title, names)
        lines[#lines + 1] = title
        for _, n in ipairs(names) do
            lines[#lines + 1] = "    " .. n
        end
        if #names == 0 then
            lines[#lines + 1] = "    (无)"
        end
    end
    section("已加载:", loaded)
    section("待加载 (懒加载/失败):", pending)
    section("已禁用:", disabled)

    vim.api.nvim_echo({ { table.concat(lines, "\n") } }, true, {})
end, { bar = true, desc = "Show plugin load status (update: :packupdate)" })

M.setup(plugins)
return M
