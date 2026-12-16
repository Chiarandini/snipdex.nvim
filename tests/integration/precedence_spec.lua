-- Precedence and shadowing (design §10), repeats (§10.3), author-hidden
-- snippets and the host's item filter (§11.1): the matrix's precedence
-- and shadowing rows, S28/S41, S33, S46, S47, S57, S71.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
H.skip_unless(T.blink, "blink.cmp not installed")
local fx = T.fixtures
local L = require("l2")
local ls = require("luasnip")

-- A plugin colliding with fx-lua's triggers (fx-lua is promoted to curated).
local collide = T.tmp .. "/plugins/fx-collide"
vim.fn.mkdir(collide .. "/luasnippets", "p")
vim.fn.writefile({
  'local ls = require("luasnip")',
  "local s, t = ls.snippet, ls.text_node",
  "return {",
  '  s({ trig = "fxlow", priority = 9999 }, { t("collide low") }),',
  '  s({ trig = "fxhidden" }, { t("collide hidden") }),',
  '  s({ trig = "fxshow" }, { t("collide show") }),',
  '  s({ trig = "fxiff" }, { t("collide iff") }),',
  '  s({ trig = "fxsolo" }, { t("solo") }),',
  "}",
}, collide .. "/luasnippets/markdown.lua")
local snipdex = L.start({ plugins = { { name = "fx-collide", dir = collide } },
  host_config = { tiers = { ["fx-lua"] = "curated" } } })
L.buf("markdown")

local function count(label)
  local n = 0
  for _, l in ipairs(L.menu("fx")) do if l == label then n = n + 1 end end
  return n
end

-- Precedence by tier (§10.1).
H.eq("S33: your b beats a plugin b with priority 5000", L.tab("x b"), "x ****")
H.eq("a promoted collection's priority 100 beats a plugin's 9999 on Tab", L.tab("fxlow"), "low")
local function prio(trig, collection)
  for _, s in ipairs(ls.get_snippets("markdown")) do
    local info = require("snipdex.intake").info(s)
    if s.trigger == trig and info and info.collection == collection then return s.priority end
  end
end
H.eq("offsets: curated 100 -> 10100, plugin 9999 stays, curated 5000 -> 15000",
  { prio("fxlow", "fx-lua"), prio("fxlow", "fx-collide"), prio("fxhigh", "fx-lua") }, { 10100, 9999, 15000 })

-- Shadowing (§10.2).
local low = L.row("fxlow", nil)
local rows = vim.tbl_filter(function(r) return vim.tbl_contains(r.triggers, "fxlow") end,
  snipdex.snippets({ win = 0 }))
local shadowed = vim.tbl_filter(function(r) return r.collection == "fx-collide" end, rows)[1]
H.eq("the plugin's fxlow is shadowed by the curated one", { shadowed.state, shadowed.shadowed_by.collection },
  { "shadowed", "fx-lua" })
H.eq("and the menu lists one fxlow", count("fxlow"), 1)
local hidden_rows = vim.tbl_filter(function(r) return vim.tbl_contains(r.triggers, "fxhidden") end, snipdex.snippets({ win = 0 }))
local hc = vim.tbl_filter(function(r) return r.collection == "fx-collide" end, hidden_rows)[1]
H.eq("never shadowed by an author-hidden winner", hc.state, "on")
local sc = vim.tbl_filter(function(r) return r.collection == "fx-collide" end,
  vim.tbl_filter(function(r) return vim.tbl_contains(r.triggers, "fxshow") end, snipdex.snippets({ win = 0 })))[1]
H.eq("never shadowed by a winner with its own show_condition", sc.state, "on")
local ic = vim.tbl_filter(function(r) return r.collection == "fx-collide" end,
  vim.tbl_filter(function(r) return vim.tbl_contains(r.triggers, "fxiff") end, snipdex.snippets({ win = 0 })))[1]
H.ok("a conditional winner leaves it on, may lose (S27)", ic.state == "on" and ic.may_lose_to ~= nil, vim.inspect(ic))
H.eq("where no condition holds, the plugin's fxiff expands", L.tab("x fxiff"), "x collide iff")
H.eq("where yours holds, yours expands", L.tab("! fxiff"), "! mine")

-- Repeats (§10.3): `all` and markdown, offered once (S28/S41).
H.eq("S41: an `all` snippet is offered once in markdown", count("fxdate"), 1)

-- S46: author-hidden: expands, not in the menu, <C-y> writes nothing.
H.eq("S46: an author-hidden snippet expands", L.tab("fxhidden"), "hidden")
H.eq("S46: and is not in the menu", count("fxhidden"), 1) -- fx-collide's only
local hrow = vim.tbl_filter(function(r) return r.collection == "fx-lua" end, hidden_rows)[1]
H.eq("S46: its row reads hidden", hrow.state, "hidden")
local r = L.set(hrow.id, "on")
H.ok("S46: <C-y> answers already on, its author hides it", r.results[1].already == "on" and r.results[1].hidden, vim.inspect(r))
H.eq("S46: nothing written", L.policy(), nil)

-- S57: blink's use_show_condition off; the host's filter drops what snipdex hides.
L.set({ collection = "fx-vscode", file = "snippets/markdown.json", name = "Heading" }, "off")
local raw = L.menu("fx", { use_show_condition = false })
H.ok("S57: without show_condition blink would list it", vim.tbl_contains(raw, "fxh"))
local filtered = {}
for _, it in ipairs(L.last_items) do
  if snipdex.visible_id(it.data.snip_id, 0) then filtered[#filtered + 1] = it.label end
end
H.ok("S57: visible_id drops it, so it cannot be accepted", not vim.tbl_contains(filtered, "fxh")
  and vim.tbl_contains(filtered, "fxdate"))
local ids = vim.tbl_map(function(it) return it.data.snip_id end, L.last_items)
H.eq("visible_ids answers as visible_id does, item for item", snipdex.visible_ids(ids, 0),
  vim.tbl_map(function(id) return snipdex.visible_id(id, 0) end, ids))

-- S47: a leftover registration of fx-vscode in your config.
require("luasnip.loaders.from_vscode").lazy_load({ paths = { fx .. "/fx-vscode" } })
vim.wait(50) -- LuasnipSnippetsAdded, which resets blink's cache, fires a tick late
H.eq("S47: each fx-vscode snippet is offered once", { count("fxbold"), count("fxdate"), count("fxdup") }, { 1, 1, 2 })
H.eq("S47: a switched-off one stays off on Tab", L.tab("fxh"), "fxh")

-- S47 again, with a leftover that LuaSnip does not collapse: the same file
-- loaded standalone (for `all`, under another key), so two live instances
-- of each snippet apply and §10.3 keeps one.
require("luasnip.loaders.from_vscode").load_standalone({ path = fx .. "/fx-vscode/snippets/markdown.json" })
vim.wait(50)
local live = 0
for _, ft in ipairs({ "markdown", "all" }) do
  for _, sn in ipairs(ls.get_snippets(ft) or {}) do
    if sn.trigger == "fxbold" and require("snipdex.intake").alive(sn) then live = live + 1 end
  end
end
H.ok("S47: two live instances of fxbold apply (a real repeat)", live >= 2, live)
H.eq("S47: offered once", count("fxbold"), 1)
H.eq("S47: Tab expands it once", L.tab("fxbold"), "****")

-- S71: then ls.cleanup(); duplicates born invalidated still obey.
ls.cleanup()
vim.wait(300, function() return #(ls.get_snippets("markdown") or {}) > 0 end)
vim.wait(50)
L.buf("markdown")
H.eq("S71: nothing listed twice", { count("fxbold"), count("fxdate") }, { 1, 1 })
H.eq("S71: the switched-off snippet stays off on Tab", L.tab("fxh"), "fxh")
H.eq("S71: others expand", L.tab("fxbold"), "****")
H.done()
