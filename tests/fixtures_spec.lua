-- tests/fixtures_spec.lua: every fixture loads in the real LuaSnip and
-- yields the snippets it claims, so later specs can rely on them.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
local fx = T.fixtures
local ls = require("luasnip")
ls.setup({ loaders_store_source = true, enable_autosnippets = true })

local function triggers(ft, kind)
  local out = {}
  for _, s in ipairs(ls.get_snippets(ft, { type = kind or "snippets" }) or {}) do out[#out + 1] = s.trigger end
  table.sort(out)
  return out
end
local function has(list, x) return vim.tbl_contains(list, x) end

require("luasnip.loaders.from_vscode").load({ paths = { fx .. "/fx-vscode" } })
local md = triggers("markdown")
for _, trig in ipairs({ "fxbold", "fxb", "fxh", "fxdup", "b", "fxvars", "fxwslead", "fxwstrail", "fxbrackets",
  "fxendbracket", "fxdate", "fxuuid" }) do
  H.ok("fx-vscode markdown has " .. trig, has(md, trig))
end
H.eq("fx-vscode: fxdup twice", #vim.tbl_filter(function(x) return x == "fxdup" end, md), 2)
H.ok("fx-vscode: autotrigger entry filed as an autosnippet", has(triggers("markdown", "autosnippets"), "fx->"))
H.ok("fx-vscode: rmd shares markdown.json", has(triggers("rmd"), "fxh"))
H.ok("fx-vscode: global.json under all", has(triggers("all"), "fxdate"))
H.ok("fx-vscode: JSONC parsed", has(triggers("lua"), "fxfn"))

require("luasnip.loaders.from_lua").load({ paths = { fx .. "/fx-lua/luasnippets" } })
md = triggers("markdown")
for _, trig in ipairs({ "fxiff", "fxshow", "fx(%d)x", "fx(%a)y", "fxlow", "fxhigh", "fxhidden", "fxms1", "fxms2",
  "fxmsa", "fxmsb", "fxparen", "fxbracket", "fxalpha", "fxbeta", "fxmore" }) do
  H.ok("fx-lua markdown has " .. trig, has(md, trig))
end
H.eq("fx-lua: fxiff twice", #vim.tbl_filter(function(x) return x == "fxiff" end, md), 2)
H.ok("fx-lua: autosnippet table", has(triggers("markdown", "autosnippets"), ";fxa"))

vim.opt.rtp:append(fx .. "/fx-runtime")
require("fx_runtime").setup()
local tex = triggers("tex")
for _, trig in ipairs({ "fxrt1", "fxrt2", "fxrt3", "fxrttail" }) do H.ok("fx-runtime tex has " .. trig, has(tex, trig)) end
H.ok("fx-runtime: own filetype field files it under markdown", has(triggers("markdown"), "fxrtft") and not has(tex, "fxrtft"))
H.ok("fx-runtime: autosnippet", has(triggers("tex", "autosnippets"), ";fxrt"))

require("luasnip.loaders.from_lua").load({ paths = { fx .. "/fx-manifest/main", fx .. "/fx-manifest/extra" } })
H.ok("fx-manifest: main and extra load", has(triggers("markdown"), "fxmain") and has(triggers("markdown"), "fxextra"))

for v = 1, 4 do
  local ok, err = pcall(dofile, fx .. ("/fx-updatable/v%d/luasnippets/tex.lua"):format(v))
  H.ok(("fx-updatable v%d tex.lua compiles"):format(v), ok, err)
end
H.ok("fx-updatable v4 has no markdown.lua", vim.uv.fs_stat(fx .. "/fx-updatable/v4/luasnippets/markdown.lua") == nil)

require("luasnip.loaders.from_lua").load({ paths = { fx .. "/user/LuaSnip" } })
md = triggers("markdown")
for _, trig in ipairs({ "b", "fxprio", "fxumsa", "fxumsb", "fxuextra" }) do H.ok("user has " .. trig, has(md, trig)) end

H.done()
