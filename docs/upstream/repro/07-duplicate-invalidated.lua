-- Repro: a VS Code collection registered twice (a plugin's own call and a
-- config's), then ls.cleanup() and a new registration: the snippet is
-- missing from get_snippets() (so from completion menus) but still
-- expands on Tab.
vim.opt.rtp:prepend(vim.env.LUASNIP)
local ls = require("luasnip")
ls.setup({})
local dir = vim.fn.tempname()
vim.fn.mkdir(dir .. "/snippets", "p")
vim.fn.writefile({ '{"contributes":{"snippets":[{"language":"all","path":"./snippets/all.json"}]}}' }, dir .. "/package.json")
vim.fn.writefile({ '{"Dup x":{"prefix":"dupx","body":"expanded"}}' }, dir .. "/snippets/all.json")
local vscode = require("luasnip.loaders.from_vscode")
local function listed()
  local n = 0
  for _, s in ipairs(ls.get_snippets("all") or {}) do if s.trigger == "dupx" then n = n + 1 end end
  return n
end
-- What Tab asks: the snippet that matches the text before the cursor.
local function expands()
  local snip = require("luasnip.session.snippet_collection").match_snippet("dupx", { "all" }, "snippets")
  if not snip then return "does not expand" end
  return ("expands (invalidated=%s, hidden=%s)"):format(tostring(snip.invalidated), tostring(snip.hidden))
end
vscode.load({ paths = { dir } })
vscode.load({ paths = { dir } })
print("registered twice: listed", listed(), "-", expands())
ls.cleanup()
vscode.load({ paths = { dir } })
print("after cleanup and a new load: listed", listed(), "-", expands())
