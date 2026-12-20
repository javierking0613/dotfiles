-- HTML5
--  server   : html (vscode-html-language-server)
--  formatter: prettierd  (经 efm)
--  linter   : htmlhint  (经 efm)
local tools = {
    {
        formatCommand = 'prettierd "${INPUT}"',
        formatStdin = true,
    },
    {
        lintCommand = 'htmlhint --format=unix "${INPUT}"',
        lintStdin = false,
        lintFormats = { "%f:%l:%c: %m" },
        lintIgnoreExitCode = true,
        lintSource = "htmlhint",
    },
}

return {
    servers = {
        html = {
            cmd = { "vscode-html-language-server", "--stdio" },
            filetypes = { "html" },
            root_markers = { "package.json", ".git" },
            single_file_support = true,
            init_options = {
                provideFormatter = false, -- 格式化交由 efm/prettierd
                embeddedLanguages = { css = true, javascript = true },
                configurationSection = { "html", "css", "javascript" },
            },
            settings = {
                html = {
                    validate = { scripts = true, styles = true },
                },
                css = {
                    lint = {
                        validProperties = {},
                    },
                },
            },
        },
    },
    efm = { html = tools },
    packages = { "html-lsp", "prettierd", "htmlhint" },
}
