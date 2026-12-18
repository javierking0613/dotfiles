-- Rust
--  server   : rust_analyzer (rust-analyzer)
--  formatter: rustfmt        (经 efm，--edition 2024：rustfmt 不读 Cargo.toml，必须显式指定)
--  linter   : clippy（rust-analyzer 的 check.command，保存时诊断走 clippy）
local tools = {
    {
        formatCommand = 'rustfmt --emit stdout --quiet --edition 2024',
        formatStdin = true,
    },
}

return {
    servers = {
        rust_analyzer = {
            cmd = { 'rust-analyzer' },
            filetypes = { 'rust' },
            root_markers = { 'Cargo.toml', 'rust-project.json', '.git' },
            single_file_support = true,
            -- 不设 init_options；rust-analyzer 经 workspace/didChangeConfiguration 读取 settings
            settings = {
                ['rust-analyzer'] = {
                    check = { command = 'clippy' },
                },
            },
        },
    },
    efm = { rust = tools },
    packages = { 'rust-analyzer' },
}
