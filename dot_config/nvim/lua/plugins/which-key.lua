require('which-key').setup({
    preset = "modern",
    delay = function(ctx) return ctx.plugin and 0 or 200 end,
    plugins = { presets = {
        operators    = true,
        motions      = true,
        text_objects = true,
        windows      = true,
    } }
})
