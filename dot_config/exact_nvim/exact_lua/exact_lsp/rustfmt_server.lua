-- 进程内 LSP 格式化服务：专门响应 Rust 的 textDocument/formatting，
-- 由 vim.lsp.config / vim.lsp.enable 管理，经 vim.lsp.buf.format 统一调用。
local notify = require("config.notify")
local functions = require("config.functions")
local protocol = vim.lsp.protocol

local M = {}

local function rpc_error(code, message)
    return {
        code = code,
        message = message or protocol.ErrorCodes[code] or "Unknown error",
    }
end

local function find_loaded_buf(uri, path)
    if type(uri) == "string" and uri:find("^file://") then
        local b = vim.uri_to_bufnr(uri)
        if vim.api.nvim_buf_is_valid(b) and vim.api.nvim_buf_is_loaded(b) then
            return b
        end
    end
    if path and path ~= "" then
        local b = vim.fn.bufnr(path)
        if b ~= -1 and vim.api.nvim_buf_is_valid(b) and vim.api.nvim_buf_is_loaded(b) then
            return b
        end
    end
    return nil
end

local function format_document(params, reply, is_cancelled)
    local uri = params and params.textDocument and params.textDocument.uri
    local path = (type(uri) == "string" and uri:find("^file://")) and vim.uri_to_fname(uri) or nil
    local bufnr = find_loaded_buf(uri, path)
    if not bufnr then
        reply(nil, {})
        return nil
    end

    if path == nil or path == "" then
        path = vim.api.nvim_buf_get_name(bufnr)
    end

    local tick = vim.api.nvim_buf_get_changedtick(bufnr)
    local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
    local input = table.concat(lines, "\n") .. "\n"

    local edition = functions.rustfmt_edition(path)
    local cwd = functions._find_rustfmt_start_dir(path)

    local cmd = { "rustfmt", "--emit", "stdout", "--quiet" }
    if edition ~= nil then
        cmd[#cmd + 1] = "--edition"
        cmd[#cmd + 1] = edition
    end

    local ok, handle_or_err = pcall(vim.system, cmd, {
        cwd = cwd,
        stdin = input,
        text = true,
    }, function(res)
        vim.schedule(function()
            if is_cancelled() then
                reply(nil, {})
                return
            end
            if res.code ~= 0 then
                local msg = vim.trim(res.stderr or "")
                if msg == "" then
                    msg = "rustfmt 退出码 " .. tostring(res.code)
                end
                notify.error("lsp", "rustfmt 格式化失败", msg)
                reply(rpc_error(protocol.ErrorCodes.RequestFailed, msg), nil)
                return
            end

            -- 异步执行期间缓冲区若已关闭或被继续编辑，放弃过期结果
            if not vim.api.nvim_buf_is_valid(bufnr) or vim.api.nvim_buf_get_changedtick(bufnr) ~= tick then
                reply(nil, {})
                return
            end

            local formatted = (res.stdout or ""):gsub("\r\n", "\n")
            if formatted == input then
                reply(nil, {})
                return
            end
            -- 去掉末尾单个换行，交给 apply_text_edits 按缓冲区 eol/fixeol 处理，避免多出空行
            if formatted:sub(-1) == "\n" then
                formatted = formatted:sub(1, -2)
            end

            local last_row = math.max(#lines - 1, 0)
            local last_line = lines[last_row + 1] or ""
            local end_pos = vim.pos(bufnr, last_row, #last_line):to_lsp("utf-16")

            reply(nil, {
                {
                    range = {
                        start = { line = 0, character = 0 },
                        ["end"] = end_pos,
                    },
                    newText = formatted,
                },
            })
        end)
    end)

    if not ok then
        reply(rpc_error(protocol.ErrorCodes.InternalError, tostring(handle_or_err)), nil)
        return nil
    end
    return handle_or_err
end

function M.cmd(dispatchers)
    local closing = false
    local next_id = 0
    local inflight = {} -- request_id -> { proc, cancelled }

    local rpc = {}

    function rpc.is_closing()
        return closing
    end

    function rpc.terminate()
        if closing then
            return
        end
        closing = true
        for id, entry in pairs(inflight) do
            entry.cancelled = true
            if entry.proc then
                pcall(function()
                    entry.proc:kill(15)
                end)
            end
            inflight[id] = nil
        end
        if dispatchers and dispatchers.on_exit then
            dispatchers.on_exit(0, 0)
        end
    end

    function rpc.request(method, params, callback, notify_reply_callback)
        if closing then
            return false
        end
        next_id = next_id + 1
        local id = next_id
        local entry = { proc = nil, cancelled = false }
        inflight[id] = entry

        local function reply(err, result)
            if not inflight[id] then
                return
            end
            inflight[id] = nil
            if notify_reply_callback then
                notify_reply_callback(id)
            end
            if closing then
                return
            end
            if entry.cancelled then
                return
            end
            callback(err, result, id)
        end

        if method == "initialize" then
            vim.schedule(function()
                reply(nil, {
                    capabilities = {
                        positionEncoding = "utf-16",
                        documentFormattingProvider = true,
                    },
                    serverInfo = { name = "rustfmt" },
                })
            end)
        elseif method == "shutdown" then
            vim.schedule(function()
                reply(nil, vim.NIL)
            end)
        elseif method == "textDocument/formatting" then
            entry.proc = format_document(params, reply, function()
                return entry.cancelled or closing
            end)
        else
            vim.schedule(function()
                reply(rpc_error(protocol.ErrorCodes.MethodNotFound, "Method not found: " .. tostring(method)), nil)
            end)
        end

        return true, id
    end

    function rpc.notify(method, params)
        if closing then
            return false
        end
        if method == "exit" then
            rpc.terminate()
        elseif method == "$/cancelRequest" then
            local id = params and params.id
            local entry = id and inflight[id]
            if entry then
                entry.cancelled = true
                if entry.proc then
                    pcall(function()
                        entry.proc:kill(15)
                    end)
                end
            end
        end
        return true
    end

    return rpc
end

return M
