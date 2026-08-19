require('snacks').setup({
    scope = { enabled = true },         -- 代码作用域高亮
    words = { enabled = true },         -- 单词高亮
    indent = { enabled = true },        -- 显示缩进线
    picker = { enabled = true },        -- 模糊查找
    scroll = { enabled = true },        -- 滚动动画增强
    bigfile = { enabled = true },       -- 大文件优化
    explorer = { enabled = false },     -- 文件列表
    dashboard = { enabled = false },    -- 启动界面
    quickfile = { enabled = true },     -- 文件查询
    statuscolumn = { enabled = true }   -- 自定义行号列
})

-- 将 vim.ui.select 接入 snacks picker（dressing 继续负责 vim.ui.input）
-- 需在调度中赋值：dressing 的 plugin/ 补丁在启动后期才包裹 vim.ui.*，
-- 同步赋值会被其覆盖
vim.schedule(function()
    vim.ui.select = require('snacks').picker.select
end)
