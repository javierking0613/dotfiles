local map = vim.keymap.set
vim.g.mapleader = " "

-- 文件操作
map("n", "<C-s>", "<cmd>write<CR>", { desc = "保存文件" })
map("i", "<C-s>", "<cmd>write<CR>", { desc = "保存文件" })
map("n", "<C-q>", "<cmd>quit<CR>", { desc = "关闭当前窗口" })
map("i", "<C-q>", "<cmd>quit<CR>", { desc = "关闭当前窗口" })
map("n", "<C-Q>", "<cmd>qa<CR>", { desc = "退出 NeoVim" })
map("i", "<C-Q>", "<cmd>qa<CR>", { desc = "退出 NeoVim" })
map("n", "<leader>q", function()
    require("config.functions").smart_close()
end, { desc = "智能关闭缓冲区" })

-- 窗口操作
map("n", "<C-h>", "<C-w>h", { desc = "向左移动焦点" })
map("n", "<C-j>", "<C-w>j", { desc = "向下移动焦点" })
map("n", "<C-k>", "<C-w>k", { desc = "向上移动焦点" })
map("n", "<C-l>", "<C-w>l", { desc = "向右移动焦点" })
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

-- 智能 Tab: 由 blink.cmp 的 super-tab 预设接管（snippet 接受/前进 + 回退）
-- 避免自定义全局映射与 blink 缓冲级映射冲突
map("i", "<S-Tab>", "<C-d>", { desc = "反缩进" })
map("x", "<Tab>", ">gv", { desc = "整体缩进" })
map("x", "<S-Tab>", "<gv", { desc = "整体反缩进" })

-- 文件管理 (yazi)
map("n", "<leader>e", "<cmd>Yazi<CR>", { desc = "打开 yazi 文件管理器" })

-- 文件搜索 (snacks.picker)
map("n", "<leader>f", function() require('snacks').picker.files() end, { desc = "查找文件" })
map("n", "<leader>/", function() require('snacks').picker.grep() end, { desc = "全文搜索" })
map("n", "<leader>b", function() require('snacks').picker.buffers() end, { desc = "切换缓冲区" })

-- LSP相关
local lsp_guard = require('config.functions').lsp_guard
map("n", "gd", lsp_guard(vim.lsp.buf.definition), { desc = "跳转到定义" })
map("n", "gr", lsp_guard(vim.lsp.buf.references), { desc = "跳转到引用" })
map("n", "gi", lsp_guard(vim.lsp.buf.implementation), { desc = "跳转到实现" })
map("n", "gt", lsp_guard(vim.lsp.buf.type_definition), { desc = "跳转到类型定义" })
map("n", "K", lsp_guard(vim.lsp.buf.hover), { desc = "悬浮帮助" })
map("n", "<leader>rn", lsp_guard(vim.lsp.buf.rename), { desc = "重命名" })
map("n", "<leader>ca", lsp_guard(vim.lsp.buf.code_action), { desc = "代码操作" })
map("n", "[d", vim.diagnostic.goto_prev, { desc = "上一个诊断" })
map("n", "]d", vim.diagnostic.goto_next, { desc = "下一个诊断" })
map("n", "[t", function()
    require("todo-comments").jump_prev()
end, { desc = "上一个待办" })
map("n", "]t", function()
    require("todo-comments").jump_next()
end, { desc = "下一个待办" })
map("n", "<leader>ld", vim.diagnostic.open_float, { desc = "显示诊断信息" })
map("n", "<leader>lt", "<cmd>Trouble diagnostics toggle<CR>", { desc = "打开诊断列表" })

-- 代码注释
map("n", "<C-_>", "gcc", { remap = true, desc = "注释当前行" })
map("x", "<C-_>", "gc", { remap = true, desc = "注释选中块" })
map("n", "<C-/>", "gcc", { remap = true, desc = "注释当前行 (GUI)" })
map("x", "<C-/>", "gc", { remap = true, desc = "注释选中块 (GUI)" })

