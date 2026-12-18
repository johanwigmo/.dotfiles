-- Format only on demand (<leader>fm) — never on save. Xcode doesn't format on
-- save, so Swift files edited in both editors stay identical; on-save
-- formatting (swiftformat's trailingSpace rule strips whitespace-only lines)
-- created diff noise on quick edits. swiftformat is optional per-machine
-- (lands in the Brewfile in Phase 4); the function form keeps other machines
-- quiet instead of erroring when formatting manually without it.
return {
    "stevearc/conform.nvim",
    keys = {
        {
            "<leader>fm",
            function() require("conform").format({ lsp_format = "fallback" }) end,
            mode = { "n", "v" },
            desc = "Format buffer",
        },
    },
    opts = {
        formatters_by_ft = {
            swift = function(bufnr)
                if require("conform").get_formatter_info("swiftformat", bufnr).available then
                    return { "swiftformat" }
                end
                return {}
            end,
        },
    },
}
