-- 清理未注册插件：只保留清单顶层条目及其递归依赖。
local S = require("plugins.core.spec")

local M = {}

-- 允许保留的插件名集合（包含清单中禁用但未删除的条目及其依赖）
local function allowed_names(specs)
    local allowed = {}
    for _, spec in ipairs(S.collect_specs(specs)) do
        allowed[spec.name] = true
    end
    return allowed
end

-- 返回需要删除的插件名，按名称排序，方便稳定地通知和测试
function M.orphan_names(specs, plugins)
    local allowed = allowed_names(specs)
    local orphans = {}
    for _, plugin in ipairs(plugins) do
        local name = plugin.spec and plugin.spec.name
        if name and not allowed[name] then
            orphans[#orphans + 1] = name
        end
    end
    table.sort(orphans)
    return orphans
end

-- 在 vim.pack.add 之后调用：此时锁文件已经加载，插件也尚未被当前会话加载。
function M.cleanup(specs)
    local ok, plugins = pcall(vim.pack.get, nil, { info = false })
    if not ok then
        vim.notify("[nvim] 检查未注册插件失败: " .. tostring(plugins), vim.log.levels.ERROR)
        return
    end

    local orphans = M.orphan_names(specs, plugins)
    if #orphans == 0 then
        return
    end

    -- 启动期这些插件还没有加载；force 保证即使管理器被重复加载也能删除
    local del_ok, err = pcall(vim.pack.del, orphans, { force = true })
    if not del_ok then
        vim.notify("[nvim] 清理未注册插件失败: " .. tostring(err), vim.log.levels.ERROR)
    end
end

return M
