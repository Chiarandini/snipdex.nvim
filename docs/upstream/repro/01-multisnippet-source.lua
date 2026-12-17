-- Repro: with loaders_store_source, snippets of an ms() and of a VS Code
-- entry with several prefixes have no source, and VS Code entries have no
-- line.
vim.opt.rtp:prepend(vim.env.LUASNIP)
local ls = require("luasnip")
ls.setup({ loaders_store_source = true })
local dir = vim.fn.tempname()
vim.fn.mkdir(dir .. "/lua", "p")
vim.fn.mkdir(dir .. "/vscode/snippets", "p")
vim.fn.writefile({
  "return {",
  '  s("plain", t("p")),',
  '  ms({ "msa", "msb" }, { t("m") }),',
  "}",
}, dir .. "/lua/all.lua")
vim.fn.writefile({ '{"contributes":{"snippets":[{"language":"all","path":"./snippets/all.json"}]}}' }, dir .. "/vscode/package.json")
vim.fn.writefile({
  "{",
  '  "One": { "prefix": "vsone", "body": "1" },',
  '  "Two": {',
  '    "prefix": ["vsa", "vsb"],',
  '    "body": "2"',
  "  }",
  "}",
}, dir .. "/vscode/snippets/all.json")
require("luasnip.loaders.from_lua").load({ paths = { dir .. "/lua" } })
require("luasnip.loaders.from_vscode").load({ paths = { dir .. "/vscode" } })
local out = {}
for _, s in ipairs(ls.get_snippets("all")) do
  local src = ls.snippet_source.get(s)
  out[#out + 1] = ("%-6s %s"):format(s.trigger, src and (vim.fn.fnamemodify(src.file, ":t") .. ":" .. tostring(src.line)) or "no source")
end
table.sort(out)
print(table.concat(out, "\n"))
