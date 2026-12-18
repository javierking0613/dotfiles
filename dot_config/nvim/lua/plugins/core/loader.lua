-- 加载流程：packadd -> 执行插件配置 -> 标记 loaded。
-- M.load / M.add / M.load_config 在 require 时挂到共享状态表上。
local M = require("plugins.core.state")
local S = require("plugins.core.spec")
local B = require("plugins.core.build")
local L = require("plugins.core.lazy")
local notify = require("config.notify")

-- 加载插件自定义配置，返回是否成功
-- 失败时不抛出，仅通知并返回 false，避免阻断后续插件加载
function M.load_config(name)
    local spec = M.specs[name] or {}
    local ok, mod = pcall(require, "plugins." .. name)

    -- 存在配置文件
    local has_conf = #vim.api.nvim_get_runtime_file("lua/plugins/" .. name .. ".lua", false) > 0
    if has_conf then
        if not ok then
            notify.error("plugins", "加载插件 " .. name .. " 的配置失败", mod)
            return false
        end
        local conf_ok, conf_err = true, nil
        if type(mod) == "function" then
            conf_ok, conf_err = pcall(mod, name)
        elseif type(mod) == "table" then
            if type(mod.setup) == "function" then
                conf_ok, conf_err = pcall(mod.setup, type(mod.opts) == "table" and mod.opts or nil)
            elseif type(mod.config) == "function" then
                conf_ok, conf_err = pcall(mod.config, name, mod.opts or {})
            end
        end
        if not conf_ok then
            notify.error("plugins", "执行插件 " .. name .. " 的配置失败", conf_err)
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
        notify.error("plugins", "require 插件模块 " .. name .. " 失败", last_err)
        return false
    end
    if type(mod.setup) == "function" then
        local s_ok, s_err = pcall(mod.setup, type(mod.opts) == "table" and mod.opts or nil)
        if not s_ok then
            notify.error("plugins", "执行 " .. name .. ".setup 失败", s_err)
            return false
        end
    end
    return true
end

-- 隐式依赖登记：只写 M.specs / M.builds，不建触发器、不加载
local function register_implicit(name, dep)
    local src = type(dep) == "string" and dep or (dep.src or dep[1])
    local spec = type(dep) == "table" and dep or { src = src }
    spec.src, spec.name = src, name
    S.normalize_deps(spec)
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
        if not B.request_build(name, opts.root or name) then
            return false
        end
    end

    L.cleanup_triggers(name)

    local ok, err = pcall(vim.cmd.packadd, name)
    if not ok then
        notify.error("plugins", "packadd " .. name .. " 失败", err)
        return false
    end

    local config_ok = M.load_config(name)

    -- 插件配置可能覆盖同名按键，重新注册分发映射以保持 keymap.lua 的优先级；
    -- 配置失败时也保留分发映射，便于下次按键重试。
    if M.triggers[name] and M.triggers[name].keys then
        L.apply_key_triggers(name)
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
        S.normalize_deps(spec)
        for _, dep in ipairs(spec.deps or {}) do
            local dn, dsrc = S.resolve_dep(dep, M.specs)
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
                    notify.warn("plugins", "跳过 " .. name .. ": 依赖 " .. n .. " 加载失败")
                end
                return false
            end
        end
    end
    return true
end

-- 注册单个插件规格
function M.add(spec)
    if type(spec[1]) == "string" and not spec.src then
        spec.src = spec[1]
        spec[1] = nil
    end

    local name = S.plugin_name(spec)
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
    if S.is_lazy(spec) then
        L.setup_lazy(name, spec)
    else
        if spec.lazy == true and spec.event == nil and spec.ft == nil and spec.cmd == nil and spec.keys == nil then
            notify.warn("plugins", "插件 " .. name .. " 声明了 lazy=true 但无触发器，改为立即加载")
        end
        M.load(name)
        -- lazy=false 且声明了 keys：插件已立即加载，但仍需注册分发映射
        if spec.keys then
            L.setup_lazy(name, { keys = spec.keys })
        end
    end
end

