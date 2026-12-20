local M = {}

-- OpenCode 读取磁盘文件，提问前先保存当前缓冲区
function M.save()
    if vim.bo.modified and vim.bo.buftype == "" and vim.api.nvim_buf_get_name(0) ~= "" then
        vim.cmd.update()
    end
end

-- 通知封装：固定 [模块] 前缀、中文消息与级别语义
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
