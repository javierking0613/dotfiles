-- 统一通知封装：固定 [模块] 前缀、中文消息与级别语义。
local M = {}

local function send(level, tag, msg)
    vim.notify("[" .. tag .. "] " .. msg, level)
end

function M.info(tag, msg)
    send(vim.log.levels.INFO, tag, msg)
end

function M.warn(tag, msg)
    send(vim.log.levels.WARN, tag, msg)
end

function M.error(tag, msg, err)
    if err ~= nil then
        msg = msg .. ": " .. tostring(err)
    end
    send(vim.log.levels.ERROR, tag, msg)
end

return M
