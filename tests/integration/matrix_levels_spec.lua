-- The acceptance matrix (design §21.3), level and precedence rows, cell by
-- cell over the source columns: user Lua, curated Lua, plugin JSON
-- single-prefix, plugin JSON multi-prefix, plugin runtime. N/A cells say why.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
H.skip_unless(T.blink, "blink.cmp not installed")
local L = require("l2")
local ls = require("luasnip")
local snipdex = L.start()
local EMPTY = '{\n  "version": 1,\n  "migrated": [],\n  "records": []\n}\n'
local function reset()
  local fd = assert(io.open(L.policy_path, "wb"))
  fd:write(EMPTY)
  fd:close()
  snipdex.reread()
end

local cols = {
  user = { ft = "markdown", file = { collection = "@user", file = "markdown.lua" }, coll = "@user",
    trig = "fxprio", out = "user low priority", sibling = "fxumsa", sibling_out = "um",
    entry = { collection = "@user", file = "markdown.lua", name = "fxprio", hint = { trigger = "fxprio", nth = 1 } } },
  curated = { ft = "markdown", file = { collection = "fx-manifest", file = "markdown.lua" }, coll = "fx-manifest",
    trig = "fxmain", out = "main",
    entry = { collection = "fx-manifest", file = "markdown.lua", name = "fxmain", hint = { trigger = "fxmain", nth = 1 } } },
  single = { ft = "markdown", file = { collection = "fx-vscode", file = "snippets/markdown.json" }, coll = "fx-vscode",
    trig = "fxh", out = "# ", sibling = "fxbrackets", sibling_out = "a]]b]=]c",
    entry = { collection = "fx-vscode", file = "snippets/markdown.json", name = "Heading" } },
  multi = { ft = "markdown", file = { collection = "fx-vscode", file = "snippets/markdown.json" }, coll = "fx-vscode",
    trig = "fxb", also = "fxbold", out = "****", sibling = "fxh", sibling_out = "# ",
    entry = { collection = "fx-vscode", file = "snippets/markdown.json", name = "Bold text" } },
  runtime = { ft = "tex", coll = "fx-runtime", trig = "fxrt1", out = "one", sibling = "fxrttail", sibling_out = "tail",
    entry = { collection = "fx-runtime", name = "runtime one" } },
}
local order = { "user", "curated", "single", "multi", "runtime" }

-- Row: file off, then one snippet on.
for _, k in ipairs(order) do
  local c = cols[k]
  local tag = "[file off, one on: " .. k .. "] "
  if not c.file then
    H.note("%sN/A: a runtime collection has no files", tag)
  else
    reset()
    L.buf(c.ft)
    L.set(c.file, "off")
    H.eq(tag .. "the file is off", L.tab(c.trig), c.trig)
    L.set(c.entry, "on")
    H.eq(tag .. "the one snippet expands", L.tab(c.trig), c.out)
    if c.also then H.eq(tag .. "with its other alias", L.tab(c.also), c.out) end
    if c.sibling then H.eq(tag .. "its sibling stays off", L.tab(c.sibling), c.sibling) end
  end
end

-- Row: collection off and on; on for one filetype, the gate unaffected.
for _, k in ipairs(order) do
  local c = cols[k]
  local tag = "[collection: " .. k .. "] "
  reset()
  L.buf(c.ft)
  L.set({ collection = c.coll }, "off")
  H.eq(tag .. "off", L.tab(c.trig), c.trig)
  L.set({ collection = c.coll }, "on")
  H.eq(tag .. "on", L.tab(c.trig), c.out)
  H.eq(tag .. "the round trip leaves the file empty", L.policy(), EMPTY)
  local r = snipdex.set({ { selector = { collection = c.coll }, ctx = { win = 0 } } }, "off")
  local r2 = snipdex.set({ { selector = { collection = c.coll, ft = c.ft }, ctx = { ft = c.ft } } }, "on")
  H.eq(tag .. "on for " .. c.ft .. " only", { L.tab(c.trig), r2.results[1].written[1].ft }, { c.out, c.ft })
end
reset()
L.buf("tex")
snipdex.set({ { selector = { collection = "fx-runtime", ft = "tex" }, ctx = { ft = "tex" } } }, "on")
H.eq("[collection: runtime] on for tex leaves its autosnippet's gate alone (on here: no gate default)",
  L.type(";fxrt"), "auto")
H.note("[collection] the gate with defaults is covered by actions_spec (S63, S70, S76) and gate_spec (S34)")

-- Row: precedence by tier, including priority 5000 and a promoted collection.
local function prio(ft, trig, collection)
  for _, kind in ipairs({ "snippets", "autosnippets" }) do
    for _, s in ipairs(ls.get_snippets(ft, { type = kind })) do
      local info = require("snipdex.intake").info(s)
      if s.trigger == trig and info and info.collection == collection then return s.priority end
    end
  end
end
H.eq("[precedence] user 1000 -> 21000, user 500 -> 20500", { prio("markdown", "b", "@user"), prio("markdown", "fxprio", "@user") },
  { 21000, 20500 })
H.eq("[precedence] curated 1000 -> 11000", prio("markdown", "fxmain", "fx-manifest"), 11000)
H.eq("[precedence] plugin JSON single-prefix with luasnip.priority 5000 stays 5000", prio("markdown", "b", "fx-vscode"), 5000)
H.eq("[precedence] plugin JSON multi-prefix: both aliases 1000", { prio("markdown", "fxb", "fx-vscode"),
  prio("markdown", "fxbold", "fx-vscode") }, { 1000, 1000 })
H.eq("[precedence] plugin runtime with default_priority 0: 1", prio("tex", "fxrt1", "fx-runtime"), 1)
L.buf("markdown")
H.eq("[precedence] on Tab, your b over the plugin's 5000 b", L.tab("x b"), "x ****")
H.note("[precedence] a promoted collection is covered by precedence_spec")

-- Row: shadowed; never by a conditional or menu-hidden winner; may lose.
-- Your runtime adds collide with each plugin column's trigger.
ls.add_snippets("markdown", { ls.snippet({ trig = "fxbold", name = "my bold" }, { ls.text_node("MINE") }),
  ls.snippet({ trig = "fxmain", name = "my main" }, { ls.text_node("MINE") }) })
ls.add_snippets("tex", { ls.snippet({ trig = "fxrt1", name = "my rt1" }, { ls.text_node("MINE") }) })
vim.wait(50)
local function row_of(ft, trig, collection)
  for _, r in ipairs(snipdex.snippets({ ft = ft })) do
    if r.collection == collection and vim.tbl_contains(r.triggers, trig) then return r end
  end
end
H.note("[shadowed: user] N/A: nothing outranks your tier")
H.eq("[shadowed: curated] by your snippet", row_of("markdown", "fxmain", "fx-manifest").state, "shadowed")
H.eq("[shadowed: plugin JSON single-prefix] the 5000 b by your b", row_of("markdown", "b", "fx-vscode").state, "shadowed")
local multi = row_of("markdown", "fxbold", "fx-vscode")
H.eq("[shadowed: plugin JSON multi-prefix] one alias shadowed: the row stays on and names it",
  { multi.state, multi.shadowed_aliases and multi.shadowed_aliases[1].trigger }, { "on", "fxbold" })
L.buf("markdown")
H.eq("[shadowed: multi] the unshadowed alias still expands", L.tab("fxb"), "****")
H.eq("[shadowed: plugin runtime] by your snippet", row_of("tex", "fxrt1", "fx-runtime").state, "shadowed")
H.note("[shadowed] conditional and menu-hidden winners, and may-lose, are covered by precedence_spec")
H.done()
