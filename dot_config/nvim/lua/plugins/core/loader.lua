-- 加载流程：packadd -> 执行插件配置 -> 标记 loaded。
-- M.load / M.add / M.load_config 在 require 时挂到共享状态表上。
local M = require("plugins.core.state")
local S = require("plugins.core.spec")
local B = require("plugins.core.build")
local L = require("plugins.core.lazy")
local notify = require("config.functions")

local config_exists = {}

local function has_config(name)
    local cached = config_exists[name]
    if cached ~= nil then
        return cached
    end
    local exists = #vim.api.nvim_get_runtime_file("lua/plugins/" .. name .. ".lua", false) > 0
    config_exists[name] = exists
    return exists
end

-- LuaJIT 在模块加载器抛错后，会在 package.loaded 中留下“正在加载”的哨兵，
-- 之后对同一模块的 require 只会报 "loop or previous error loading module"。
-- 清掉它，之后的触发才会重新执行模块代码，重试才有意义。
local function clear_failed_module(modname)
    package.loaded[modname] = nil
end

-- 插件目录是否已在 runtimepath 中；vim.pack.get 找不到插件（未安装）时返回 false
local function on_runtimepath(name)
    local ok, plugins = pcall(vim.pack.get, { name }, { info = false })
    local info = ok and type(plugins) == "table" and plugins[1] or nil
    return info ~= nil and info.path ~= nil and vim.tbl_contains(vim.split(vim.o.runtimepath, ","), info.path)
end

-- 加载插件自定义配置，返回是否成功
-- 失败时不抛出，仅通知并返回 false，避免阻断后续插件加载
function M.load_config(name)
    local spec = M.specs[name] or {}
    if has_config(name) then
        local config_mod = "plugins." .. name
        local ok, mod = pcall(require, config_mod)
        if not ok then
            clear_failed_module(config_mod)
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

    local plugin_ok, mod, last_err = false, nil, nil
    for _, cand in ipairs(candidates) do
        local req_ok, m = pcall(require, cand)
        if req_ok then
            plugin_ok, mod = true, m
            break
        end
        clear_failed_module(cand)
        last_err = last_err or m
    end
    if not plugin_ok then
        notify.error("plugins", "require 插件模块 " .. name .. " 失败", last_err)
        return false
    end
    if type(mod) ~= "table" then
        return true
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
    -- 0.13 的 :packadd 对不存在的插件不报错，这里确认插件目录确实进入了 runtimepath
    if not on_runtimepath(name) then
        notify.error("plugins", "加载插件 " .. name .. " 失败", "插件未安装或未加入 runtimepath")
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
    local function visit(n, parent)
        if M.loaded[n] then
            return
        end
        if M.disabled[n] then
            if parent then
                notify.warn("plugins", "插件 " .. parent .. " 依赖了被禁用的插件 " .. n)
            end
        end
        if state[n] == 1 then
            notify.warn("plugins", "检测到循环依赖：" .. n)
            return
        end
        if state[n] == 2 then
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
                visit(dn, n)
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
                -- 加载失败时重建触发器，之后的触发可以再次尝试加载：
                -- 根插件的触发器在本次加载时已被消费；失败的依赖若自带触发器，也已在本轮被清理
                L.restore_triggers(n)
                if n ~= name then
                    L.restore_triggers(name)
                end
                return false
            end
        end
    end
    return true
end

-- 注册单个插件规格
function M.add(spec)
    S.normalize_spec(spec)
    local name = spec.name
    if not name then
        notify.warn("plugins", "跳过无 src/name 的插件条目")
        return
    end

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
