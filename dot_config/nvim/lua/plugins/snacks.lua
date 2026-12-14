require("snacks").setup({
    scope = { enabled = true }, -- 代码作用域高亮
    words = { enabled = true }, -- 单词高亮
    indent = { enabled = true }, -- 显示缩进线
    picker = { enabled = true }, -- 模糊查找
    scroll = { enabled = true }, -- 滚动动画增强
    bigfile = { enabled = true }, -- 大文件优化
    explorer = { enabled = false }, -- 文件列表
    quickfile = { enabled = true }, -- 文件查询
    statuscolumn = { enabled = true }, -- 自定义行号列
    input = { enabled = true }, -- 输入框
    notifier = { enabled = false }, -- 通知框

    -- 启动页面
    dashboard = {
        enabled = true,
        preset = {
            keys = {
                { icon = " ", key = "f", desc = "查找文件", action = ":lua Snacks.dashboard.pick('files')" },
                { icon = " ", key = "n", desc = "新建文件", action = ":ene | startinsert" },
                { icon = " ", key = "g", desc = "全文搜索", action = ":lua Snacks.dashboard.pick('live_grep')" },
                { icon = " ", key = "r", desc = "最近文件", action = ":lua Snacks.dashboard.pick('oldfiles')" },
                {
                    icon = " ",
                    key = "c",
                    desc = "配置文件",
                    action = ":lua Snacks.dashboard.pick('files', {cwd = vim.fn.stdpath('config')})",
                },
                { icon = "󰏖 ", key = "p", desc = "插件状态", action = ":PackStatus" },
                { icon = "󰚰 ", key = "u", desc = "更新插件", action = ":packupdate" },
                { icon = " ", key = "q", desc = "退出", action = ":qa" },
            },
            header = [[
███╗   ██╗███████╗ ██████╗ ██╗   ██╗██╗███╗   ███╗
████╗  ██║██╔════╝██╔═══██╗██║   ██║██║████╗ ████║
██╔██╗ ██║█████╗  ██║   ██║██║   ██║██║██╔████╔██║
██║╚██╗██║██╔══╝  ██║   ██║╚██╗ ██╔╝██║██║╚██╔╝██║
██║ ╚████║███████╗╚██████╔╝ ╚████╔╝ ██║██║ ╚═╝ ██║
╚═╝  ╚═══╝╚══════╝ ╚═════╝   ╚═══╝  ╚═╝╚═╝     ╚═╝]],
        },
        -- formats 与 snacks 默认值完全一致，无需覆盖；若以后要改，放在这一层
        sections = {
            { section = "header" },
            { section = "keys", gap = 1, padding = 1 },
            (function()
                local ms -- 首次渲染时算一次，避免 resize/重开时数值随时间增长
                return function()
                    local plugins = require("plugins")
                    local loaded = vim.tbl_count(plugins.loaded or {})
                    local total = vim.tbl_count(plugins.specs or {})
                    if not ms then
                        ms = vim.g.start_time
                                and math.floor((vim.uv.hrtime() - vim.g.start_time) / 1e6 * 100 + 0.5) / 100
                            or 0
                    end
                    return {
                        align = "center",
                        text = {
                            { "⚡ Neovim loaded ", hl = "footer" },
                            { string.format("%d/%d", loaded, total), hl = "special" },
                            { " plugins in ", hl = "footer" },
                            { ms .. "ms", hl = "special" },
                        },
                    }
                end
            end)(),
        },
    },
})
