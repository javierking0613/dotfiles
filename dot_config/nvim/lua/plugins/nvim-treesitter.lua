-- 语法高亮 + parser 安装
-- 新版 nvim-treesitter 不再自动启用高亮，需手动 vim.treesitter.start()
require('nvim-treesitter').setup({})

-- 安装常用语言 parser（异步，已安装则跳过）
-- c/lua/markdown/vim 等由系统 runtime 自带，无需重复安装
-- vue/xml 供 nvim-ts-autotag 在对应 filetype 下工作，首次需要联网下载并编译
require('nvim-treesitter').install({
    'cpp', 'python', 'bash', 'javascript', 'typescript', 'tsx',
    'css', 'scss', 'html', 'json', 'rust', 'vue', 'xml',
})

-- 对已装 parser 的文件类型启用 treesitter 高亮
vim.api.nvim_create_autocmd('FileType', {
    callback = function(ev)
        pcall(vim.treesitter.start, ev.buf)
    end,
    desc = '启用 treesitter 高亮',
})
