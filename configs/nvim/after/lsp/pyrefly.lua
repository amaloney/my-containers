---@type vim.lsp.Config
return {
   before_init = function(params)
      params.initializationOptions = { pythonPath = require("lib.python").get_exe() }
   end,
   settings = { python = { pyrefly = { typeCheckingMode = "default" } } },
}
