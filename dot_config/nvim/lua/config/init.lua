local notify = require("config.functions")

local config = {}

for _, name in ipairs({ "options", "keymap", "autocmds", "functions" }) do
    local ok, mod = pcall(require, "config." .. name)
    if ok then
        config[name] = mod
    else
        notify.error("config", "加载 " .. name .. " 失败", mod)
    end
end

return config
