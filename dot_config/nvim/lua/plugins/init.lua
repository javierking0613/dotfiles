local M = {}

-- ═══════════════════════════
-- 状态
-- ═══════════════════════════

M.specs = {} -- 已注册的插件规格表 { [name] = spec }
M.loaded = {} -- 已加载的插件标记   { [name] = true }
M.disabled = {} -- 禁用插件名单       { [name] = true }
M.triggers = {} -- 懒加载触发器       { [name] = { augroup, cmds, keys } }
M.builds = {} -- 构建命令表         { [name] = build }
M.build_status = {} -- 构建状态         { [name] = "pending"|"building"|"done"|"failed" }
M.build_errors = {} -- 最近一次构建错误   { [name] = string }
M.build_waiters = {} -- 构建完成后加载的插件 { [name] = root_name }
M.build_jobs = {} -- 运行中的构建任务     { [name] = SystemObj }
M.build_gen = {} -- 构建代次，用于丢弃过期结果 { [name] = integer }
M.build_running = nil -- 当前正在构建的插件名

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
    { "folke/flash.nvim", name = "flash", keys = true },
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
-- 懒加载由触发器决定：有 event/ft/cmd/keys 即懒加载；lazy=false 可强制立即加载
local function is_lazy(spec)
    if spec.lazy == false then
        return false
    end
    return spec.event ~= nil or spec.ft ~= nil or spec.cmd ~= nil or spec.keys ~= nil
end

-- 获取 vim.pack 记录（路径、版本等）
local function get_pack(name)
    local ok, res = pcall(vim.pack.get, { name }, { info = false })
    if ok and type(res) == "table" and res[1] then
        return res[1]
    end
end

-- 获取插件磁盘路径（vim.pack 为唯一来源）
local function get_path(name)
    local data = get_pack(name)
    return data and data.path or nil
end

-- 获取插件当前提交版本
local function get_rev(name)
    local data = get_pack(name)
    return data and data.rev or nil
end

-- ═══════════════════════════
-- 构建系统
-- ═══════════════════════════

-- 构建状态放在 state 目录，避免写插件目录，也避免更新时被 git 清理
local STATE_DIR = vim.fs.joinpath(vim.fn.stdpath("state"), "pack-build")
local WORKER_PATH = vim.fs.joinpath(STATE_DIR, "worker.lua")

-- 在独立的 headless Neovim 中执行 Vim 构建命令：
-- 主进程不会执行可能包含 :wait()/:pwait() 的构建，避免阻塞界面。
local WORKER_SOURCE = [[
local path = assert(arg[1], "missing plugin path")
local cmd = assert(arg[2], "missing build command")
local extra = {}
for i = 3, #arg do
    extra[#extra + 1] = arg[i]
end
for i = #extra, 1, -1 do
    vim.opt.rtp:prepend(extra[i])
end
vim.opt.rtp:prepend(path)
local ok, err = pcall(vim.cmd, cmd)
if not ok then
    io.stderr:write(tostring(err) .. "\n")
    vim.cmd.cquit(1)
end
]]

local function stamp_base(name)
    local safe = name:gsub("[^%w%.%-]", "_")
    return vim.fs.joinpath(STATE_DIR, safe)
end

local function stamp_paths(name)
    local base = stamp_base(name)
    return base .. ".done", base .. ".failed"
end

local function read_stamp(path)
    local f = io.open(path, "r")
    if not f then
        return nil
    end
    local data = f:read("*a") or ""
    f:close()
    return data
end

local function write_stamp(path, data)
    local ok = pcall(vim.fs.mkdir, STATE_DIR, { parents = true })
    if not ok then
        return
    end
    local f = io.open(path, "w")
    if f then
        f:write(data or "")
        f:close()
    end
end

local function stamp_rev(data)
    if not data then
        return nil
    end
    return data:match("^[^\n]*")
end

-- 标记为空（旧版本迁移）或与当前提交一致时才有效
local function stamp_valid(data, rev)
    if not data then
        return false
    end
    local stamped = stamp_rev(data)
    return stamped == "" or rev == nil or stamped == rev
end

-- 迁移旧版本写在插件目录中的 .build_done/.build_failed
local function migrate_legacy(name, path, rev)
    local done, failed = stamp_paths(name)
    if read_stamp(done) or read_stamp(failed) or not path then
        return
    end

    local legacy_done = path .. "/.build_done"
    local legacy_failed = path .. "/.build_failed"
    if vim.fn.filereadable(legacy_done) == 1 then
        write_stamp(done, rev or "")
        os.remove(legacy_done)
        os.remove(legacy_failed)
    elseif vim.fn.filereadable(legacy_failed) == 1 then
        write_stamp(failed, (rev or "") .. "\nlegacy build failure\n")
        os.remove(legacy_failed)
    end
end

-- 读取并缓存构建状态；没有标记时返回 nil
local function ensure_build_status(name)
    if M.build_status[name] then
        return M.build_status[name]
    end
    if not M.builds[name] then
        return nil
    end

    local path = get_path(name)
    if not path then
        return nil
    end
    local rev = get_rev(name)
    local done, failed = stamp_paths(name)

    local done_data = read_stamp(done)
    local failed_data = read_stamp(failed)
    if not done_data and not failed_data then
        migrate_legacy(name, path, rev)
        done_data = read_stamp(done)
        failed_data = read_stamp(failed)
    end

    if stamp_valid(done_data, rev) then
        M.build_status[name] = "done"
        M.build_errors[name] = nil
        if failed_data then
            os.remove(failed)
        end
        return "done"
    end

    if done_data then
        os.remove(done)
    end
    if stamp_valid(failed_data, rev) then
        M.build_status[name] = "failed"
        M.build_errors[name] = failed_data:match("^[^\n]*\n(.*)$") or failed_data
        return "failed"
    end

    if failed_data then
        os.remove(failed)
    end
    return nil
end

-- 构建队列与刷新调度
local build_queue, build_queued = {}, {}
local flush_scheduled = false
local flush_builds -- 前向声明，供调度和完成回调使用

local function schedule_flush()
    if flush_scheduled then
        return
    end
    flush_scheduled = true
    vim.schedule(function()
        flush_scheduled = false
        if flush_builds then
            flush_builds()
        end
    end)
end

local function enqueue_build(name)
    if not M.builds[name] then
        return
    end
    M.build_status[name] = "pending"
    M.build_errors[name] = nil
    if not build_queued[name] then
        build_queued[name] = true
        table.insert(build_queue, name)
    end
    schedule_flush()
end

-- 取消运行中的构建；递增代次后，迟到的回调会被丢弃
local function cancel_build(name)
    M.build_gen[name] = (M.build_gen[name] or 0) + 1
    local job = M.build_jobs[name]
    if job then
        pcall(function()
            job:kill(15)
        end)
    end
    M.build_jobs[name] = nil
end

local function invalidate_build(name, path)
    cancel_build(name)
    local done, failed = stamp_paths(name)
    os.remove(done)
    os.remove(failed)
    if path then
        os.remove(path .. "/.build_done")
        os.remove(path .. "/.build_failed")
    end
    M.build_status[name] = "pending"
    M.build_errors[name] = nil
end

-- 请求加载前确保构建完成：
-- 返回 true 表示可以继续加载；否则登记等待并在后台构建。
local function request_build(name, root)
    if not M.builds[name] then
        return true
    end

    local status = ensure_build_status(name)
    if status == "done" then
        return true
    end
    if status == "failed" then
        return false
    end

    if status == nil then
        enqueue_build(name)
    end
    -- 记录根插件：依赖构建完成后继续加载最初请求的插件
    M.build_waiters[name] = root or name
    return false
end

-- 收集插件及其依赖的路径，供构建子进程加入 runtimepath
local function collect_build_paths(name)
    local paths, seen = {}, {}
    local function add(n, spec)
        if not n or seen[n] then
            return
        end
        seen[n] = true
        local path = get_path(n)
        if path then
            paths[#paths + 1] = path
        end
        spec = spec or M.specs[n]
        if not spec or not spec.deps then
            return
        end
        local deps = type(spec.deps) == "table" and spec.deps or { spec.deps }
        for _, dep in ipairs(deps) do
            local src = type(dep) == "string" and dep or (dep.src or dep[1])
            local dn = type(dep) == "table" and dep.name or nil
            if not dn and src then
                dn = plugin_name({ src = src })
            end
            add(dn, type(dep) == "table" and dep or nil)
        end
    end
    add(name)
    return paths
end

local function finish_build(name, gen, ok, err)
    if M.build_running == name then
        M.build_running = nil
    end
    M.build_jobs[name] = nil

    -- 期间发生更新或手动重建，当前结果已过期
    if gen ~= M.build_gen[name] then
        schedule_flush()
        return
    end

    local done, failed = stamp_paths(name)
    local rev = get_rev(name)
    if ok then
        M.build_status[name] = "done"
        M.build_errors[name] = nil
        write_stamp(done, rev or "")
        os.remove(failed)
        vim.notify("[" .. name .. "] build success.", vim.log.levels.INFO)

        local root = M.build_waiters[name]
        M.build_waiters[name] = nil
        if root then
            vim.schedule(function()
                if M.build_status[name] == "done" then
                    -- 只有当前插件自身的构建可以跳过检查；
                    -- 如果等待者是依赖它的父插件，父插件仍需通过自己的构建检查。
                    M.load(root, { build_ready = root == name })
                end
            end)
        end
    else
        M.build_status[name] = "failed"
        M.build_errors[name] = err or "Unknown Error"
        write_stamp(failed, (rev or "") .. "\n" .. tostring(err or "Unknown Error") .. "\n")
        os.remove(done)
        M.build_waiters[name] = nil
        vim.notify("[" .. name .. "] build failed:\n" .. tostring(err), vim.log.levels.ERROR)
    end

    schedule_flush()
end

local function spawn_build(name, gen, argv, cwd)
    local ok, job = pcall(vim.system, argv, { cwd = cwd }, function(out)
        vim.schedule(function()
            local err = out.stderr
            if not err or err == "" then
                err = out.stdout or "Unknown Error"
            end
            finish_build(name, gen, out.code == 0, err)
        end)
    end)

    if not ok then
        vim.schedule(function()
            finish_build(name, gen, false, tostring(job))
        end)
        return false
    end

    M.build_jobs[name] = job
    return true
end

local function start_build(name)
    local build_cmd = M.builds[name]
    local path = get_path(name)
    if not build_cmd or not path then
        M.build_status[name] = nil
        return false
    end

    local gen = (M.build_gen[name] or 0) + 1
    M.build_gen[name] = gen
    M.build_status[name] = "building"
    M.build_errors[name] = nil
    vim.notify("Building " .. name .. " (Background)...", vim.log.levels.INFO)

    local is_table = type(build_cmd) == "table"
    local first = is_table and build_cmd[1] or build_cmd
    local is_vim_cmd = type(first) == "string" and first:sub(1, 1) == ":"

    if is_vim_cmd then
        local vim_cmd = is_table and table.concat(build_cmd, " ") or build_cmd
        write_stamp(WORKER_PATH, WORKER_SOURCE)

        local paths = collect_build_paths(name)
        local argv = { vim.v.progpath, "--headless", "--clean", "-l", WORKER_PATH, path, vim_cmd:sub(2) }
        for i = 2, #paths do
            argv[#argv + 1] = paths[i]
        end
        return spawn_build(name, gen, argv, path)
    end

    -- 字符串按空白切分；表格原样作为 argv，保留含空格的参数
    local argv = is_table and build_cmd or vim.split(build_cmd, "%s+", { trimempty = true })
    return spawn_build(name, gen, argv, path)
end

flush_builds = function()
    if M.build_running then
        return
    end
    while #build_queue > 0 do
        local name = table.remove(build_queue, 1)
        build_queued[name] = nil
        if M.builds[name] and M.build_status[name] ~= "done" then
            M.build_running = name
            local started = start_build(name)
            if started then
                return
            end
            M.build_running = nil
        end
    end
end

-- 单一 PackChanged 监听器：安装/更新后让旧构建失效并重新排队
-- 必须先于 vim.pack.add 注册，才能响应首次安装
vim.api.nvim_create_autocmd("PackChanged", {
    group = vim.api.nvim_create_augroup("pack_build_listener", { clear = true }),
    callback = function(ev)
        local data = ev.data
        local name = data.spec and data.spec.name
        if not name or not M.builds[name] then
            return
        end

        if data.kind == "install" or data.kind == "update" then
            invalidate_build(name, data.path)
            enqueue_build(name)
        elseif data.kind == "delete" then
            cancel_build(name)
            local done, failed = stamp_paths(name)
            os.remove(done)
            os.remove(failed)
            M.build_status[name] = nil
            M.build_errors[name] = nil
            M.build_waiters[name] = nil
        end
    end,
})

-- ═══════════════════════════
-- 懒加载触发器管理
-- ═══════════════════════════

-- keys 触发器只支持 n/x/o 模式下的普通函数映射，避免在表达式、
-- 插入模式或终端模式中执行插件 setup。
local function is_valid_key(key)
    if type(key) ~= "table" or type(key.lhs) ~= "string" or type(key.action) ~= "function" then
        return false
    end
    if key.expr then
        return false
    end
    if key.mode ~= nil and type(key.mode) ~= "string" and type(key.mode) ~= "table" then
        return false
    end
    local modes = type(key.mode) == "table" and key.mode or { key.mode or "n" }
    for _, mode in ipairs(modes) do
        if type(mode) ~= "string" or (mode ~= "n" and mode ~= "x" and mode ~= "o") then
            return false
        end
    end
    return true
end

-- 注册或重新注册按键分发映射；映射本身就是最终映射，不做占位和按键重放
local function apply_key_triggers(name)
    local info = M.triggers[name]
    local keys = info and info.keys
    if not keys then
        return
    end

    for _, key in ipairs(keys) do
        local modes = type(key.mode) == "table" and key.mode or { key.mode or "n" }
        local opts = {
            desc = key.desc or ("Lazy: " .. name),
            silent = key.silent,
        }
        if key.buffer then
            opts.buffer = key.buffer
        end
        for _, mode in ipairs(modes) do
            vim.keymap.set(mode, key.lhs, function()
                if M.load(name) then
                    key.action()
                end
            end, opts)
        end
    end
end

-- 注册懒加载触发器并记录到 M.triggers
local function setup_lazy(name, spec)
    local group = vim.api.nvim_create_augroup("lazy_" .. name, { clear = true })

    -- 记录触发器信息
    local info = { augroup = group, cmds = {} }
    M.triggers[name] = info
    local function trigger()
        M.load(name)
    end

    -- 按键触发 (keys)：描述符由 config/keymap.lua 提供
    if spec.keys then
        local keys
        if type(spec.keys) == "table" then
            keys = spec.keys
        else
            local ok, keymap = pcall(require, "config.keymap")
            keys = ok and type(keymap) == "table" and keymap.lazy_keys and keymap.lazy_keys[name] or nil
        end
        if type(keys) == "table" then
            local valid = {}
            for _, key in ipairs(keys) do
                if is_valid_key(key) then
                    valid[#valid + 1] = key
                else
                    vim.notify(
                        "[nvim] "
                            .. name
                            .. " 的 keys 触发器只支持 n/x/o 下的普通函数映射，已忽略该键位",
                        vim.log.levels.WARN
                    )
                end
            end
            if #valid > 0 then
                info.keys = valid
                apply_key_triggers(name)
            end
        else
            vim.notify("[nvim] " .. name .. " 的 keys 触发器没有可用配置", vim.log.levels.WARN)
        end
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
                local loaded = M.load(name)
                if not loaded then
                    -- 加载失败或等待构建时恢复占位命令，之后可以重试
                    if M.specs[name] then
                        setup_lazy(name, M.specs[name])
                    end
                    return
                end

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

-- 懒加载触发器清理；keys 分发映射需要保留，以便失败后重试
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

    info.augroup = nil
    info.cmds = nil
    if info.keys then
        M.triggers[name] = info
    else
        M.triggers[name] = nil
    end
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
        local req_ok, m = pcall(require, cand)
        if req_ok then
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

-- 依赖解析
local function resolve_dep(dep)
    if type(dep) == "string" then
        local name = plugin_name({ src = dep })
        return name, dep, M.specs[name]
    end
    if type(dep) == "table" then
        local src = dep.src or dep[1]
        local name = dep.name or (type(src) == "string" and plugin_name({ src = src })) or nil
        return name, src, M.specs[name] or dep
    end
    return nil
end

-- 把 deps 规范成数组（string / 单 spec 表 / 数组 三种形态）
local function normalize_deps(spec)
    local d = spec.deps
    if d == nil then
        return
    end
    if type(d) ~= "table" then
        spec.deps = { d }
    elseif d[1] == nil and (d.src or d.name) then
        spec.deps = { d }
    end
end

-- 隐式依赖登记：只写 M.specs / M.builds，不建触发器、不加载
local function register_implicit(name, dep)
    local src = type(dep) == "string" and dep or (dep.src or dep[1])
    local spec = type(dep) == "table" and dep or { src = src }
    spec.src, spec.name = src, name
    normalize_deps(spec)
    M.specs[name] = spec
    if spec.build then
        M.builds[name] = spec.build
    end
    return spec
end

-- 加载单个插件
local function load_one(name, opts)
    opts = opts or {}
    local spec = M.specs[name] or {}

    -- 需要构建的插件在产物就绪前不挂载，避免 require 到不完整的代码
    if spec.build and not opts.build_ready then
        if not request_build(name, opts.root or name) then
            return false
        end
    end

    cleanup_triggers(name)

    local ok, err = pcall(vim.cmd.packadd, name)
    if not ok then
        vim.notify("[×] packadd " .. name .. " failed: " .. tostring(err), vim.log.levels.ERROR)
        return false
    end

    local config_ok = M.load_config(name)

    -- 插件配置可能覆盖同名按键，重新注册分发映射以保持 keymap.lua 的优先级；
    -- 配置失败时也保留分发映射，便于下次按键重试。
    if M.triggers[name] and M.triggers[name].keys then
        apply_key_triggers(name)
    end

    if not config_ok then
        return false
    end
    M.loaded[name] = true
    return true
end

-- DFS 后序收集依赖并顺序加载；返回是否全部加载成功
function M.load(name, opts)
    opts = opts or {}
    if M.loaded[name] then
        return true
    end
    if M.disabled[name] or not M.specs[name] then
        return false
    end

    local order, state = {}, {} -- 0/nil=未访问 1=访问中 2=已完成
    local function visit(n)
        if M.loaded[n] or M.disabled[n] then
            return
        end
        if state[n] == 1 or state[n] == 2 then
            return
        end
        local spec = M.specs[n]
        if not spec then
            return
        end

        state[n] = 1
        normalize_deps(spec)
        for _, dep in ipairs(spec.deps or {}) do
            local dn, dsrc = resolve_dep(dep)
            if dn then
                if not M.specs[dn] and dsrc then
                    register_implicit(dn, dep)
                end
                visit(dn)
            end
        end
        state[n] = 2
        order[#order + 1] = n
    end
    visit(name)

    for _, n in ipairs(order) do
        if not M.loaded[n] and not M.disabled[n] then
            local ready = n == name and opts.build_ready or false
            local ok = load_one(n, { build_ready = ready, root = name })
            if not ok then
                if n ~= name then
                    vim.notify("[×] dependency " .. n .. " failed to load", vim.log.levels.WARN)
                end
                return false
            end
        end
    end
    return true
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
        if spec.lazy == true and spec.event == nil and spec.ft == nil and spec.cmd == nil and spec.keys == nil then
            vim.notify(
                "[nvim] " .. name .. " 声明了 lazy=true 但没有任何触发器，已改为立即加载",
                vim.log.levels.WARN
            )
        end
        M.load(name)
        -- lazy=false 且声明了 keys：插件已立即加载，但仍需注册分发映射
        if spec.keys then
            setup_lazy(name, { keys = spec.keys })
        end
    end
end

-- 递归收集规格及其依赖，用于启动时一次性注册
local function collect_specs(specs)
    local list, seen = {}, {}
    local spec_by_name = {}
    for _, spec in ipairs(specs) do
        spec_by_name[spec.name or plugin_name(spec)] = spec
    end

    local queue = {}
    for _, spec in ipairs(specs) do
        table.insert(queue, spec)
    end

    local function enqueue_dep(dep)
        if type(dep) == "string" then
            local n = plugin_name({ src = dep })
            table.insert(queue, spec_by_name[n] or { src = dep, name = n })
        elseif type(dep) == "table" then
            local src = dep.src or dep[1]
            if src then
                local n = dep.name or plugin_name({ src = src })
                -- 已在 specs 中声明：拿回它，继续展开它的 deps
                table.insert(queue, spec_by_name[n] or {
                    src = src,
                    name = n,
                    deps = dep.deps, -- 携带 dep 自己的 deps，保证继续递归
                })
            end
        end
    end

    while #queue > 0 do
        local spec = table.remove(queue, 1)
        local src = spec.src or spec[1]
        if src then
            local n = spec.name or plugin_name(spec)
            if not seen[n] then
                seen[n] = true
                table.insert(list, { src = resolve_src(src), name = n })

                if spec.deps then
                    local deps = type(spec.deps) == "table" and spec.deps or { spec.deps }
                    for _, dep in ipairs(deps) do
                        enqueue_dep(dep)
                    end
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

    -- 后台补齐尚未构建的插件：即使插件是懒加载，也在启动后提前构建
    for name in pairs(M.builds) do
        if not M.build_status[name] then
            local status = ensure_build_status(name)
            if status == nil then
                enqueue_build(name)
            end
        end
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

    local labels = {
        pending = "等待构建",
        building = "构建中",
        done = "已完成",
        failed = "失败",
    }
    local builds = vim.tbl_keys(M.builds)
    table.sort(builds)
    lines[#lines + 1] = "构建:"
    if #builds == 0 then
        lines[#lines + 1] = "    (无)"
    end
    for _, n in ipairs(builds) do
        local status = ensure_build_status(n) or "未开始"
        local line = "    " .. n .. ": " .. (labels[status] or status)
        if status == "failed" and M.build_errors[n] then
            local err = tostring(M.build_errors[n]):gsub("%s+", " ")
            if #err > 120 then
                err = err:sub(1, 120) .. "..."
            end
            line = line .. " (" .. err .. ")"
        end
        lines[#lines + 1] = line
    end

    vim.api.nvim_echo({ { table.concat(lines, "\n") } }, true, {})
end, { bar = true, desc = "Show plugin load status (update: :packupdate)" })

-- :PackBuild {name}：清理失败标记并在后台重新构建
pcall(vim.api.nvim_del_user_command, "PackBuild")
vim.api.nvim_create_user_command("PackBuild", function(opts)
    local name = opts.args
    if not M.builds[name] then
        vim.notify("[nvim] 没有需要构建的插件: " .. name, vim.log.levels.WARN)
        return
    end

    cancel_build(name)
    local done, failed = stamp_paths(name)
    os.remove(done)
    os.remove(failed)
    local path = get_path(name)
    if path then
        os.remove(path .. "/.build_done")
        os.remove(path .. "/.build_failed")
    end
    M.build_status[name] = "pending"
    M.build_errors[name] = nil
    M.build_waiters[name] = name
    enqueue_build(name)
end, {
    nargs = 1,
    complete = function()
        local names = vim.tbl_keys(M.builds)
        table.sort(names)
        return names
    end,
    desc = "Rebuild a plugin in the background",
})

M.setup(plugins)
return M
