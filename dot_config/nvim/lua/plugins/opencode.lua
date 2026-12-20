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

-- 按键统一注册在 lua/config/keymap.lua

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
