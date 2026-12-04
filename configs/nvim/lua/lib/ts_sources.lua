-- Pre-fetch tree-sitter parser sources with PowerShell, for machines where curl.exe fails the certificate
-- revocation check. nvim-treesitter then builds from these folders (see plugins/code/treesitter.lua).
local M = {}
local root = vim.fn.stdpath("data") .. "/parser-src"

---@param lang string
---@return string
function M.dir(lang)
   return root .. "/" .. lang
end

---@param lang string
---@param info table install_info of the parser
---@return boolean ok
---@return string? err
local function fetch_one(lang, info)
   local url = (info.url or ""):gsub("%.git$", ""):gsub("/$", "")
   local repo = url:match("^https://github%.com/([^/]+/[^/]+)$")
   if not repo or not info.revision then
      return false, "not a GitHub url with a pinned revision"
   end
   local zip = ("https://github.com/%s/archive/%s.zip"):format(repo, info.revision)
   local script = table.concat({
      "$ErrorActionPreference='Stop'; $ProgressPreference='SilentlyContinue'",
      "[Net.ServicePointManager]::SecurityProtocol=[Net.ServicePointManager]::SecurityProtocol"
         .. " -bor [Net.SecurityProtocolType]::Tls12",
      "$z=Join-Path $env:TEMP ('ts-'+[guid]::NewGuid()); New-Item -ItemType Directory $z | Out-Null",
      ("Invoke-WebRequest -UseBasicParsing -Uri '%s' -OutFile (Join-Path $z 'src.zip')"):format(zip),
      "Expand-Archive (Join-Path $z 'src.zip') (Join-Path $z 'x')",
      ("Move-Item (Get-ChildItem (Join-Path $z 'x') -Directory | Select-Object -First 1).FullName '%s'"):format(
         M.dir(lang)
      ),
      "Remove-Item -Recurse -Force $z",
   }, "; ")
   local shell = vim.fn.executable("pwsh") == 1 and "pwsh" or "powershell"
   local result = vim.system({ shell, "-NoProfile", "-NonInteractive", "-Command", script }, { text = true })
      :wait(120000)
   return result.code == 0, result.stderr
end

--- Download the pinned source of each parser into <data>/parser-src/<lang>. Folders that exist are kept.
---@param langs string[]
function M.fetch(langs)
   vim.fn.mkdir(root, "p")
   local parsers = require("nvim-treesitter.parsers")
   for _, lang in ipairs(langs) do
      local entry = parsers[lang]
      if vim.fn.isdirectory(M.dir(lang)) == 1 then
         print(lang .. ": already fetched")
      elseif not (type(entry) == "table" and entry.install_info) then
         print(lang .. ": unknown parser")
      else
         local ok, err = fetch_one(lang, entry.install_info)
         print(lang .. (ok and ": fetched" or (": FAILED " .. vim.trim(err or ""))))
      end
   end
end

return M
