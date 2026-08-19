local M = {}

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

-- 包一层 LSP 操作：当前缓冲区无 LSP 客户端时静默跳过
function M.lsp_guard(fn)
    return function(...)
        local clients = vim.lsp.get_clients({ bufnr = vim.api.nvim_get_current_buf() })
        if #clients == 0 then return end
        return fn(...)
    end
end

return M
