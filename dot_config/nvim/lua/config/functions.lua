local M = {}

-- OpenCode 读取磁盘文件，提问前先保存当前缓冲区
function M.save()
    if vim.bo.modified and vim.bo.buftype == "" and vim.api.nvim_buf_get_name(0) ~= "" then
        vim.cmd.update()
    end
end

return M
