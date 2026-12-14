require("flash").setup({
    modes = {
        -- / ? 走原生搜索（noice 负责弹窗），flash 不接管
        search = { enabled = false },
        -- 关闭 char 模式：f/t/F/T 还给原生，f 单独交给 jump()
        char = { enabled = false },
    },
})
