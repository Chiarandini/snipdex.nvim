-- State across loads and reloads (design §8.4, §9.2): F-APPLY, S42, S43,
-- S64, and the format's ft rule for one object filed under two filetypes.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
H.skip_unless(T.blink, "blink.cmp not installed")
local L = require("l2")
local ls = require("luasnip")

-- A plugin adding one snippet object to both tex and markdown (F-APPLY).
local twin = T.tmp .. "/plugins/fx-twin"
vim.fn.mkdir(twin .. "/lua", "p")
vim.fn.writefile({
  "local M = {}",
  "function M.setup()",
  "  local ls = require('luasnip')",
  "  local one = ls.snippet({ trig = 'fxtwin', name = 'twin' }, { ls.text_node('twin') })",
  "  ls.add_snippets(nil, { tex = { one }, markdown = { one } })",
  "end",
  "return M",
}, twin .. "/lua/fx_twin.lua")
-- A late root of yours, created after startup (S64).
local late = T.tmp .. "/late/LuaSnip"
local snipdex = L.start({
  plugins = { { name = "fx-twin", dir = twin } },
  host_defaults = function() return { { tier = "plugin", ft = "tex", state = "off" },
    { tier = "plugin", kind = "auto", state = "off" } } end,
})
package.path = twin .. "/lua/?.lua;" .. package.path
require("fx_twin").setup()

-- F-APPLY: the tex default turns the shared object off in tex only.
L.buf("markdown")
H.eq("F-APPLY: on in markdown", L.tab("fxtwin"), "twin")
L.buf("tex")
H.eq("F-APPLY: off in tex", L.tab("fxtwin"), "fxtwin")
vim.cmd("enew!")
vim.bo.filetype = "markdown"
ls.filetype_extend("markdown", { "tex" })
H.eq("F-APPLY: in markdown extended to tex, still on (its applying filetype is markdown)", L.tab("fxtwin"), "twin")
ls.filetype_set("markdown", { "markdown" })

-- S43: save a snippet file of yours twice.
local mine = T.tmp .. "/mine"
vim.fn.mkdir(mine, "p")
local function save(body)
  vim.fn.writefile({ 'local ls = require("luasnip")',
    ('return { ls.snippet({ trig = "fxsaved", name = "saved" }, { ls.text_node(%q) }) }'):format(body) }, mine .. "/markdown.lua")
end
save("v1")
snipdex.add_user_root({ path = mine })
L.buf("markdown")
H.eq("S43: loads", L.tab("fxsaved"), "v1")
L.set({ collection = "@user/mine", file = "markdown.lua", name = "saved" }, "off")
for _, b in ipairs({ "v2", "v3" }) do
  save(b)
  require("luasnip.loaders").reload_file(vim.uv.fs_realpath(mine) .. "/markdown.lua")
end
vim.wait(50)
local n = 0
for _, s in ipairs(ls.get_snippets("markdown")) do
  if s.trigger == "fxsaved" and require("snipdex.intake").alive(s) then n = n + 1 end
end
H.eq("S43: one instance after two saves", n, 1)
H.eq("S43: its record still resolves", require("snipdex.identity").resolve({ collection = "@user/mine",
  file = "markdown.lua", name = "saved" }).status, "resolved")
H.eq("S43: and still applies", L.tab("fxsaved"), "fxsaved")
L.set({ collection = "@user/mine", file = "markdown.lua", name = "saved" }, "on")
H.eq("S43: the current body expands", L.tab("fxsaved"), "v3")

-- S42: ls.cleanup(), then markdown and tex again.
L.set({ collection = "fx-vscode", file = "snippets/markdown.json", name = "Heading" }, "off")
L.buf("markdown")
-- Runtime packs are not re-registered after cleanup (§8.4): they come
-- back when they add again.
local before_cleanup = vim.tbl_filter(function(l) return l ~= "fxrtft" and l ~= "fxtwin" end, L.menu("fx"))
table.sort(before_cleanup)
ls.cleanup()
vim.wait(300, function() return #(ls.get_snippets("markdown") or {}) > 0 end)
vim.wait(50)
L.buf("markdown")
local labels = L.menu("fx")
table.sort(labels)
H.eq("S42: snippets reload, none listed twice: the same menu as before", labels, before_cleanup)
H.eq("S42: a switched-off snippet stays off", L.tab("fxh"), "fxh")
local r = L.set({ collection = "fx-vscode", file = "snippets/markdown.json", name = "Bold text" }, "off")
H.ok("S42: switching one off still works", r.saved and L.tab("fxbold") == "fxbold")
H.eq("S42: the runtime pack's records read pending until it adds again",
  require("snipdex.identity").resolve({ collection = "fx-runtime", name = "runtime one" }).status, "pending")
L.buf("tex")
local tex_alive = 0
for _, sn in ipairs(ls.get_snippets("tex") or {}) do
  if require("snipdex.intake").alive(sn) then tex_alive = tex_alive + 1 end
end
H.ok("S42: tex reloads too", tex_alive > 0 and #snipdex.snippets({ ft = "tex" }) > 0, tex_alive)

-- S64: a root created after startup, then ls.cleanup(), then an edit.
snipdex.add_user_root({ path = late, label = "late" })
vim.fn.mkdir(late .. "/markdown", "p")
local function edit(body)
  vim.fn.writefile({ 'local ls = require("luasnip")',
    ('return { ls.snippet({ trig = "fxlate" }, { ls.text_node(%q) }) }'):format(body) }, late .. "/markdown/a.lua")
end
edit("one")
vim.cmd("edit " .. late .. "/markdown/a.lua")
vim.cmd("silent write")
vim.wait(500, function()
  for _, s in ipairs(ls.get_snippets("markdown")) do if s.trigger == "fxlate" then return true end end
end)
ls.cleanup()
vim.wait(300, function() return #(ls.get_snippets("markdown") or {}) > 0 end)
edit("two")
vim.cmd("edit! " .. late .. "/markdown/a.lua")
vim.cmd("silent write")
vim.wait(500)
L.buf("markdown")
H.eq("S64: no snippet listed twice: one in the menu", #vim.tbl_filter(function(l) return l == "fxlate" end, L.menu("fx")), 1)
H.eq("S64: one row", #vim.tbl_filter(function(r) return vim.tbl_contains(r.triggers, "fxlate") end,
  snipdex.snippets({ win = 0 })), 1)
H.eq("S64: Tab expands the current body", L.tab("fxlate"), "two")
H.done()
