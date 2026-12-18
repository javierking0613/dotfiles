-- 插件管理器的共享状态：只放数据，不放逻辑。
-- build / lazy / loader 都 require 这一个表，彼此之间不互相 require，避免循环依赖。
-- 函数槽在各自模块加载时填充（迟绑定）：
--   M.load / M.load_config / M.add -> core/loader.lua
local M = {
    specs = {}, -- 已注册的插件规格表 { [name] = spec }
    loaded = {}, -- 已加载的插件标记   { [name] = true }
    disabled = {}, -- 禁用插件名单       { [name] = true }
    triggers = {}, -- 懒加载触发器       { [name] = { augroup, cmds, keys } }
    builds = {}, -- 构建命令表         { [name] = build }
    build_status = {}, -- 构建状态         { [name] = "pending"|"building"|"done"|"failed" }
    build_errors = {}, -- 最近一次构建错误   { [name] = string }
    build_waiters = {}, -- 构建完成后加载的插件 { [name] = { root_name, ... } }
    build_jobs = {}, -- 运行中的构建任务     { [name] = SystemObj }
    build_gen = {}, -- 构建代次，用于丢弃过期结果 { [name] = integer }
    build_running = nil, -- 当前正在构建的插件名
}

return M

