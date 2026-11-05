local config = {}

config.options  = require('config.options')
config.keymap   = require('config.keymap')
config.autocmds = require('config.autocmds')
config.functions = require('config.functions')

for _, k in ipairs{"options","keymap","autocmds","functions"} do
  local ok, err = pcall(require, "config."..k)
  if not ok then
    vim.notify("[config] "..k.." 失败: "..tostring(err), vim.log.levels.ERROR)
  end
end

return config
