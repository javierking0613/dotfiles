local M = {}

-- OpenCode 读取磁盘文件，提问前先保存当前缓冲区
function M.save()
    if vim.bo.modified and vim.bo.buftype == "" and vim.api.nvim_buf_get_name(0) ~= "" then
        vim.cmd.update()
    end
end

function M.smart_close()
    -- 关闭前确认未保存的修改，避免 bdelete!/quit! 静默丢弃
    local current = vim.api.nvim_get_current_buf()
    if vim.bo[current].modified then
        local choice = vim.fn.confirm('当前缓冲区未保存，确认关闭?', '&Yes\n&No', 1)
        if choice ~= 1 then return end
    end
    local bufs = vim.fn.getbufinfo({ buflisted = 1 })
    if #bufs > 1 then
        vim.cmd('bprevious')
        vim.cmd('bdelete! #')
    else
        vim.cmd('quit!')
    end
end

return M
