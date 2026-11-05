require('lualine').setup({
    options = {
        icons_enabled = true,
        theme = 'tokyonight',
        ignore_focus = {},
        globalstatus = true,
        refresh = {
            statusline = 1000,
            tabline = 1000,
            winbar = 1000,
            events = {
                'WinEnter',
                'BufEnter',
                'BufWritePost',
                'SessionLoadPost',
                'FileChangedShellPost',
                'VimResized',
                'Filetype',
                'CursorMoved',
                'ModeChanged',
            },
        }
    }
})
