local config = {}

for _, name in ipairs({ "options", "keymap", "autocmds", "functions" }) do
    local ok, mod = pcall(require, "config." .. name)
    if ok then
        config[name] = mod
    else
        vim.notify("[config] " .. name .. " 失败: " .. tostring(mod), vim.log.levels.ERROR)
    end
end

return config
