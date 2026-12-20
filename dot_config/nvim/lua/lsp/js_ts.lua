-- JavaScript / TypeScript
--  server   : ts_ls  (typescript-language-server)
--  formatter: prettierd   (经 efm)
--  linter   : eslint_d   (经 efm)
local prettierd = {
    formatCommand = 'prettierd "${INPUT}"',
    formatStdin = true,
}
local eslint = {
    lintCommand = 'eslint_d -f unix --stdin --stdin-filename "${INPUT}"',
    lintStdin = true,
    lintFormats = { "%f:%l:%c: %m" },
    lintIgnoreExitCode = true,
    lintSource = "eslint_d",
}
local tools = { prettierd, eslint }

return {
    servers = {
        ts_ls = {
            cmd = { "typescript-language-server", "--stdio" },
            filetypes = {
                "javascript",
                "javascriptreact",
                "typescript",
                "typescriptreact",
            },
            root_markers = { "tsconfig.json", "jsconfig.json", "package.json", ".git" },
            single_file_support = true,
        },
    },
    efm = {
        javascript = tools,
        javascriptreact = tools,
        typescript = tools,
        typescriptreact = tools,
    },
    packages = { "typescript-language-server", "prettierd", "eslint_d" },
}
