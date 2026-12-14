local autocmd = vim.api.nvim_create_autocmd
local augroup = vim.api.nvim_create_augroup("ConfigAutocmds", { clear = true })

-- 复制时高亮
autocmd("TextYankPost", {
    group = augroup,
    callback = function()
        vim.hl.hl_op({ timeout = 200 })
    end,
    desc = "复制高亮",
})

-- 窗口自动调整
autocmd("VimResized", {
    group = augroup,
    callback = function()
        vim.cmd("wincmd =")
    end,
    desc = "窗口自动调整",
})

-- 自动创建父目录
autocmd("BufWritePre", {
    group = augroup,
    callback = function(args)
        if args.match:match("^%a%a+:[\\/][\\/]") then
            return
        end
        local dir = vim.fn.fnamemodify(args.file, ":p:h")
        if vim.fn.isdirectory(dir) == 0 then
            vim.fs.mkdir(dir, { parents = true })
        end
    end,
    desc = "自动创建父目录",
})

-- JSON 使用 2 空格缩进（与 prettier 格式化一致）
autocmd("FileType", {
    group = augroup,
    pattern = { "json", "jsonc" },
    callback = function(ev)
        vim.bo[ev.buf].tabstop = 2
        vim.bo[ev.buf].shiftwidth = 2
        vim.bo[ev.buf].softtabstop = 2
        vim.bo[ev.buf].expandtab = true
    end,
    desc = "JSON 2 空格缩进",
})

-- 纯文本不使用补全（blink 读取 vim.b.completion，false 即禁用该缓冲）
-- 放在启动期注册：blink 是懒加载，若在其配置文件中注册会错过已打开的缓冲
autocmd("FileType", {
    group = augroup,
    pattern = "text",
    callback = function(ev)
        vim.b[ev.buf].completion = false
    end,
    desc = "纯文本禁用补全",
})

return {}
