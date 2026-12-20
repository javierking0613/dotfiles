vim.g.start_time = vim.uv.hrtime() -- 记录启动初始时间

-- functions 加载失败时退回最小通知实现，保证后续加载错误仍能显示
local ok, functions = pcall(require, "config.functions")
local notify
if ok then
    notify = functions
else
    local function send(level, tag, msg)
        vim.notify("[" .. tag .. "] " .. msg, level)
    end
    notify = {
        info = function(tag, msg)
            send(vim.log.levels.INFO, tag, msg)
        end,
        warn = function(tag, msg)
            send(vim.log.levels.WARN, tag, msg)
        end,
        error = function(tag, msg, err)
            if err ~= nil then
                msg = msg .. ": " .. tostring(err)
            end
            send(vim.log.levels.ERROR, tag, msg)
        end,
    }
end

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
