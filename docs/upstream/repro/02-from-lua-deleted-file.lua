-- Repro: a Lua snippet file registered by lazy_load and deleted before its
-- filetype is first used makes from_lua raise when the filetype loads.
vim.opt.rtp:prepend(vim.env.LUASNIP)
local ls = require("luasnip")
ls.setup({})
local root = vim.fn.tempname()
vim.fn.mkdir(root, "p")
vim.fn.writefile({ 'return { s("x", t("y")) }' }, root .. "/markdown.lua")
require("luasnip.loaders.from_lua").lazy_load({ paths = { root } })
os.remove(root .. "/markdown.lua")
local ok, err = pcall(function()
  vim.cmd("enew")
  vim.bo.filetype = "markdown"
  require("luasnip.loaders.from_lua")._load_lazy_loaded_ft("markdown")
end)
print(ok and "no error" or ("raised: " .. tostring(err):gsub("\n.*", "")))
