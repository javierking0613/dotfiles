-- JSON
--  server   : jsonls (vscode-json-language-server)
--  formatter: prettier (经 efm，默认 2 空格缩进)
-- jsonc 仅提供诊断，不做格式化（prettier 无法解析注释）
local tools = {
    {
        formatCommand = 'prettier --parser json --stdin-filepath "${INPUT}"',
        formatStdin = true,
    },
}

return {
    servers = {
        jsonls = {
            cmd = { "vscode-json-language-server", "--stdio" },
            filetypes = { "json", "jsonc" },
            root_markers = { ".git", "package.json", "tsconfig.json" },
            single_file_support = true,
            init_options = {
                provideFormatter = false, -- 格式化交由 efm/prettier
            },
            settings = {
                json = {
                    schemas = {
                        {
                            fileMatch = { "package.json" },
                            url = "https://json.schemastore.org/package.json",
                        },
                    },
                },
            },
        },
    },
    efm = {
        json = tools,
    },
    packages = { "json-lsp", "prettier" },
}
