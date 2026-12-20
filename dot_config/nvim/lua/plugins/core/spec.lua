-- 插件规格解析：全是纯函数，不碰状态，方便单独测试。
local M = {}

-- URL 解析辅助函数
function M.resolve_src(src)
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
function M.plugin_name(spec)
    if spec.name then
        return spec.name
    end
    local src = spec.src or ""
    if src == "" then
        return nil
    end
    local name = src:match("([^/]+)$") or src
    return name:gsub("%.git$", "")
end

-- 规范化 spec：把 spec[1] 的 src 提到 spec.src，并计算 name
function M.normalize_spec(spec)
    if type(spec[1]) == "string" and not spec.src then
        spec.src = spec[1]
        spec[1] = nil
    end
    spec.name = spec.name or M.plugin_name(spec)
    return spec
end

-- 判断是否懒加载
-- 懒加载由触发器决定：有 event/ft/cmd/keys 即懒加载；lazy=false 可强制立即加载
function M.is_lazy(spec)
    if spec.lazy == false then
        return false
    end
    return spec.event ~= nil or spec.ft ~= nil or spec.cmd ~= nil or spec.keys ~= nil
end

-- 把 deps 规范成数组（string / 单 spec 表 / 数组 三种形态）
function M.normalize_deps(spec)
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

-- 依赖解析：返回 name, src, spec
function M.resolve_dep(dep, specs)
    specs = specs or {}
    if type(dep) == "string" then
        local name = M.plugin_name({ src = dep })
        return name, dep, specs[name]
    end
    if type(dep) == "table" then
        local src = dep.src or dep[1]
        local name = dep.name or (type(src) == "string" and M.plugin_name({ src = src })) or nil
        return name, src, specs[name] or dep
    end
    return nil
end

-- 递归收集规格及其依赖，用于启动时一次性注册
function M.collect_specs(specs)
    local list, seen = {}, {}
    local spec_by_name = {}
    for _, spec in ipairs(specs) do
        spec_by_name[spec.name or M.plugin_name(spec)] = spec
    end

    local queue = {}
    for _, spec in ipairs(specs) do
        table.insert(queue, spec)
    end

    local function enqueue_dep(dep)
        if type(dep) == "string" then
            local n = M.plugin_name({ src = dep })
            table.insert(queue, spec_by_name[n] or { src = dep, name = n })
        elseif type(dep) == "table" then
            local src = dep.src or dep[1]
            if src then
                local n = dep.name or M.plugin_name({ src = src })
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
            local n = spec.name or M.plugin_name(spec)
            if not seen[n] then
                seen[n] = true
                local entry = { src = M.resolve_src(src), name = n }
                if spec.version then
                    entry.version = spec.version
                end
                table.insert(list, entry)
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

return M

