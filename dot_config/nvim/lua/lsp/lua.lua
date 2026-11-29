-- Lua
--  server   : lua_ls (lua-language-server)
--  formatter: stylua  (经 efm，4 空格)
--  linter   : selene  (经 efm，`vim` 白名单见仓库根 selene.toml/neovim.toml)
local tools = {
    {
        formatCommand = "stylua --stdin-filepath '${INPUT}' --indent-type Spaces --indent-width 4 -",
        formatStdin = true,
    },
    {
        lintCommand = "selene --display-style=Quiet '${INPUT}'",
        lintStdin = false,
        lintFormats = {
            "%f:%l:%c: %trror[%*[^]]]: %m",
            "%f:%l:%c: %tarning[%*[^]]]: %m",
        },
        lintIgnoreExitCode = true,
        lintSource = "selene",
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
    packages = { "lua-language-server", "stylua", "selene" },
}
