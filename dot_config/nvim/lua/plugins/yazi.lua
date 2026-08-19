require('yazi').setup({
    log_level = vim.log.levels.INFO,
    open_for_directories = false,
    enable_mouse_support = true,
    open_file_function = function(chosen_file, _, _)
        -- 转义文件名，避免空格/特殊字符解析失败或命令注入
        vim.cmd.edit(vim.fn.fnameescape(chosen_file))
    end,
    keymaps = {
        open_file_in_vertical_split = '<C-v>',
        open_file_in_horizontal_split = '<C-x>',
        open_file_in_tab = '<C-t>',
        grep_in_directory = '<C-s>',
        replace_in_directory = '<C-g>',
        cycle_open_buffers = '<tab>',
        copy_relative_path_to_selected_files = '<C-y>',
    },
    set_cursorline = true,
    floating_window_scaling_factor = 0.9,
    yazi_floating_window_winblend = 0,
    yazi_floating_window_border = 'rounded',
})
