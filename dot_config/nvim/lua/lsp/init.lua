local notify = require("config.functions")
local M = {}

-- ═══════════════════════════════════════════════════════════
-- LSP 入口
-- 仅使用 vim.lsp 与 mason：
--   · 原生语言服务   -> vim.lsp.config / vim.lsp.enable
--   · 命令行格式化   -> 大部分经 efm-langserver 走 vim.lsp，也可直接由进程内 LSP 走 vim.lsp
--     诊断工具          统一走 vim.lsp
--   · 工具安装       -> mason（mason-registry API）
-- 每种语言在 lua/lsp/<lang>.lua 中定义，此处统一聚合。
-- ═══════════════════════════════════════════════════════════
local mason_bin = vim.fn.stdpath("data") .. "/mason/bin"
if vim.fn.isdirectory(mason_bin) == 1 and not vim.tbl_contains(vim.split(vim.env.PATH, ":"), mason_bin) then
    vim.env.PATH = mason_bin .. ":" .. vim.env.PATH
end
-- ─────────────────────────────────────────────
-- 通用诊断显示
-- ─────────────────────────────────────────────
vim.diagnostic.config({
    severity_sort = true,
    underline = true,
    update_in_insert = false,
    virtual_text = { spacing = 2, prefix = "●" },
    signs = {
        text = {
            [vim.diagnostic.severity.ERROR] = "●",
            [vim.diagnostic.severity.WARN] = "▲",
            [vim.diagnostic.severity.INFO] = "■",
            [vim.diagnostic.severity.HINT] = "○",
        },
    },
    float = { border = "rounded", source = "if_many" },
})

-- ─────────────────────────────────────────────
-- 格式化键映射 + 保存时格式化
-- 本配置的格式化入口只使用专用格式化客户端（efm 与进程内 rustfmt）；原生语言服务不参与格式化流程
-- ─────────────────────────────────────────────
local formatter_clients = {
    efm = true,
    ["rust_analyzer"] = true,
}

local function is_formatter(client)
    return formatter_clients[client.name] == true
end

local function format(bufnr)
    -- 守卫：仅当已附加可用的格式化客户端时才格式化（避免在非代码缓冲区报错）
    local clients = vim.lsp.get_clients({ bufnr = bufnr })
    local has_formatter = false
    for _, client in ipairs(clients) do
        if is_formatter(client) then
            has_formatter = true
            break
        end
    end
    if not has_formatter then
        return
    end
    vim.lsp.buf.format({
        bufnr = bufnr,
        filter = is_formatter,
        timeout_ms = 3000,
    })
end

-- 供 keymap.lua 的 <leader>lf 调用
M.format = format

vim.api.nvim_create_autocmd("BufWritePre", {
    group = vim.api.nvim_create_augroup("UserLspFormatOnSave", { clear = true }),
    callback = function(ev)
        format(ev.buf)
    end,
    desc = "保存时格式化",
})

-- ═══════════════════════════════════════════════════════════
-- 语言模块聚合
-- ═══════════════════════════════════════════════════════════
local lang_modules = {
    "lsp.c_cpp",
    "lsp.js_ts",
    "lsp.bash",
    "lsp.html",
    "lsp.css",
    "lsp.python",
    "lsp.lua",
    "lsp.json",
    "lsp.rust",
}

-- efm 的 languages 表：filetype -> 工具条目列表
local efm_languages = {}
-- 所需 mason 包名集合（用于自动安装与人工核对）
local required_packages = { ["efm"] = true } -- efm 由本入口统一注册

-- 显式声明位置编码（全部 server 共用，只设置一次）
vim.lsp.config("*", { position_encoding = "utf-16" })

local function register(mod_name)
    local ok, mod = pcall(require, mod_name)
    if not ok then
        notify.error("lsp", "加载 " .. mod_name .. " 失败", mod)
        return
    end

    -- 注册并启用原生 LSP 服务
    for name, cfg in pairs(mod.servers or {}) do
        if cfg ~= false then
            vim.lsp.config(name, cfg)
            vim.lsp.enable(name)
        end
    end

    -- 合并 efm 工具条目（按 filetype 拼接）
    for ft, entries in pairs(mod.efm or {}) do
        efm_languages[ft] = vim.list_extend(efm_languages[ft] or {}, entries)
    end

    -- 收集 mason 包名
    for _, pkg in ipairs(mod.packages or {}) do
        required_packages[pkg] = true
    end
end

for _, mod_name in ipairs(lang_modules) do
    register(mod_name)
end

-- ═══════════════════════════════════════════════════════════
-- efm-langserver：承载除 Rust 外的命令行 formatter / linter
-- ═══════════════════════════════════════════════════════════
local efm_filetypes = vim.tbl_keys(efm_languages)
table.sort(efm_filetypes)

vim.lsp.config("efm", {
    cmd = { "efm-langserver" },
    filetypes = efm_filetypes,
    root_markers = { ".git" },
    single_file_support = true,
    init_options = {
        documentFormatting = true,
        documentRangeFormatting = false,
        codeAction = false,
        hover = false,
        documentSymbol = false,
        completion = false,
    },
    settings = {
        rootMarkers = { ".git/" },
        languages = efm_languages,
    },
})
vim.lsp.enable("efm")

-- ═══════════════════════════════════════════════════════════
-- Mason 自动安装所需工具（仅使用 mason-registry API）
-- ═══════════════════════════════════════════════════════════
M.required_packages = vim.tbl_keys(required_packages)
table.sort(M.required_packages)

local function ensure_installed()
    local ok, registry = pcall(require, "mason-registry")
    if not ok then
        return
    end

    -- 先收集缺失包；全部已安装则跳过刷新，避免每次启动联网
    local missing = {}
    for _, name in ipairs(M.required_packages) do
        local pok, pkg = pcall(registry.get_package, name)
        if pok and pkg and not pkg:is_installed() then
            table.insert(missing, { name = name, pkg = pkg })
        end
    end
    if #missing == 0 then
        return
    end

    local function install_all()
        for _, item in ipairs(missing) do
            vim.schedule(function()
                notify.info("mason", "安装缺失的语言工具: " .. item.name)
            end)
            -- 安装失败静默处理，避免离线时每次启动刷错误通知
            pcall(function()
                item.pkg:install()
            end)
        end
    end

    -- 先刷新注册表再安装；刷新失败(离线)则直接用本地索引尝试
    local rok = pcall(function()
        registry.refresh(install_all)
    end)
    if not rok then
        pcall(install_all)
    end
end
ensure_installed()

return M
