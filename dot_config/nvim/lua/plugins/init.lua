local M = {}

-- ═══════════════════════════
-- 状态
-- ═══════════════════════════

M.specs = {} -- 已注册的插件规格表 { [name] = spec }
M.loaded = {} -- 已加载的插件标记   { [name] = true }
M.disabled = {} -- 禁用插件名单       { [name] = true }
M.triggers = {} -- 懒加载触发器       { [name] = { augroup, cmd, keys } }
M.is_building = {} -- 构建中状态         { [name] = true }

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
    { "NStefan002/visual-surround.nvim", name = "visual-surround" },
    { "mason-org/mason.nvim", name = "mason" },
    { "folke/noice.nvim", name = "noice", deps = { "MunifTanjim/nui.nvim" } },
    { "lewis6991/gitsigns.nvim", name = "gitsigns", event = "BufReadPost" },
    { "hiphish/rainbow-delimiters.nvim", event = "BufReadPost" },
    { "windwp/nvim-autopairs", event = "InsertEnter", setup = true },
    { "windwp/nvim-ts-autotag", ft = { "html", "javascript", "typescript", "vue", "xml" }, setup = true },
    {
        "saghen/blink.cmp",
        name = "blink",
        build = ":lua local ok, err = require('blink.cmp').build():pwait(); if not ok then error(err) end",
        deps = { "saghen/blink.lib", "rafamadriz/friendly-snippets" },
    },
    { "folke/todo-comments.nvim", name = "todo-comments", event = "BufReadPost", deps = { "nvim-lua/plenary.nvim" } },
    { "MeanderingProgrammer/render-markdown.nvim", ft = { "markdown" } },
    { "folke/trouble.nvim", cmd = "Trouble" },
    { "mikavilpas/yazi.nvim", name = "yazi", cmd = "Yazi", deps = { "nvim-lua/plenary.nvim" } },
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
local function is_lazy(spec)
    if spec.lazy == false then
        return false
    end
    return spec.lazy == true or spec.event ~= nil or spec.ft ~= nil or spec.cmd ~= nil or spec.keys ~= nil
end

-- 获取磁盘根目录
local function get_root(name)
    local pack_dir = vim.fn.stdpath("data") .. "/site/pack"
    for _, type_dir in ipairs({ "start", "opt" }) do
        local paths = vim.fn.expand(pack_dir .. "/*/" .. type_dir .. "/" .. name, false, true)
        if type(paths) == "table" and paths[1] and vim.fn.isdirectory(paths[1]) == 1 then
            return paths[1]
        end
    end
    return nil
end

-- ═══════════════════════════
-- 构建系统
-- ═══════════════════════════

-- 执行构建命令
local function run_build(name, build_cmd)
    if not build_cmd or M.is_building[name] then
        return
    end
    local path = get_root(name)
    if not path then
        return
    end
    local stamp = path .. "/.build_done"
    local failed_stamp = path .. "/.build_failed"
    M.is_building[name] = true

    local is_vim_cmd = false
    local vim_cmd_str = ""

    if type(build_cmd) == "string" and build_cmd:sub(1, 1) == ":" then
        is_vim_cmd = true
        vim_cmd_str = build_cmd:sub(2)
    elseif type(build_cmd) == "table" and type(build_cmd[1]) == "string" and build_cmd[1]:sub(1, 1) == ":" then
        is_vim_cmd = true
        vim_cmd_str = table.concat(build_cmd, " ")
    end

    if is_vim_cmd then
        vim.schedule(function()
            vim.notify("Running " .. name .. " setup command...", vim.log.levels.INFO)
            pcall(vim.cmd.packadd, name)
            local ok, err = pcall(vim.cmd, vim_cmd_str)
            M.is_building[name] = false
            if ok then
                os.remove(failed_stamp)
                local f = io.open(stamp, "w")
                if f then
                    f:close()
                end
                vim.notify("[]" .. name .. " setup success.", vim.log.levels.INFO)
            else
                local f = io.open(failed_stamp, "w")
                if f then
                    f:close()
                end
                vim.notify("[]" .. name .. " setup failed: " .. tostring(err), vim.log.levels.ERROR)
            end
        end)
    else
        local final_cmd = {}
        if type(build_cmd) == "string" then
            for word in build_cmd:gmatch("%S+") do
                table.insert(final_cmd, word)
            end
        else
            final_cmd = build_cmd
        end
        vim.schedule(function()
            vim.notify("Building " .. name .. " (Background)...", vim.log.levels.INFO)
        end)
        vim.system(final_cmd, { cwd = path }, function(out)
            M.is_building[name] = false
            if out.code == 0 then
                os.remove(failed_stamp)
                local f = io.open(stamp, "w")
                if f then
                    f:close()
                end
                vim.schedule(function()
                    vim.notify("[]" .. name .. " build success.", vim.log.levels.INFO)
                end)
            else
                vim.schedule(function()
                    local f = io.open(failed_stamp, "w")
                    if f then
                        f:close()
                    end
                    vim.notify(
                        "[]" .. name .. " build failed:\n" .. (out.stderr or "Unknown Error"),
                        vim.log.levels.ERROR
                    )
                end)
            end
        end)
    end
end

-- 健康检查
-- 已构建(.build_done)或构建失败(.build_failed)均跳过，避免每次启动重试
local function check_health(name, build_cmd)
    if not build_cmd then
        return
    end
    local path = get_root(name)
    if not path then
        return
    end
    if vim.fn.filereadable(path .. "/.build_done") == 1 then
        return
    end
    if vim.fn.filereadable(path .. "/.build_failed") == 1 then
        return
    end
    run_build(name, build_cmd)
end

--- 注册 PackChanged 监听器 (安装/更新后自动重建)
-- 使用独立 augroup，重复加载时 clear 避免监听器堆积
local function setup_build_listener(name, build_cmd)
    if not build_cmd then
        return
    end
    if not M.build_augroup then
        M.build_augroup = vim.api.nvim_create_augroup("pack_build_listener", { clear = true })
    end
    vim.api.nvim_create_autocmd("PackChanged", {
        group = M.build_augroup,
        callback = function(ev)
            if
                ev.data.spec
                and ev.data.spec.name == name
                and (ev.data.kind == "update" or ev.data.kind == "install")
            then
                os.remove(ev.data.path .. "/.build_done")
                os.remove(ev.data.path .. "/.build_failed")
                run_build(name, build_cmd)
            end
        end,
    })
end

-- ═══════════════════════════
-- 懒加载触发器管理
-- ═══════════════════════════

-- 注册懒加载触发器并记录到 M.triggers
local function setup_lazy(name, spec)
    local group = vim.api.nvim_create_augroup("lazy_" .. name, { clear = true })

    -- 记录触发器信息
    local info = { augroup = group, cmds = {}, keys = {} }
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

    -- 按键触发 (keys)
    if spec.keys then
        local keys_list
        if type(spec.keys) == "string" then
            keys_list = { { spec.keys } }
        elseif type(spec.keys[1]) == "string" then
            keys_list = {}
            for _, k in ipairs(spec.keys) do
                table.insert(keys_list, { k })
            end
        else
            keys_list = spec.keys
        end

        for _, ks in ipairs(keys_list) do
            local lhs = ks[1]
            local modes = ks.mode or "n"
            if type(modes) == "string" then
                modes = { modes }
            end
            local opts = {
                desc = ks.desc or ("Lazy: " .. name),
                silent = true,
            }

            for _, mode in ipairs(modes) do
                table.insert(info.keys, { mode = mode, lhs = lhs }) -- 记录
                vim.keymap.set(mode, lhs, function()
                    -- 删除懒加载占位键映射
                    pcall(vim.keymap.del, mode, lhs)
                    -- 同步加载插件
                    M.load(name)
                    -- 回放按键，触发插件自身的键映射
                    local feed = vim.api.nvim_replace_termcodes(lhs, true, false, true)
                    vim.api.nvim_feedkeys(feed, "m", false)
                end, opts)
            end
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

    -- 清理占位 keymap
    for _, k in ipairs(info.keys or {}) do
        pcall(vim.keymap.del, k.mode, k.lhs)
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
                conf_ok = pcall(mod.setup, mod.opts)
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
    if spec.opts == nil and spec.setup ~= true then
        return true
    end
    if not ok then
        vim.notify("[] require " .. name .. " failed: " .. tostring(mod), vim.log.levels.ERROR)
        return false
    end
    if type(mod.setup) == "function" then
        local s_ok = pcall(mod.setup, mod.opts)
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

    -- 挂载插件
    local ok, err = pcall(vim.cmd.packadd, name)
    if not ok then
        local check = pcall(vim.pack.add, {
            { src = resolve_src(spec.src), name = name, version = spec.version, subdir = spec.subdir },
        }, { confirm = false })
        if not check then
            vim.notify("[] require " .. name .. " failed: " .. tostring(err), vim.log.levels.ERROR)
            return
        end
    end

    -- 构建检查
    check_health(name, spec.build)

    -- 加载插件自定义配置；仅当成功才标记已加载，便于 :PackStatus 反映失败
    if not M.load_config(name) then
        return
    end
    M.loaded[name] = true
end

-- 扫描磁盘，删除不在 specs 也不在 disabled 中的孤儿插件
function M.sync()
    local protected = {}
    for n in pairs(M.specs) do
        protected[n] = true
    end
    for _, spec in pairs(M.specs) do
        if spec.deps then
            local deps = type(spec.deps) == "table" and spec.deps or { spec.deps }
            for _, dep in ipairs(deps) do
                if type(dep) == "string" then
                    protected[plugin_name({ src = dep })] = true
                end
            end
        end
    end
    local orphans = {}
    for _, p in ipairs(vim.pack.get()) do
        local n = p.spec.name
        if not protected[n] and not p.active then
            table.insert(orphans, n)
        end
    end
    if #orphans > 0 then
        vim.schedule(function()
            vim.pack.del(orphans)
        end)
    end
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

    -- 注册构建监听
    if spec.build then
        setup_build_listener(name, spec.build)
    end

    -- 是否懒加载
    if is_lazy(spec) then
        setup_lazy(name, spec)
    else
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
            version = spec and spec.version or nil,
            subdir = spec and spec.subdir or nil,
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

    -- 批量注册：一次性装好全部插件（含依赖），只登记不加载
    vim.api.nvim_create_autocmd("VimEnter", {
        group = vim.api.nvim_create_augroup("PackBatchInstall", { clear = true }),
        once = true,
        callback = function()
            vim.pack.add(collect_specs(specs), { load = false, confirm = false })
        end,
    })

    -- 逐个注册规格（此处只会登记触发器/构建监听，不再触发安装）
    for _, spec in ipairs(specs) do
        M.add(spec)
    end

    M.sync()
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

-- ═══════════════════════════
-- 公开 API
-- ═══════════════════════════

-- Tab 补全返回匹配前缀的已注册插件名
local function complete_plugins(arg_lead)
    local names = {}
    for name in pairs(M.specs) do
        if name:lower():find(arg_lead:lower(), 1, true) == 1 then
            table.insert(names, name)
        end
    end
    table.sort(names)
    return names
end

-- :PackUpdate 更新插件
pcall(vim.api.nvim_del_user_command, "PackUpdate") -- 重复加载时先删除，保证幂等
vim.api.nvim_create_user_command("PackUpdate", function(opts)
    local targets = #opts.fargs > 0 and opts.fargs or nil
    vim.notify(
        "Checking updates for: " .. (targets and table.concat(targets, ", ") or "all plugins") .. "...",
        vim.log.levels.INFO
    )
    vim.pack.update(targets, {
        force = opts.bang,
    })
end, {
    nargs = "*",
    bang = true,
    complete = complete_plugins,
    desc = "Update plugins (use ! to skip confirmation)",
})

-- :PackStatus 插件状态
pcall(vim.api.nvim_del_user_command, "PackStatus") -- 重复加载时先删除，保证幂等
vim.api.nvim_create_user_command("PackStatus", function(opts)
    if #opts.fargs > 0 or opts.bang then
        vim.pack.update(#opts.fargs > 0 and opts.fargs or nil, { offline = true })
        return
    end

    local loaded = M.list_loaded()
    local pending = {}
    for name in pairs(M.specs) do
        if not M.loaded[name] then
            table.insert(pending, name)
        end
    end
    table.sort(pending)

    local lines = {
        string.format("╭── 插件状态 (%d loaded / %d pending) ──", #loaded, #pending),
        "│",
        "├─ [] 已加载:",
    }
    for _, n in ipairs(loaded) do
        lines[#lines + 1] = "│    " .. n
    end
    table.insert(lines, "├─ [*] 待加载 (懒加载):")
    for _, n in ipairs(pending) do
        lines[#lines + 1] = "│    " .. n
    end
    table.insert(lines, "├─ [/] 已禁用:")
    local has_disabled = false
    for name in pairs(M.disabled) do
        lines[#lines + 1] = "│    " .. name
        has_disabled = true
    end
    if not has_disabled then
        lines[#lines + 1] = "│    (无)"
    end
    table.insert(lines, "╰─")

    vim.api.nvim_echo(
        vim.tbl_map(function(l)
            return { l .. "\n", "Normal" }
        end, lines),
        true,
        {}
    )
end, {
    nargs = "*",
    bang = true,
    complete = complete_plugins,
    desc = "Show plugin status (use ! for version review UI)",
})

M.setup(plugins)
return M
