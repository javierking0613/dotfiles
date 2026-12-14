require("blink.cmp").setup({
    keymap = { preset = "super-tab" },
    appearance = { nerd_font_variant = "mono" },
    completion = {
        documentation = { auto_show = false },
        trigger = { show_in_snippet = false },
    },
    sources = { default = { "lsp", "path", "snippets", "buffer" } },
    fuzzy = { implementation = "prefer_rust_with_warning" },
})

-- 纯文本禁用补全的 FileType autocmd 注册在 config/autocmds.lua（启动期），
-- 因为本文件随 blink 懒加载，注册太晚会错过已打开的 text 缓冲
