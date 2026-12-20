-- Rust
--  server   : rust_analyzer (rust-analyzer)
--  formatter: rust-analyzer 内置
--  linter   : clippy        (rust-analyzer 的 check.command，保存时诊断走 clippy)
local root_markers = { "Cargo.toml", "rust-project.json", ".git" }

return {
    servers = {
        rust_analyzer = {
            cmd = { "rust-analyzer" },
            filetypes = { "rust" },
            root_markers = root_markers,
            single_file_support = true,
            -- 不设 init_options；rust-analyzer 经 workspace/didChangeConfiguration 读取 settings
            settings = {
                ["rust-analyzer"] = {
                    check = { command = "clippy" },
                },
            },
        },
    },
    packages = { "rust-analyzer" },
}
