-- C / C++
--  server   : clangd          (补全 / 定义 / 诊断)
--  formatter: clang-format    (经 efm)
--  linter   : cppcheck        (经 efm，静态检查)
local tools = {
    {
        formatCommand = "clang-format --assume-filename='${INPUT}'",
        formatStdin   = true,
    },
    {
        lintCommand = "cppcheck --template='{file}:{line}:{column}: {severity}: {message}' --enable=warning,style --quiet --inline-suppr ${INPUT}",
        lintStdin   = false,
        lintFormats = {
            '%f:%l:%c: error: %m',
            '%f:%l:%c: warning: %m',
            '%f:%l:%c: style: %m',
            '%f:%l:%c: performance: %m',
            '%f:%l:%c: portability: %m',
            '%f:%l:%c: information: %m',
        },
        lintIgnoreExitCode = true,
        lintSource         = 'cppcheck',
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
    packages = { 'clangd', 'clang-format', 'cppcheck' },
}
