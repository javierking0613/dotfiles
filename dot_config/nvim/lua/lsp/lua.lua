-- Lua
--  server   : lua_ls (lua-language-server)，诊断与格式化均由 lua_ls 负责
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
    packages = { "lua-language-server" },
}
