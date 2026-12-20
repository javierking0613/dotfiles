-- Bash / Shell
--  server   : bashls (bash-language-server)
--  formatter: shfmt       (经 efm，4 空格缩进)
--  linter   : shellcheck  (经 efm)
local tools = {
    {
        formatCommand = "shfmt -filename='${INPUT}' -i 4 -ci -",
        formatStdin   = true,
    },
    {
        lintCommand = 'shellcheck -f gcc -x -',
        lintStdin   = true,
        lintFormats = {
            '%f:%l:%c: %trror: %m',
            '%f:%l:%c: %tarning: %m',
            '%f:%l:%c: %tnfo: %m',
            '%f:%l:%c: %m', -- 兜底：note/style 等
        },
        lintIgnoreExitCode = true,
        lintSource         = 'shellcheck',
    },
}

return {
    servers = {
        bashls = {
            cmd = { 'bash-language-server', 'start' },
            filetypes = { 'sh', 'bash' },
            root_markers = { '.git' },
            single_file_support = true,
            settings = {
                bashIde = { globPattern = '**/*@(.sh|.inc|.bash|.command)' },
            },
        },
    },
    efm = {
        sh   = tools,
        bash = tools,
    },
    packages = { 'bash-language-server', 'shfmt', 'shellcheck' },
}
