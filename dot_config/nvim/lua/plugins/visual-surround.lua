return {
    config = function ()
        require('visual-surround').setup({
            use_default_keymaps = true,
            surround_chars = { '{', '}', '[', ']', '(', ')', "'", '"', '`', '<', '>' },
            enable_wrapped_deletion = false,
            exit_visual_mode = true,
        })
    end,
}
