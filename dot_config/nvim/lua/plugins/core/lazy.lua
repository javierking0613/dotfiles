-- 懒加载触发器：event / ft / cmd / keys 四种。
-- keys 描述符由 config/keymap.lua 的 M.lazy_keys 提供，这里只负责注册与清理。
local M = require("plugins.core.state")
local notify = require("config.functions")

local L = {}

local lazy_keys_cache -- nil=未加载, false=加载失败, table=成功

local function get_lazy_keys(name)
    if lazy_keys_cache == nil then
        local ok, keymap = pcall(require, "config.keymap")
        lazy_keys_cache = ok and type(keymap) == "table" and keymap.lazy_keys or false
    end
    if lazy_keys_cache then
        return lazy_keys_cache[name]
    end
end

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
function L.apply_key_triggers(name)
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
                if M.loaded[name] or M.load(name) then
                    key.action()
                end
            end, opts)
        end
    end
end

-- 注册懒加载触发器并记录到 M.triggers
function L.setup_lazy(name, spec)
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
            keys = get_lazy_keys(name)
        end
        if type(keys) == "table" then
            local valid = {}
            for _, key in ipairs(keys) do
                if is_valid_key(key) then
                    valid[#valid + 1] = key
                else
                    notify.warn(
                        "plugins",
                        "忽略插件 "
                            .. name
                            .. " 的无效键位触发器: 仅支持 n/x/o 模式的普通函数映射"
                    )
                end
            end
            if #valid > 0 then
                info.keys = valid
                L.apply_key_triggers(name)
            end
        else
            notify.warn("plugins", "插件 " .. name .. " 的 keys 触发器无可用配置")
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
                    -- 加载失败或等待构建：触发器已由 M.load 统一重建，之后可以重试
                    return
                end

                local ok, err = pcall(vim.api.nvim_cmd, {
                    cmd = cmd,
                    args = args.fargs,
                    bang = args.bang,
                    range = args.range > 0 and { args.line1, args.line2 } or nil,
                }, {})
                if not ok then
                    notify.error("plugins", "执行命令 " .. cmd .. " 失败", err)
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

-- 加载失败后重建触发器，让之后的触发可以再次尝试加载：
-- event/ft 的一次性自动命令在触发时已被消费，cmd 占位命令在重放前已被删除；
-- keys 分发映射本就保留，重新注册只是覆盖同名映射。
function L.restore_triggers(name)
    local spec = M.specs[name]
    -- 只处理已登记、未禁用、未加载且带触发器的插件
    if not spec or M.disabled[name] or M.loaded[name] then
        return
    end
    if spec.event == nil and spec.ft == nil and spec.cmd == nil and spec.keys == nil then
        return
    end
    L.setup_lazy(name, spec)
end

-- 懒加载触发器清理；keys 分发映射需要保留，以便失败后重试
function L.cleanup_triggers(name)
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

return L

