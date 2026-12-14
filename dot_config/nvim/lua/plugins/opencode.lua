local terminal_opts = {
    win = { position = "right", enter = false },
}

-- 必须在首次 require("opencode") 之前设置
vim.g.opencode_opts = {
    server = {
        -- 找不到运行中的服务时，用 snacks 终端在右侧启动 opencode
        start = function()
            require("snacks.terminal").open("opencode", terminal_opts)
        end,
    },
}

local map = vim.keymap.set

-- OpenCode 读取磁盘文件，提问前先保存当前缓冲区
local function save()
    if vim.bo.modified and vim.bo.buftype == "" and vim.api.nvim_buf_get_name(0) ~= "" then
        vim.cmd.update()
    end
end

map({ "n", "x" }, "<leader>oa", function()
    save()
    require("opencode").ask("@this: ")
end, { desc = "提问 OpenCode" })

map({ "n", "x" }, "<leader>os", function()
    save()
    require("opencode").select()
end, { desc = "选择 OpenCode 操作" })

map({ "n", "x" }, "<leader>oo", function()
    save()
    return require("opencode").operator("@this")
end, { expr = true, desc = "发送范围到 OpenCode" })

-- 终端模式不要用 <leader>，否则会给终端输入带来延迟
map({ "n", "t" }, "<C-.>", function()
    require("snacks.terminal").toggle("opencode", terminal_opts)
end, { desc = "切换 OpenCode 终端" })

-- OpenCode 开始执行时自动显示终端
vim.api.nvim_create_autocmd("User", {
    group = vim.api.nvim_create_augroup("OpencodeShowTerminal", { clear = true }),
    pattern = "OpencodeEvent:session.execution.started",
    callback = function()
        local win = require("snacks.terminal").get("opencode", { create = false })
        if win then
            win:show()
        end
    end,
    desc = "OpenCode 执行时显示终端",
})
