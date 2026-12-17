-- 插件管理器入口
-- 实现细节在 lua/plugins/core/，日常增删插件只改 lua/plugins/core/list.lua。
local M = require("plugins.core.state")
local S = require("plugins.core.spec")
local B = require("plugins.core.build")
local C = require("plugins.core.cleanup")

-- loader 在 require 时把 M.load / M.add / M.load_config 挂到共享状态表上
require("plugins.core.loader")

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
        spec.name = S.plugin_name(spec)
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
    vim.pack.add(S.collect_specs(to_add), { load = false, confirm = false })

    -- 清理清单及其递归依赖之外的已安装插件，避免删除条目后残留
    C.cleanup(specs)

    -- 逐个注册规格（此处只登记触发器/加载非懒加载插件，不再触发安装）
    for _, spec in ipairs(specs) do
        M.add(spec)
    end

    -- 后台补齐尚未构建的插件：即使插件是懒加载，也在启动后提前构建
    for name in pairs(M.builds) do
        if not M.build_status[name] then
            local status = B.ensure_build_status(name)
            if status == nil then
                B.enqueue_build(name)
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
        local status = B.ensure_build_status(n) or "未开始"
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

-- 启动：读清单并注册（require('plugins') 时立即执行，和原来的行为一致）
M.setup(require("plugins.core.list"))

return M
