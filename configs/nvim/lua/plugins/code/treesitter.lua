-- ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
-- Treesitter
-- ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
local indents = {
   css = 2,
   javascript = 2,
   python = 4,
}

return {

   -- Provides a way to use tree-sitter in Neovim and provides functionality based on it
   {
      "nvim-treesitter/nvim-treesitter",
      event = { "BufReadPost", "BufWritePost", "BufNewFile", "VeryLazy" },
      branch = "main",
      dependencies = {
         { "nvim-treesitter/nvim-treesitter-textobjects", branch = "main" },
         { "nvim-treesitter/nvim-treesitter-context", opts = { max_lines = 10 } },
         { "WhoIsSethDaniel/mason-tool-installer.nvim", opts = {} },
      },
      build = function()
         if vim.fn.exepath("tree-sitter") == "" then
            return
         end
         require("nvim-treesitter").update()
      end,
      opts_extend = { "install" },
      opts = {
         highlight = { enable = true },
         indent = { enable = true },
         install = {
            "bash",
            "batch",
            "bibtex",
            "css",
            "diff",
            "html",
            "javascript",
            "json",
            "latex",
            "lua",
            "luadoc",
            "markdown",
            "markdown_inline",
            "powershell",
            "python",
            "regex",
            "scss",
            "sql",
            "svelte",
            "toml",
            "tsx",
            "typescript",
            "typst",
            "vim",
            "vimdoc",
            "yaml",
         },
      },
      config = function(_, opts)
         -- Build from pre-fetched sources (lib/ts_sources.lua) instead of downloading them with curl.
         vim.api.nvim_create_autocmd("User", {
            pattern = "TSUpdate",
            callback = function()
               local sources = require("lib.ts_sources")
               for lang, entry in pairs(require("nvim-treesitter.parsers")) do
                  if type(entry) == "table" and entry.install_info and vim.fn.isdirectory(sources.dir(lang)) == 1 then
                     entry.install_info.path = sources.dir(lang)
                     entry.install_info.url = nil
                  end
               end
            end,
         })
         vim.api.nvim_create_user_command("TSFetchSources", function(cmd)
            require("lib.ts_sources").fetch(#cmd.fargs > 0 and cmd.fargs or opts.install)
         end, { nargs = "*", desc = "Download parser sources with PowerShell" })

         require("nvim-treesitter").setup()

         -- Install parsers
         local installed = require("nvim-treesitter.config").get_installed()
         local to_install = vim.iter(opts.install or {})
            :filter(function(parser)
               return not vim.tbl_contains(installed, parser)
            end)
            :totable()
         if #to_install > 0 then
            local installers = require("nvim-treesitter").install(to_install)
            local is_headless = #vim.api.nvim_list_uis() == 0
            if is_headless then
               installers:wait(600000)
            end
         end

         -- Autostart
         local autostart_group = vim.api.nvim_create_augroup("TreesitterAutoStart", { clear = true })
         local autostart = function(details)
            local bufnr = details.buf
            -- Highlight
            if not pcall(vim.treesitter.start, bufnr) then
               return
            end
            -- Indentation
            vim.bo[bufnr].indentexpr = "v:lua.require('nvim-treesitter').indentexpr()"
            -- Folds
            vim.bo[bufnr].syntax = "on"
            vim.wo[0].foldlevel = 99
            vim.wo[0].foldmethod = "expr"
            vim.wo[0].foldexpr = "v:lua.vim.treesitter.foldexpr()"
         end
         vim.api.nvim_create_autocmd("FileType", {
            group = autostart_group,
            callback = autostart,
         })

         -- Auto update indent settings based on language
         local last_lang = nil
         local function update_indent_on_lang_change()
            local ok, parser = pcall(vim.treesitter.get_parser, 0)
            if not ok or not parser then
               return
            end

            local row, col = unpack(vim.api.nvim_win_get_cursor(0))
            row, col = row - 1, col
            local ltree = parser:language_for_range({ row, col, row, col })
            local lang = ltree:lang()
            if lang ~= last_lang then
               last_lang = lang
               local indent = indents[lang]

               if indent then
                  vim.bo.tabstop = indent
                  vim.bo.shiftwidth = indent
               end
            end
         end
         local indent_group = vim.api.nvim_create_augroup("TreesitterIndent", { clear = true })
         vim.api.nvim_create_autocmd({ "CursorMoved", "BufEnter" }, {
            group = indent_group,
            callback = update_indent_on_lang_change,
         })
      end,
   },
}
