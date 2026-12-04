local M = {}
local is_win = vim.fn.has("win32") == 1

local function python_in(root)
   local candidates = is_win and { root .. "/python.exe", root .. "/Scripts/python.exe" } or { root .. "/bin/python" }
   for _, py in ipairs(candidates) do
      if vim.fn.executable(py) == 1 then
         return vim.fn.resolve(py)
      end
   end
end

function M.get_exe()
   local conda_prefix = vim.env.CONDA_PREFIX
   if conda_prefix then
      local py = python_in(conda_prefix)
      if py then
         return py
      end
   end
   local cwd = vim.fn.getcwd()
   if vim.fn.filereadable(cwd .. "/pixi.toml") == 1 then
      for _, env in ipairs(vim.fn.glob(cwd .. "/.pixi/envs/*", false, true)) do
         local py = python_in(env)
         if py then
            return py
         end
      end
   end
   for _, name in ipairs({ ".venv", "venv", ".conda", "env", ".pixi/envs/default" }) do
      local py = python_in(cwd .. "/" .. name)
      if py then
         return py
      end
   end
   return vim.fn.exepath("python")
end

return M
