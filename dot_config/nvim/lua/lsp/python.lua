-- Python
--  server   : pyright (pyright-langserver)
--  formatter: ruff   (经 efm)
--  linter   : ruff    (经 efm)
local tools = {
    {
        formatCommand = 'ruff format --srdin-filename "${INPUT}" -',
        formatStdin = true,
    },
    {
        -- ruff 的 concise 格式：path:line:col: code message
        lintCommand = 'ruff check --output-format=concise --stdin-filename "${INPUT}" -',
        lintStdin = true,
        lintFormats = { "%f:%l:%c: %m" },
        lintIgnoreExitCode = true,
        lintSource = "ruff",
    },
}

return {
    servers = {
        pyright = {
            cmd = { "pyright-langserver", "--stdio" },
            filetypes = { "python" },
            root_markers = {
                "pyproject.toml",
                "setup.py",
                "setup.cfg",
                "requirements.txt",
                "Pipfile",
                ".git",
            },
            single_file_support = true,
            settings = {
                python = {
                    analysis = {
                        autoSearchPaths = true,
                        useLibraryCodeForTypes = true,
                        diagnosticMode = "openFilesOnly",
                    },
                },
            },
        },
    },
    efm = { python = tools },
    packages = { "pyright", "black", "ruff" },
}
