-- A collection whose loaded snippets are all autosnippets reads only_auto
-- (a host offers it off and on+auto: `on` would switch on nothing); a
-- mixed one does not.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
local C = require("corpus")
local ls = require("luasnip")
ls.setup({ loaders_store_source = true, enable_autosnippets = true })

local dir = T.tmp .. "/plugins/fx-autoonly"
vim.fn.mkdir(dir .. "/luasnippets", "p")
vim.fn.writefile({
  'local ls = require("luasnip")',
  'return {}, { ls.snippet({ trig = ";ao", wordTrig = false, name = "auto only" }, { ls.text_node("ao") }) }',
}, dir .. "/luasnippets/markdown.lua")
local list = C.plugins()
list[#list + 1] = { name = "fx-autoonly", dir = dir }
C.stub_port(list)
local snipdex = require("snipdex")
snipdex.setup({ user_root = false, policy_file = false })
assert(snipdex.attach())
snipdex.load("fx-autoonly", "markdown")
snipdex.load("fx-lua", "markdown")

local by = {}
for _, c in ipairs(snipdex.collections({ ft = "markdown" })) do by[c.id] = c end
H.eq("all autosnippets: only_auto", { by["fx-autoonly"].has_auto, by["fx-autoonly"].only_auto }, { true, true })
H.eq("mixed: has_auto, not only_auto", { by["fx-lua"].has_auto, by["fx-lua"].only_auto }, { true, false })
H.eq("not loaded: not only_auto (nothing known)", by["fx-manifest/extra"].only_auto, false)
H.done()
