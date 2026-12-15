local map = vim.keymap.set
local M = {}
vim.g.mapleader = " "

-- 文件操作
map("n", "<C-s>", "<cmd>write<CR>", { desc = "保存文件" })
map("i", "<C-s>", "<cmd>write<CR>", { desc = "保存文件" })
map("n", "<C-q>", "<cmd>quit<CR>", { desc = "关闭当前窗口" })
map("i", "<C-q>", "<cmd>quit<CR>", { desc = "关闭当前窗口" })
map("n", "<leader>q", function()
    require("config.functions").smart_close()
end, { desc = "智能关闭缓冲区" })

-- 窗口操作
map("n", "<leader>sv", "<C-w>v", { desc = "垂直分割窗口" })
map("n", "<leader>ss", "<C-w>s", { desc = "水平分割窗口" })
map("n", "<leader>se", "<C-w>=", { desc = "等分窗口" })
map("n", "<leader>sq", "<C-w>c", { desc = "关闭当前窗口" })

-- 复制粘贴
map("n", "<leader>y", '"+y', { desc = "复制到剪贴板" })
map("x", "<leader>y", '"+y', { desc = "复制到剪贴板" })
map("n", "<leader>d", '"+d', { desc = "剪切到剪贴板" })
map("x", "<leader>d", '"+d', { desc = "剪切到剪贴板" })
map("n", "<leader>p", '"+p', { desc = "从剪贴板粘贴" })
map("x", "<leader>p", '"+p', { desc = "从剪贴板粘贴" })

-- Tab 缩进
map("x", "<Tab>", ">gv", { desc = "整体缩进" })
map("x", "<S-Tab>", "<gv", { desc = "整体反缩进" })

-- 文件管理 (yazi)
map("n", "<leader>e", "<cmd>Yazi<CR>", { desc = "打开 yazi 文件管理器" })
M.yazi = {
    open_file_in_vertical_split = "<C-v>",
    open_file_in_horizontal_split = "<C-x>",
    open_file_in_tab = "<C-t>",
    grep_in_directory = "<C-s>",
    replace_in_directory = "<C-g>",
    cycle_open_buffers = "<tab>",
    copy_relative_path_to_selected_files = "<C-y>",
}

-- snacks 仪表盘菜单项，由 plugins/snacks.lua 读取
M.snacks_dashboard = {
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
}

-- 文件搜索 (snacks.picker)
map("n", "<leader>f", function()
    require("snacks").picker.files()
end, { desc = "查找文件" })
map("n", "<leader>/", function()
    require("snacks").picker.grep()
end, { desc = "全文搜索" })
map("n", "<leader>b", function()
    require("snacks").picker.buffers()
end, { desc = "切换缓冲区" })

-- LSP 相关
-- 格式化逻辑统一在 lsp/init.lua，客户端只接受 efm
map("n", "<Esc>", "<cmd>nohlsearch<CR>", { desc = "清除高亮显示" })
map("n", "<leader>lf", function()
    require("lsp").format(0)
end, { silent = true, desc = "格式化当前文件" })

vim.api.nvim_create_autocmd("LspAttach", {
    group = vim.api.nvim_create_augroup("UserLspKeyMap", { clear = true }),
    callback = function(args)
        local function lmap(lhs, rhs, desc)
            vim.keymap.set("n", lhs, rhs, { buffer = args.buf, desc = desc })
        end
        local picker = require("snacks").picker
        lmap("gd", vim.lsp.buf.definition, "跳转到定义")
        lmap("grr", function()
            picker.lsp_references()
        end, "引用列表")
        lmap("gri", function()
            picker.lsp_implementations()
        end, "实现列表")
        lmap("grt", vim.lsp.buf.type_definition, "类型定义")
        lmap("<leader>rn", vim.lsp.buf.rename, "重命名")
        lmap("<leader>ca", vim.lsp.buf.code_action, "代码操作")
    end,
})

-- 代码诊断
map("n", "[d", function()
    vim.diagnostic.jump({ count = -1, float = true })
end, { desc = "上一个诊断" })
map("n", "]d", function()
    vim.diagnostic.jump({ count = 1, float = true })
end, { desc = "下一个诊断" })
local function todo_jump(method)
    local ok, todo = pcall(require, "todo-comments")
    if not ok then
        vim.notify("todo-comments 未加载: " .. tostring(todo), vim.log.levels.WARN)
        return
    end
    todo[method]()
end

map("n", "[t", function()
    todo_jump("jump_prev")
end, { desc = "上一个待办" })
map("n", "]t", function()
    todo_jump("jump_next")
end, { desc = "下一个待办" })
map("n", "<leader>ld", vim.diagnostic.open_float, { desc = "显示诊断信息" })
map("n", "<leader>lt", "<cmd>Trouble diagnostics toggle<CR>", { desc = "打开诊断列表" })

-- 代码注释
map("n", "<C-_>", "gcc", { remap = true, desc = "注释当前行" })
map("x", "<C-_>", "gc", { remap = true, desc = "注释选中块" })

-- 延迟加载插件的按键：由 plugins/init.lua 注册分发映射，
-- 首次按键时先加载插件，成功后再执行 action。
-- 仅支持 n/x/o 模式下的普通函数映射，不使用 expr/remap。
M.lazy_keys = {
    flash = {
        {
            mode = { "n", "x", "o" },
            lhs = "s",
            desc = "Flash 跳转",
            action = function()
                require("flash").jump()
            end,
        },
        {
            mode = { "n", "x", "o" },
            lhs = "S",
            desc = "Flash Treesitter 选择",
            action = function()
                require("flash").treesitter()
            end,
        },
        {
            mode = "o",
            lhs = "r",
            desc = "Flash 远程操作",
            action = function()
                require("flash").remote()
            end,
        },
        {
            mode = { "o", "x" },
            lhs = "R",
            desc = "Flash Treesitter 搜索",
            action = function()
                require("flash").treesitter_search()
            end,
        },
    },
}

-- OpenCode (opencode.nvim)
local opencode_terminal = { win = { position = "right", enter = false } }

map({ "n", "x" }, "<leader>oa", function()
    require("config.functions").save()
    require("opencode").ask("@this: ")
end, { desc = "提问 OpenCode" })
map({ "n", "x" }, "<leader>os", function()
    require("config.functions").save()
    require("opencode").select()
end, { desc = "选择 OpenCode 操作" })
map({ "n", "x" }, "<leader>oo", function()
    require("config.functions").save()
    return require("opencode").operator("@this")
end, { expr = true, desc = "发送范围到 OpenCode" })
map({ "n", "t" }, "<C-.>", function()
    require("snacks.terminal").toggle("opencode", opencode_terminal)
end, { desc = "切换 OpenCode 终端" })

return M
