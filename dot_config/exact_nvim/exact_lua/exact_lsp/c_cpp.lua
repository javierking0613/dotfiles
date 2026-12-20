-- C / C++
--  server   : clangd          (补全 / 定义 / 诊断)
--  formatter: clang-format    (经 efm)
local tools = {
    {
        formatCommand = "clang-format --assume-filename='${INPUT}'",
        formatStdin   = true,
    },
}

return {
    servers = {
        clangd = {
            cmd = { 'clangd', '--background-index', '--clang-tidy', '--header-insertion=never' },
            filetypes = { 'c', 'cpp', 'objc', 'objcpp' },
            root_markers = { 'compile_commands.json', 'compile_flags.txt', '.git' },
            single_file_support = true,
        },
    },
    efm = {
        c       = tools,
        cpp     = tools,
        objc    = tools,
        objcpp  = tools,
    },
    packages = { 'clangd', 'clang-format' },
}
