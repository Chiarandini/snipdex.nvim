-- S28's child: a markdown buffer exists before collections register, so
-- markdown loads before `all`.
vim.cmd("enew")
vim.bo.filetype = "markdown"
-- LuaSnip loads already-loaded filetypes in hash order when a collection
-- registers; only markdown is marked loaded, so it loads first, and `all`
-- after it.
require("luasnip.session").loaded_fts = { markdown = true }
local L = require("l2")
L.start()
require("snipdex").load(nil, "all")
local ls = require("luasnip")
local orig_in = "?"
for _, s in ipairs(ls.get_snippets("markdown") or {}) do
  if s.trigger == "fxdate" and require("snipdex.intake").alive(s) then
    orig_in = rawget(s, "_expandable") == nil and "markdown holds the original" or "markdown holds a duplicate"
  end
end
vim.wait(50)
local n = 0
for _, l in ipairs(L.menu("fx")) do if l == "fxdate" then n = n + 1 end end
io.stdout:write(orig_in .. "|" .. n)
os.exit(0)
