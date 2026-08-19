-- dressing：只负责 vim.ui.input；vim.ui.select 交由 snacks.picker 接管
-- （见 snacks.lua 中的 vim.ui.select 赋值）
require('dressing').setup({
    select = { enabled = false },
    input = { enabled = true },
})