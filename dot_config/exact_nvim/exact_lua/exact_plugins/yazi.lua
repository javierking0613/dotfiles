require("yazi").setup({
    log_level = vim.log.levels.WARN,
    open_for_directories = false,
    enable_mouse_support = true,
    open_file_function = function(chosen_file, _, _)
        -- 转义文件名，避免空格/特殊字符解析失败或命令注入
        vim.cmd.edit(vim.fn.fnameescape(chosen_file))
    end,
    -- yazi 内部键位统一在 config/keymap.lua 中维护
    keymaps = require("config.keymap").yazi,
    set_cursorline = true,
    floating_window_scaling_factor = 0.9,
    yazi_floating_window_winblend = 0,
    yazi_floating_window_border = "rounded",
})
