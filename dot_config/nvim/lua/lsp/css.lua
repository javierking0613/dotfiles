-- CSS3 (含 scss / less)
--  server   : cssls (vscode-css-language-server)
--  formatter: prettierd  (经 efm)
--  linter   : stylelint (经 efm，需用户自备 .stylelintrc)
local prettierd = {
    formatCommand = 'prettierd "${INPUT}"',
    formatStdin = true,
}
local stylelint = {
    lintCommand = 'stylelint --formatter unix --stdin --stdin-filename "${INPUT}"',
    lintStdin = true,
    lintFormats = { "%f:%l:%c: %m" },
    lintIgnoreExitCode = true,
    lintSource = "stylelint",
}
local tools = { prettierd, stylelint }

return {
    servers = {
        cssls = {
            cmd = { "vscode-css-language-server", "--stdio" },
            filetypes = { "css", "scss", "less" },
            root_markers = { "package.json", ".git" },
            single_file_support = true,
            init_options = {
                provideFormatter = false, -- 格式化交由 efm/prettierd
            },
            settings = {
                css = { validate = true },
                scss = { validate = true },
                less = { validate = true },
            },
        },
    },
    efm = {
        css = tools,
        scss = tools,
        less = tools,
    },
    packages = { "css-lsp", "prettierd", "stylelint" },
}
