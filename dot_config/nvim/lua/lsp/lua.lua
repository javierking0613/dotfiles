-- Lua
--  server   : lua_ls (lua-language-server)，负责诊断、补全等语言功能，不参与格式化
--  formatter: stylua (经 efm，4 空格)
local tools = {
    {
        formatCommand = "stylua --stdin-filepath '${INPUT}' --indent-type Spaces --indent-width 4 -",
        formatStdin = true,
    },
}

return {
    servers = {
        lua_ls = {
            cmd = { "lua-language-server" },
            filetypes = { "lua" },
            root_markers = { ".luarc.json", "luarc.json", ".git" },
            single_file_support = true,
            settings = {
                Lua = {
                    runtime = {
                        version = "LuaJIT",
                        path = vim.split(package.path, ";"),
                    },
                    diagnostics = { globals = { "vim" } },
                    workspace = {
                        checkThirdParty = false,
                        library = {
                            vim.env.VIMRUNTIME,
                            vim.fn.expand("$VIMRUNTIME/lua"),
                            vim.fn.stdpath("config") .. "/lua",
                        },
                    },
                    telemetry = { enable = false },
                },
            },
        },
    },
    efm = { lua = tools },
    packages = { "lua-language-server", "stylua" },
}
