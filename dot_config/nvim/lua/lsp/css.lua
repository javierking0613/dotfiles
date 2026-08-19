-- CSS3 (含 scss / less)
--  server   : cssls (vscode-css-language-server)
--  formatter: prettier  (经 efm)
--  linter   : stylelint (经 efm，需用户自备 .stylelintrc)
local prettier = {
    formatCommand = 'prettier --stdin-filepath ${INPUT}',
    formatStdin   = true,
}
local stylelint = {
    lintCommand = 'stylelint --formatter unix --stdin --stdin-filename ${INPUT}',
    lintStdin   = true,
    lintFormats = { '%f:%l:%c: %m' },
    lintIgnoreExitCode = true,
    lintSource         = 'stylelint',
}
local tools = { prettier, stylelint }

return {
    servers = {
        cssls = {
            cmd = { 'vscode-css-language-server', '--stdio' },
            filetypes = { 'css', 'scss', 'less' },
            root_markers = { 'package.json', '.git' },
            single_file_support = true,
            init_options = {
                provideFormatter = false, -- 格式化交由 efm/prettier
            },
            settings = {
                css  = { validate = true },
                scss = { validate = true },
                less = { validate = true },
            },
        },
    },
    efm = {
        css  = tools,
        scss = tools,
        less = tools,
    },
    packages = { 'css-lsp', 'prettier', 'stylelint' },
}
