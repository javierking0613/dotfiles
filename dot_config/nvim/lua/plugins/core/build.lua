-- 构建系统：标记文件、串行队列、headless worker 子进程。
-- 注意：本模块在 require 时就注册 PackChanged 监听器，
-- 必须先于 M.setup() 里的 vim.pack.add 加载，才能收到首次安装事件。
local M = require("plugins.core.state")
local S = require("plugins.core.spec")
local notify = require("config.functions")

local B = {}

-- 构建状态放在 state 目录，避免写插件目录，也避免更新时被 git 清理
local STATE_DIR = vim.fs.joinpath(vim.fn.stdpath("state"), "pack-build")
local WORKER_PATH = vim.fs.joinpath(STATE_DIR, "worker.lua")

-- 在独立的 headless Neovim 中执行 Vim 构建命令：
-- 主进程不会执行可能包含 :wait()/:pwait() 的构建，避免阻塞界面。
local WORKER_SOURCE = [[
    -- arg[1] 为插件目录，arg[2] 为构建命令（已去掉开头的冒号），其余参数从 arg[3] 开始
    local path, cmd = arg[1], arg[2]
    local args, rtp, mode = {}, {}, "args"
    for i = 3, #arg do
        local v = arg[i]
        if v == "--rtp" then
            mode = "rtp"
        elseif mode == "rtp" then
            rtp[#rtp + 1] = v
        elseif v ~= "--" then
            args[#args + 1] = v
        end
    end
    for i = #rtp, 1, -1 do
        vim.opt.rtp:prepend(rtp[i])
    end
    vim.opt.rtp:prepend(path)
    local ok, err
    if #args == 0 then
        -- 字符串形式：cmd 是完整命令字符串
        ok, err = pcall(vim.cmd, cmd)
    else
        -- table 形式：cmd 是命令名，args 逐个作为参数，保留含空格的元素
        ok, err = pcall(vim.api.nvim_cmd, { cmd = cmd, args = args }, {})
    end
    if not ok then
        io.stderr:write(tostring(err) .. "\n")
        vim.cmd.cquit(1)
    end
]]

-- ── vim.pack 查询 ─────────────────────────────────────────────

local function get_pack(name)
    local ok, res = pcall(vim.pack.get, { name }, { info = false })
    if ok and type(res) == "table" and res[1] then
        return res[1]
    end
end

-- 一次性获取 path 与 rev，避免重复调用 vim.pack.get
local function get_info(name)
    local data = get_pack(name)
    if not data then
        return nil, nil
    end
    return data.path, data.rev
end

local function get_path(name)
    return (get_info(name))
end

local function get_rev(name)
    local _, rev = get_info(name)
    return rev
end

-- ── 构建标记 ──────────────────────────────────────────────────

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
function B.ensure_build_status(name)
    if M.build_status[name] then
        return M.build_status[name]
    end
    if not M.builds[name] then
        return nil
    end

    local path, rev = get_info(name)
    if not path then
        return nil
    end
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

-- ── 队列与调度 ────────────────────────────────────────────────

local build_queue, build_queued = {}, {}
local flush_scheduled = false
local flush_builds -- 前向声明，供调度和完成回调使用
local manual_builds = {} -- 手动 :PackBuild 触发的构建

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

function B.enqueue_build(name)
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
    if M.build_running == name then
        M.build_running = nil
    end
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
function B.request_build(name, root)
    if not M.builds[name] then
        return true
    end

    local status = B.ensure_build_status(name)
    if status == "done" then
        return true
    end
    if status == "failed" then
        return false
    end

    if status == nil then
        B.enqueue_build(name)
    end
    -- 记录根插件：依赖构建完成后继续加载最初请求的插件
    local waiters = M.build_waiters[name]
    if not waiters then
        waiters = {}
        M.build_waiters[name] = waiters
    end
    local root_name = root or name
    for _, w in ipairs(waiters) do
        if w == root_name then
            return false
        end
    end
    waiters[#waiters + 1] = root_name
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
                dn = S.plugin_name({ src = src })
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
        if manual_builds[name] then
            manual_builds[name] = nil
            notify.info("build", "构建 " .. name .. " 完成")
        end

        local roots = M.build_waiters[name]
        M.build_waiters[name] = nil
        if roots then
            vim.schedule(function()
                if M.build_status[name] ~= "done" then
                    return
                end
                for _, root in ipairs(roots) do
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
        local roots = M.build_waiters[name]
        M.build_waiters[name] = nil
        notify.error("build", "构建 " .. name .. " 失败:\n" .. tostring(err))
        if roots then
            for _, root in ipairs(roots) do
                if root ~= name then
                    notify.warn(
                        "build",
                        "插件 "
                            .. root
                            .. " 因依赖 "
                            .. name
                            .. " 构建失败而未加载，可执行 :PackBuild "
                            .. name
                            .. " 重试"
                    )
                end
            end
        end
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
    if manual_builds[name] then
        notify.info("build", "开始后台构建 " .. name)
    end

    local is_table = type(build_cmd) == "table"
    local first = is_table and build_cmd[1] or build_cmd
    local is_vim_cmd = type(first) == "string" and first:sub(1, 1) == ":"

    if is_vim_cmd then
        if read_stamp(WORKER_PATH) ~= WORKER_SOURCE then
            write_stamp(WORKER_PATH, WORKER_SOURCE)
        end

        local paths = collect_build_paths(name)
        local argv = { vim.v.progpath, "--headless", "--clean", "-l", WORKER_PATH, path }
        if is_table then
            -- 首项是带冒号的命令头，后续元素作为独立参数，边界不丢失
            argv[#argv + 1] = build_cmd[1]:sub(2)
            argv[#argv + 1] = "--"
            for i = 2, #build_cmd do
                argv[#argv + 1] = build_cmd[i]
            end
        else
            argv[#argv + 1] = build_cmd:sub(2)
        end
        argv[#argv + 1] = "--rtp"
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

-- ── PackChanged 监听器 ───────────────────────────────────────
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
            B.enqueue_build(name)
        elseif data.kind == "delete" then
            cancel_build(name)
            local done, failed = stamp_paths(name)
            os.remove(done)
            os.remove(failed)
            M.build_status[name] = nil
            M.build_errors[name] = nil
            M.build_waiters[name] = nil
            M.builds[name] = nil
            M.specs[name] = nil
            -- 触发器记录一并清理；augroup 随插件删除不再触发，不做额外清理
            M.triggers[name] = nil
        end
    end,
})

-- ── :PackBuild {name}：清理失败标记并在后台重新构建 ──────────
pcall(vim.api.nvim_del_user_command, "PackBuild")
vim.api.nvim_create_user_command("PackBuild", function(opts)
    local name = opts.args
    if not M.builds[name] then
        notify.warn("build", "插件 " .. name .. " 没有构建步骤")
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
    M.build_waiters[name] = { name }
    manual_builds[name] = true
    B.enqueue_build(name)
end, {
    nargs = 1,
    complete = function()
        local names = vim.tbl_keys(M.builds)
        table.sort(names)
        return names
    end,
    desc = "Rebuild a plugin in the background",
})

return B

