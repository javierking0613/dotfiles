local M = {}

-- OpenCode 读取磁盘文件，提问前先保存当前缓冲区
function M.save()
    if vim.bo.modified and vim.bo.buftype == "" and vim.api.nvim_buf_get_name(0) ~= "" then
        vim.cmd.update()
    end
end

-- ─────────────────────────────────────────────
-- TOML v1.0 解析器（供 rustfmt_edition 读取 rustfmt.toml 与 Cargo.toml）
-- 完整覆盖表头、数组表、点号键、基础/字面量/多行字符串、内联表、数组、布尔与注释；
-- 语法非法时返回 nil，用于触发"交给 rustfmt 报原始配置错误"的语义。
-- ─────────────────────────────────────────────
local function utf8_char(cp)
    if cp < 0 or cp > 0x10FFFF or (cp >= 0xD800 and cp <= 0xDFFF) then
        return nil
    end
    if cp <= 0x7F then
        return string.char(cp)
    elseif cp <= 0x7FF then
        return string.char(0xC0 + math.floor(cp / 0x40), 0x80 + (cp % 0x40))
    elseif cp <= 0xFFFF then
        return string.char(0xE0 + math.floor(cp / 0x1000), 0x80 + (math.floor(cp / 0x40) % 0x40), 0x80 + (cp % 0x40))
    else
        return string.char(
            0xF0 + math.floor(cp / 0x40000),
            0x80 + (math.floor(cp / 0x1000) % 0x40),
            0x80 + (math.floor(cp / 0x40) % 0x40),
            0x80 + (cp % 0x40)
        )
    end
end

local BASIC_ESCAPES = {
    b = "\b",
    t = "\t",
    n = "\n",
    f = "\f",
    r = "\r",
    ['"'] = '"',
    ["\\"] = "\\",
}

local function parse_toml(src)
    if type(src) ~= "string" then
        return nil
    end
    -- 剥离 UTF-8 BOM，统一换行为 \n；裸 \r 在 TOML 中非法
    if src:sub(1, 3) == "\xEF\xBB\xBF" then
        src = src:sub(4)
    end
    src = src:gsub("\r\n", "\n")
    if src:find("\r", 1, true) then
        return nil
    end

    local len = #src
    local pos = 1
    local meta = {} -- table -> { kind, closed, header, from_dotted }

    local function new_table(tag)
        local t = {}
        meta[t] = tag or {}
        return t
    end

    local function skip_ws()
        while pos <= len do
            local b = src:byte(pos)
            if b == 32 or b == 9 then
                pos = pos + 1
            else
                break
            end
        end
    end

    local function skip_ws_and_comments()
        while pos <= len do
            local b = src:byte(pos)
            if b == 32 or b == 9 or b == 10 then
                pos = pos + 1
            elseif b == 35 then -- #
                while pos <= len and src:byte(pos) ~= 10 do
                    local cb = src:byte(pos)
                    if (cb < 32 and cb ~= 9) or cb == 127 then
                        return false
                    end
                    pos = pos + 1
                end
            else
                break
            end
        end
        return true
    end

    local function skip_to_eol()
        skip_ws()
        if pos <= len and src:byte(pos) == 35 then
            while pos <= len and src:byte(pos) ~= 10 do
                local cb = src:byte(pos)
                if (cb < 32 and cb ~= 9) or cb == 127 then
                    return false
                end
                pos = pos + 1
            end
        end
        if pos > len then
            return true
        end
        if src:byte(pos) == 10 then
            pos = pos + 1
            return true
        end
        return false
    end

    local function decode_escape()
        local esc = src:sub(pos, pos)
        pos = pos + 1
        local simple = BASIC_ESCAPES[esc]
        if simple then
            return simple
        end
        if esc == "u" or esc == "U" then
            local n = (esc == "u") and 4 or 8
            local hex = src:sub(pos, pos + n - 1)
            if #hex ~= n or not hex:match("^%x+$") then
                return nil
            end
            pos = pos + n
            return utf8_char(tonumber(hex, 16))
        end
        return nil
    end

    local function parse_basic_string(multiline)
        local out = {}
        if multiline and src:byte(pos) == 10 then
            pos = pos + 1
        end
        while pos <= len do
            if multiline and src:sub(pos, pos + 2) == '"""' then
                local q = 0
                while src:byte(pos + q) == 34 and q < 5 do
                    q = q + 1
                end
                if q > 3 then
                    out[#out + 1] = string.rep('"', q - 3)
                end
                pos = pos + q
                return table.concat(out)
            elseif not multiline and src:byte(pos) == 34 then
                pos = pos + 1
                return table.concat(out)
            end

            local b = src:byte(pos)
            if b == 92 then -- \
                pos = pos + 1
                if multiline then
                    -- 行尾反斜杠折叠后续空白与换行
                    local look = pos
                    while look <= len and (src:byte(look) == 32 or src:byte(look) == 9) do
                        look = look + 1
                    end
                    if look <= len and src:byte(look) == 10 then
                        pos = look + 1
                        while pos <= len do
                            local wb = src:byte(pos)
                            if wb == 32 or wb == 9 or wb == 10 then
                                pos = pos + 1
                            else
                                break
                            end
                        end
                    else
                        local ch = decode_escape()
                        if not ch then
                            return nil
                        end
                        out[#out + 1] = ch
                    end
                else
                    local ch = decode_escape()
                    if not ch then
                        return nil
                    end
                    out[#out + 1] = ch
                end
            elseif b == 10 then
                if not multiline then
                    return nil
                end
                out[#out + 1] = "\n"
                pos = pos + 1
            elseif (b < 32 and b ~= 9) or b == 127 then
                return nil
            else
                out[#out + 1] = src:sub(pos, pos)
                pos = pos + 1
            end
        end
        return nil
    end

    local function parse_literal_string(multiline)
        if multiline and src:byte(pos) == 10 then
            pos = pos + 1
        end
        local start = pos
        while pos <= len do
            if multiline and src:sub(pos, pos + 2) == "'''" then
                local q = 0
                while src:byte(pos + q) == 39 and q < 5 do
                    q = q + 1
                end
                local body = src:sub(start, pos - 1) .. string.rep("'", q - 3)
                pos = pos + q
                return body
            elseif not multiline and src:byte(pos) == 39 then
                local body = src:sub(start, pos - 1)
                pos = pos + 1
                return body
            end
            local b = src:byte(pos)
            if b == 10 and not multiline then
                return nil
            elseif (b < 32 and b ~= 9 and b ~= 10) or b == 127 then
                return nil
            end
            pos = pos + 1
        end
        return nil
    end

    local function parse_key_segment()
        skip_ws()
        if pos > len then
            return nil
        end
        local b = src:byte(pos)
        if b == 34 then
            if src:sub(pos, pos + 2) == '"""' then
                return nil -- 键不能使用多行字符串
            end
            pos = pos + 1
            return parse_basic_string(false)
        elseif b == 39 then
            if src:sub(pos, pos + 2) == "'''" then
                return nil
            end
            pos = pos + 1
            return parse_literal_string(false)
        else
            local s, e = src:find("^[A-Za-z0-9_%-]+", pos)
            if not s then
                return nil
            end
            pos = e + 1
            return src:sub(s, e)
        end
    end

    local function parse_key()
        local first = parse_key_segment()
        if first == nil then
            return nil
        end
        local parts = { first }
        while true do
            skip_ws()
            if pos <= len and src:byte(pos) == 46 then -- .
                pos = pos + 1
                local seg = parse_key_segment()
                if seg == nil then
                    return nil
                end
                parts[#parts + 1] = seg
            else
                break
            end
        end
        return parts
    end

    local parse_value

    local function descend_dotted(tbl, parts)
        local cur = tbl
        for i = 1, #parts - 1 do
            local k = parts[i]
            local nxt = cur[k]
            if nxt == nil then
                nxt = new_table({ from_dotted = true })
                cur[k] = nxt
            elseif type(nxt) == "table" then
                local m = meta[nxt]
                if not m or m.kind == "array" or m.closed or m.header then
                    return nil
                end
                m.from_dotted = true
            else
                return nil
            end
            cur = nxt
        end
        local leaf = parts[#parts]
        if cur[leaf] ~= nil then
            return nil
        end
        return cur, leaf
    end

    local function assign_key(tbl, parts, val)
        local target, leaf = descend_dotted(tbl, parts)
        if not target then
            return false
        end
        target[leaf] = val
        return true
    end

    local function parse_array()
        local arr = new_table({ kind = "array" })
        while true do
            if not skip_ws_and_comments() then
                return nil
            end
            if pos > len then
                return nil
            end
            if src:byte(pos) == 93 then -- ]
                pos = pos + 1
                return arr
            end
            local v, ok = parse_value()
            if not ok then
                return nil
            end
            arr[#arr + 1] = v
            if not skip_ws_and_comments() then
                return nil
            end
            local b = src:byte(pos)
            if b == 44 then -- ,
                pos = pos + 1
            elseif b == 93 then
                pos = pos + 1
                return arr
            else
                return nil
            end
        end
    end

    local function parse_inline_table()
        local tbl = new_table({ closed = true })
        skip_ws()
        if pos <= len and src:byte(pos) == 125 then -- }
            pos = pos + 1
            return tbl
        end
        while true do
            skip_ws()
            local parts = parse_key()
            if not parts then
                return nil
            end
            skip_ws()
            if pos > len or src:byte(pos) ~= 61 then -- =
                return nil
            end
            pos = pos + 1
            skip_ws()
            local v, ok = parse_value()
            if not ok then
                return nil
            end
            if not assign_key(tbl, parts, v) then
                return nil
            end
            skip_ws()
            if pos > len then
                return nil
            end
            local b = src:byte(pos)
            if b == 125 then -- }
                pos = pos + 1
                -- 内联表及其子表关闭，后续不可再扩展
                for k, sub in pairs(tbl) do
                    if type(sub) == "table" and meta[sub] then
                        meta[sub].closed = true
                    end
                    _ = k
                end
                return tbl
            elseif b == 44 then -- ,（TOML v1.0 不允许内联表尾逗号和换行）
                pos = pos + 1
            else
                return nil
            end
        end
    end

    local function validate_underscore_digits(s, hex_mode)
        if s == "" or s:sub(1, 1) == "_" or s:sub(-1) == "_" or s:find("__", 1, true) then
            return false
        end
        local pat = hex_mode and "^[%x_]+$" or "^[%d_]+$"
        return s:match(pat) ~= nil
    end

    local function parse_scalar(raw)
        if raw == "true" then
            return true, true
        elseif raw == "false" then
            return false, true
        end

        -- 带进制前缀的整数
        local sign, rest = raw:match("^([%+%-]?)(.+)$")
        if sign == "" and rest:match("^0[xob]") then
            local prefix = rest:sub(1, 2)
            local body = rest:sub(3)
            local ok_digits = false
            local base = 10
            if prefix == "0x" then
                ok_digits = validate_underscore_digits(body, true)
                base = 16
            elseif prefix == "0o" then
                ok_digits = validate_underscore_digits(body, false) and not body:find("[89]")
                base = 8
            elseif prefix == "0b" then
                ok_digits = validate_underscore_digits(body, false) and not body:find("[2-9]")
                base = 2
            end
            if not ok_digits then
                return nil, false
            end
            local n = tonumber(body:gsub("_", ""), base)
            if not n then
                return nil, false
            end
            return n, true
        end

        -- 特殊浮点
        if rest == "inf" or rest == "nan" then
            return (rest == "nan") and (0 / 0) or ((sign == "-") and -math.huge or math.huge), true
        end

        -- 十进制整数（禁止前导零）
        if not rest:find("[%.eE]") and not rest:find("[:%-T]") then
            if #rest > 1 and rest:sub(1, 1) == "0" then
                return nil, false
            end
            if not validate_underscore_digits(rest, false) then
                return nil, false
            end
            local n = tonumber((sign .. rest):gsub("_", ""), 10)
            if not n then
                return nil, false
            end
            return n, true
        end

        -- 浮点
        if rest:find("^[%d_]+%.[%d_]+") or rest:find("^[%d_]+[eE]") then
            local main, exp = rest:match("^([^eE]+)[eE]([%+%-]?.*)$")
            if not main then
                main = rest
            else
                local exp_digits = exp:gsub("^[%+%-]", "")
                if not validate_underscore_digits(exp_digits, false) then
                    return nil, false
                end
            end
            local int_p, frac_p = main:match("^([^%.]+)%.(.+)$")
            if int_p then
                if
                    (#int_p > 1 and int_p:sub(1, 1) == "0")
                    or not validate_underscore_digits(int_p, false)
                    or not validate_underscore_digits(frac_p, false)
                then
                    return nil, false
                end
            else
                if (#main > 1 and main:sub(1, 1) == "0") or not validate_underscore_digits(main, false) then
                    return nil, false
                end
            end
            local n = tonumber(raw:gsub("_", ""))
            if not n then
                return nil, false
            end
            return n, true
        end

        -- 日期 / 时间字面量（基本合法性校验后以原字符串保留）
        if raw:match("^%d%d%d%d%-%d%d%-%d%d") or raw:match("^%d%d:%d%d:%d%d") then
            if
                raw:match("^%d%d%d%d%-%d%d%-%d%d$")
                or raw:match("^%d%d:%d%d:%d%d%.?%d*$")
                or raw:match("^%d%d%d%d%-%d%d%-%d%d[Tt ]%d%d:%d%d:%d%d%.?%d*[Zz]?$")
                or raw:match("^%d%d%d%d%-%d%d%-%d%d[Tt ]%d%d:%d%d:%d%d%.?%d*[%+%-]%d%d:%d%d$")
            then
                return raw, true
            end
        end

        return nil, false
    end

    parse_value = function()
        skip_ws()
        if pos > len then
            return nil, false
        end
        local b = src:byte(pos)
        if b == 34 then -- "
            if src:sub(pos, pos + 2) == '"""' then
                pos = pos + 3
                local s = parse_basic_string(true)
                return s, s ~= nil
            end
            pos = pos + 1
            local s = parse_basic_string(false)
            return s, s ~= nil
        elseif b == 39 then -- '
            if src:sub(pos, pos + 2) == "'''" then
                pos = pos + 3
                local s = parse_literal_string(true)
                return s, s ~= nil
            end
            pos = pos + 1
            local s = parse_literal_string(false)
            return s, s ~= nil
        elseif b == 91 then -- [
            pos = pos + 1
            local a = parse_array()
            return a, a ~= nil
        elseif b == 123 then -- {
            pos = pos + 1
            local t = parse_inline_table()
            return t, t ~= nil
        else
            -- 裸标量（可能含本地日期时间里的单个空格，例如 1979-05-27 07:32:00）
            local s, e = src:find("^[0-9A-Za-z_%+%-%.:]+", pos)
            if not s then
                return nil, false
            end
            local token = src:sub(s, e)
            pos = e + 1
            if token:match("^%d%d%d%d%-%d%d%-%d%d$") and src:sub(pos, pos) == " " then
                local ts, te = src:find("^ %d%d:%d%d:%d%d[0-9%.Zz%+%-:]*", pos)
                if ts then
                    token = token .. src:sub(ts, te)
                    pos = te + 1
                end
            end
            return parse_scalar(token)
        end
    end

    local root = new_table({})
    local current = root

    local function resolve_table_header(parts, is_array)
        local cur = root
        for i = 1, #parts - 1 do
            local k = parts[i]
            local nxt = cur[k]
            if nxt == nil then
                nxt = new_table({ implicit = true })
                cur[k] = nxt
            elseif type(nxt) == "table" then
                local m = meta[nxt]
                if not m or m.closed then
                    return nil
                end
                if m.kind == "array" then
                    if not m.aot then
                        return nil
                    end
                    nxt = nxt[#nxt]
                end
            else
                return nil
            end
            cur = nxt
        end

        local last = parts[#parts]
        local existing = cur[last]
        if is_array then
            if existing == nil then
                local arr = new_table({ kind = "array", aot = true })
                local elem = new_table({ header = true })
                arr[1] = elem
                cur[last] = arr
                return elem
            elseif type(existing) == "table" and meta[existing] and meta[existing].aot then
                local elem = new_table({ header = true })
                existing[#existing + 1] = elem
                return elem
            else
                return nil
            end
        else
            if existing == nil then
                local t = new_table({ header = true })
                cur[last] = t
                return t
            elseif type(existing) == "table" then
                local m = meta[existing]
                if not m or m.kind == "array" or m.closed or m.header or m.from_dotted then
                    return nil
                end
                m.header = true
                return existing
            else
                return nil
            end
        end
    end

    while pos <= len do
        if not skip_ws_and_comments() then
            return nil
        end
        if pos > len then
            break
        end
        if src:byte(pos) == 91 then -- [table] 或 [[array]]
            local is_array = (src:byte(pos + 1) == 91)
            pos = pos + (is_array and 2 or 1)
            local parts = parse_key()
            if not parts then
                return nil
            end
            skip_ws()
            if is_array then
                if src:sub(pos, pos + 1) ~= "]]" then
                    return nil
                end
                pos = pos + 2
            else
                if src:byte(pos) ~= 93 then
                    return nil
                end
                pos = pos + 1
            end
            if not skip_to_eol() then
                return nil
            end
            current = resolve_table_header(parts, is_array)
            if not current then
                return nil
            end
        else
            local parts = parse_key()
            if not parts then
                return nil
            end
            skip_ws()
            if pos > len or src:byte(pos) ~= 61 then
                return nil
            end
            pos = pos + 1
            local val, ok = parse_value()
            if not ok then
                return nil
            end
            if not skip_to_eol() then
                return nil
            end
            if not assign_key(current, parts, val) then
                return nil
            end
        end
    end

    return root
end

-- ─────────────────────────────────────────────
-- rustfmt edition 解析
-- 优先级：
--   1. 最近一层 .rustfmt.toml / rustfmt.toml 含顶层 edition（或语法非法）-> nil（交给 rustfmt）
--   2. 最近一层 Cargo.toml 的 [package].edition（支持 edition.workspace = true）
--   3. 兜底 "2024"
-- ─────────────────────────────────────────────
local FALLBACK_EDITION = "2024"
local RUSTFMT_CONFIG_NAMES = { ".rustfmt.toml", "rustfmt.toml" }

local function load_toml(path)
    local f = io.open(path, "rb")
    if not f then
        return nil
    end
    local raw = f:read("*a")
    f:close()
    if not raw then
        return nil
    end
    return parse_toml(raw)
end

local function is_file(path)
    local st = vim.uv.fs_stat(path)
    return st ~= nil and st.type == "file"
end

local function is_dir(path)
    local st = vim.uv.fs_stat(path)
    return st ~= nil and st.type == "directory"
end

local function join_path(dir, name)
    if dir == "/" then
        return "/" .. name
    end
    return dir .. "/" .. name
end

local function find_start_dir(input_path)
    if type(input_path) ~= "string" or input_path == "" then
        return nil
    end
    local abs = vim.fs.abspath(input_path)
    local cur = is_dir(abs) and abs or vim.fs.dirname(abs)
    while cur and not is_dir(cur) do
        local parent = vim.fs.dirname(cur)
        if not parent or parent == cur then
            return nil
        end
        cur = parent
    end
    return cur
end

local function iter_ancestors(start)
    local cur = start
    return function()
        if not cur then
            return nil
        end
        local out = cur
        local parent = vim.fs.dirname(cur)
        cur = (parent and parent ~= cur) and parent or nil
        return out
    end
end

local function valid_edition_str(value)
    if type(value) == "string" then
        local stripped = vim.trim(value)
        if stripped ~= "" then
            return stripped
        end
    end
    return nil
end

local function rustfmt_config_defines_edition_or_invalid(start)
    for dir in iter_ancestors(start) do
        for _, name in ipairs(RUSTFMT_CONFIG_NAMES) do
            local candidate = join_path(dir, name)
            if is_file(candidate) then
                local data = load_toml(candidate)
                if data == nil then
                    -- 配置文件语法错误时，不追加 --edition，让 rustfmt 报告原始配置错误
                    return true
                end
                return data.edition ~= nil
            end
        end
    end
    return false
end

local function extract_workspace_pkg_edition(doc)
    local ws = type(doc) == "table" and doc.workspace or nil
    if type(ws) ~= "table" then
        return nil, false
    end
    local ws_pkg = ws.package
    if type(ws_pkg) == "table" then
        return valid_edition_str(ws_pkg.edition), true
    end
    return nil, true
end

local function resolve_workspace_edition(pkg_dir, pkg_table, pkg_doc)
    local hint = pkg_table.workspace
    if type(hint) == "string" and vim.trim(hint) ~= "" then
        local ws_root = vim.fs.normalize(join_path(pkg_dir, hint))
        local ws_manifest = join_path(ws_root, "Cargo.toml")
        if not is_file(ws_manifest) then
            return nil
        end
        local ed = extract_workspace_pkg_edition(load_toml(ws_manifest))
        return ed
    end

    -- 根包自身也可以从同一份 Cargo.toml 的 [workspace.package] 继承
    local same_ed, has_ws = extract_workspace_pkg_edition(pkg_doc)
    if has_ws then
        return same_ed
    end

    local parent = vim.fs.dirname(pkg_dir)
    if not parent or parent == pkg_dir then
        return nil
    end
    for dir in iter_ancestors(parent) do
        local manifest = join_path(dir, "Cargo.toml")
        if is_file(manifest) then
            local doc = load_toml(manifest)
            if doc == nil then
                return nil
            end
            local ed, found_ws = extract_workspace_pkg_edition(doc)
            if found_ws then
                return ed
            end
        end
    end
    return nil
end

local function resolve_cargo_edition(start)
    for dir in iter_ancestors(start) do
        local manifest = join_path(dir, "Cargo.toml")
        if is_file(manifest) then
            local doc = load_toml(manifest)
            if doc == nil then
                return nil
            end
            local pkg = doc.package
            if type(pkg) ~= "table" then
                -- 例如虚拟 workspace 根清单：不把 [workspace.package].edition 当作根散落文件的 edition
                return nil
            end
            local edition = pkg.edition
            local direct = valid_edition_str(edition)
            if direct ~= nil then
                return direct
            end
            if type(edition) == "table" and edition.workspace == true then
                return resolve_workspace_edition(dir, pkg, doc)
            end
            return nil
        end
    end
    return nil
end

-- 返回传给 rustfmt `--edition` 的字符串；返回 nil 表示不传该参数（由 rustfmt 自行读取配置）
function M.rustfmt_edition(path)
    local ok, start = pcall(find_start_dir, path)
    if not ok or start == nil then
        return FALLBACK_EDITION
    end
    local ok_ed, result = pcall(function()
        if rustfmt_config_defines_edition_or_invalid(start) then
            return nil
        end
        return resolve_cargo_edition(start) or FALLBACK_EDITION
    end)
    if not ok_ed then
        return FALLBACK_EDITION
    end
    return result
end

M._find_rustfmt_start_dir = find_start_dir

return M
