local opt = vim.opt

-- 禁用未使用的 provider，消除 checkhealth 警告
vim.g.loaded_node_provider = 0
vim.g.loaded_perl_provider = 0
vim.g.loaded_python3_provider = 0
vim.g.loaded_ruby_provider = 0

-- 外观
opt.number = true           -- 显示行号
opt.relativenumber = true   -- 相对行号
opt.cursorline = true       -- 高亮当前行
opt.termguicolors = true    -- 真彩色
opt.laststatus = 3          -- 合并状态栏
opt.scrolloff = 8           -- 光标上下保留行数

-- 通用行为
opt.clipboard = 'unnamedplus' -- 与系统剪贴板互通
opt.mouse = 'a'               -- 启用鼠标
opt.undofile = true           -- 持久化撤销历史

-- 缩进
opt.tabstop = 4
opt.softtabstop = 4
opt.shiftwidth = 4
opt.expandtab = true
opt.autoindent = true

return {}
