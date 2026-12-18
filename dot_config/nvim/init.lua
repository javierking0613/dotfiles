vim.g.start_time = vim.uv.hrtime() -- 记录启动初始时间

local notify = require("config.notify")

-- 容错加载：单个模块出错时提示并继续，避免整个启动失败
local function load(name)
    local ok, err = pcall(require, name)
    if not ok then
        notify.error("nvim", "加载 " .. name .. " 失败", err)
    end
end

load('config')
load('plugins')
load('lsp')
