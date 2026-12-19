-- Rust
--  server   : rust_analyzer (rust-analyzer)
--  formatter: rustfmt       (进程内 LSP 格式化客户端，经 config.functions.rustfmt_edition 解析 edition，缺失时兜底 2024)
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
        rustfmt = {
            cmd = require("lsp.rustfmt_server").cmd,
            filetypes = { "rust" },
            root_markers = root_markers,
            single_file_support = true,
        },
    },
    packages = { "rust-analyzer" },
}
