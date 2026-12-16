-- F-HASH (design §21.5a): NoetherVim-tex's snippet files reformatted by
-- stylua keep every snippet call's hash.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
local stylua = vim.fn.exepath("stylua") ~= "" and vim.fn.exepath("stylua")
  or (vim.uv.fs_stat(vim.fn.expand("~/.local/share/nvim/mason/bin/stylua")) and vim.fn.expand("~/.local/share/nvim/mason/bin/stylua"))
H.skip_unless(stylua and vim.uv.fs_stat(T.noethervim_tex .. "/LuaSnip"), "stylua or NoetherVim-tex missing")
local X, E = require("snipdex.hash"), require("snipdex.extract")

local files = vim.fn.globpath(T.noethervim_tex, "LuaSnip/**/*.lua", false, true)
vim.list_extend(files, vim.fn.globpath(T.noethervim_tex, "snippets/**/*.lua", false, true))
local function hashes(src)
  local out = {}
  for _, call in ipairs(E.snippet_calls(E.parse(src))) do out[#out + 1] = X.lua(E.text(call, src)) end
  return out
end
local total, kept, changed_text = 0, 0, 0
local cfg = T.tmp .. "/stylua.toml"
-- A style unlike NoetherVim-tex's own: tabs, single quotes, no call
-- parentheses, narrow lines.
vim.fn.writefile({ 'indent_type = "Tabs"', 'quote_style = "ForceSingle"', 'call_parentheses = "None"',
  "column_width = 60" }, cfg)
for _, f in ipairs(files) do
  local src = table.concat(vim.fn.readfile(f), "\n")
  local r = vim.system({ stylua, "--config-path", cfg, "-" }, { stdin = src, text = true }):wait()
  if r.code == 0 then
    local out = r.stdout
    if out ~= src then changed_text = changed_text + 1 end
    local a, b = hashes(src), hashes(out)
    H.eq("same number of calls in " .. vim.fs.basename(f), #b, #a)
    for i = 1, #a do
      total = total + 1
      if a[i] == b[i] then kept = kept + 1 end
    end
  else
    H.note("stylua failed on %s: %s", f, r.stderr)
  end
end
H.note("%d files, %d reformatted; %d of %d calls keep their hash", #files, changed_text, kept, total)
H.ok("stylua changed the files", changed_text > 0)
H.eq("F-HASH: every call keeps its hash", kept, total)
H.done()
