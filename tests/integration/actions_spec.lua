-- Actions (design §9.3) and the matrix's level rows, through the API as
-- the picker's keys call it: S05-S07, S24, S36, S54, S58, S60, S61, S63,
-- S68-S70, S76, and a collection on for one filetype with the gate
-- unaffected. NoetherVim-style defaults with tex as the curated filetype.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
H.skip_unless(T.blink, "blink.cmp not installed")
local L = require("l2")
local P = require("snipdex.policy")
local function defaults(_, host)
  local third = (host or {}).third_party or {}
  local out = {}
  if not third.autosnippets then out[#out + 1] = { tier = "plugin", kind = "auto", state = "off" } end
  if not third.on_curated_filetypes then out[#out + 1] = { tier = "plugin", ft = "tex", state = "off" } end
  return out
end
local snipdex = L.start({ host_defaults = defaults })
local EMPTY = '{\n  "version": 1,\n  "migrated": [],\n  "records": []\n}\n'
local function reset(text)
  local fd = assert(io.open(L.policy_path, "wb"))
  fd:write(text or EMPTY)
  fd:close()
  snipdex.reread()
end
local function policy() return L.policy() or EMPTY end
local DATE = { collection = "fx-vscode", file = "snippets/global.json", name = "Date" }
local HEADING = { collection = "fx-vscode", file = "snippets/markdown.json", name = "Heading" }
local MDFILE = { collection = "fx-vscode", file = "snippets/markdown.json" }
local FXV = { collection = "fx-vscode" }
local function offered_in(ft, label) L.buf(ft) return L.offered("fx", label) end
local function expands_in(ft, trig, out) L.buf(ft) return L.tab(trig) == out end

-- Defaults: plugin snippets off in tex, on elsewhere; autosnippets held.
H.ok("defaults: a plugin snippet is on in markdown", offered_in("markdown", "fxdate"))
H.ok("defaults: and off in tex (D2)", not offered_in("tex", "fxdate"))
L.buf("tex")
H.eq("defaults: its tex row reads off, default·tex", { L.row("fxdate").state, L.row("fxdate").reason },
  { "off", "default\194\183tex" })
L.buf("markdown")
H.eq("S63: a JSON autotrigger entry is held by the gate", L.type("fx->"), "fx->")
H.eq("S63: its row reads off, held", { L.row("fx->").state, L.row("fx->").reason }, { "off", "held" })

-- S06: <C-x> then <C-y> on an `all` snippet in markdown.
reset()
L.buf("markdown")
local r = L.set(DATE, "off")
H.eq("S06: one record, no ft", r.results[1].written, { { collection = "fx-vscode", file = "snippets/global.json",
  name = "Date", state = "off" } })
H.eq("S06: reach in words", r.results[1].reach.text, "off everywhere")
L.set(DATE, "on")
H.eq("S06: the policy file is byte-identical", policy(), EMPTY)
H.ok("S06: date still absent in tex buffers", not offered_in("tex", "fxdate"))

-- S07: file off, then one snippet in it on; file on, file off again.
reset()
L.buf("markdown")
L.set(MDFILE, "off")
H.ok("S07: the file's snippets are off", not L.offered("fx", "fxh") and not L.offered("fx", "fxdup"))
r = L.set(HEADING, "on")
H.eq("S07: one snippet back on: an entry record", #r.results[1].written, 1)
H.ok("S07: only that snippet expands", L.tab("fxh") == "# " and L.tab("fxdup") == "fxdup")
local after_one = policy()
r = L.set(MDFILE, "on")
H.eq("S07: file on removes the file record only", #r.results[1].removed, 1)
r = L.set(MDFILE, "off")
H.eq("S07: file on then off is byte-identical, the snippet's record kept", policy(), after_one)

-- S24: an unnamed snippet is refused, with its file offered.
L.buf("markdown")
local unnamed = L.row("fxsame")
r = L.set(unnamed.id, "off")
H.eq("S24: refused with its cause", { r.results[1].refused, r.results[1].cause },
  { "unnamed", "a trigger that repeats with no usable lines" })
H.eq("S24: its file is offered", r.results[1].alternative, { collection = "fx-lua", file = "markdown/more.lua" })

-- S36: on in tex; then off and on in markdown.
reset()
L.buf("tex")
r = L.set(DATE, "on")
H.eq("S36: on in tex writes ft = tex (D7)", r.results[1].written,
  { { collection = "fx-vscode", file = "snippets/global.json", name = "Date", ft = "tex", state = "on" } })
H.eq("S36: reach", r.results[1].reach.text, "on in tex only")
H.ok("S36: offered in tex", L.offered("fx", "fxdate"))
L.buf("markdown")
r = L.set(DATE, "off")
H.eq("S36: off in markdown names the tex choice", r.results[1].still_differs,
  { { collection = "fx-vscode", file = "snippets/global.json", name = "Date", ft = "tex", state = "on" } })
H.ok("S36: still on in tex", offered_in("tex", "fxdate"))
L.buf("markdown")
L.set(DATE, "on")
H.ok("S36: on in tex throughout", offered_in("tex", "fxdate"))

-- S68: off in markdown, then <C-x> in tex where the row reads off · you.
reset()
L.buf("markdown")
L.set(DATE, "off")
L.buf("tex")
H.eq("S68: the tex row reads off, you", { L.row("fxdate").state, L.row("fxdate").reason }, { "off", "you" })
local text = policy()
r = L.set(DATE, "off")
H.eq("S68: answered already off here", r.results[1].already, "off")
H.eq("S68: nothing changed", policy(), text)
H.ok("S68: off in markdown still", not offered_in("markdown", "fxdate"))

-- S69: from {date, ft=tex, on}, tex and markdown rows off, in both orders.
local start = P.encode({ records = { assert(P.validate({ collection = "fx-vscode", file = "snippets/global.json",
  name = "Date", ft = "tex", state = "on" })) } })
local function both(order)
  reset(start)
  local items = {}
  for _, ft in ipairs(order) do items[#items + 1] = { selector = DATE, ctx = { ft = ft } } end
  snipdex.set(items, "off")
  return policy()
end
local a, b = both({ "tex", "markdown" }), both({ "markdown", "tex" })
H.eq("S69: the same policy file in either order", a, b)
H.ok("S69: date off everywhere", a:find('"name":"Date","state":"off"', 1, true) ~= nil and not a:find("tex", 1, true), a)

-- S58: entry off, collection off, collection on.
reset()
L.buf("markdown")
L.set(HEADING, "off")
L.set(FXV, "off")
H.ok("S58: the collection is off", not L.offered("fx", "fxdate"))
r = L.set(FXV, "on")
H.ok("S58: the entry record stays", policy():find('"name":"Heading","state":"off"', 1, true) ~= nil)
H.ok("S58: and h1 stays off", L.tab("fxh") == "fxh" and L.offered("fx", "fxdate"))
H.eq("S58: the result names it", r.results[1].still_differs, { vim.tbl_extend("force", HEADING, { state = "off" }) })

-- S61: file off, collection off, collection on.
reset()
L.buf("markdown")
L.set(MDFILE, "off")
local before_coll = policy()
L.set(FXV, "off")
L.set(FXV, "on")
H.eq("S61: after on, the file equals the one before off", policy(), before_coll)
H.ok("S61: the file record survives", before_coll:find('"file":"snippets/markdown.json","state":"off"', 1, true) ~= nil)
H.ok("S61: fx-vscode stays off in tex", not offered_in("tex", "fxdate"))

-- S70: file off then on; its autosnippet never fires.
reset()
L.buf("markdown")
L.set(MDFILE, "off")
H.eq("S70: off: the autosnippet does not fire", L.type("fx->"), "fx->")
L.set(MDFILE, "on")
H.eq("S70: file on does not open the gate", L.type("fx->"), "fx->")
H.eq("S70: the policy file returns to its starting bytes", policy(), EMPTY)

-- S76 / the gate from the collections view: on+auto.
reset()
L.buf("markdown")
r = L.set({ collection = "fx-vscode", kind = "auto" }, "on")
H.eq("S76: one gate record without ft", r.results[1].written, { { collection = "fx-vscode", kind = "auto", state = "on" } })
H.eq("S76: the autosnippet fires", L.type("fx->"), "→")
L.set({ collection = "fx-vscode", kind = "auto" }, "off")
H.eq("on+auto back to on: it stops", L.type("fx->"), "fx->")
H.eq("and the file is back", policy(), EMPTY)

-- A collection on for one filetype, the gate unaffected (fx-runtime in tex).
reset()
L.buf("markdown")
r = snipdex.set({ { selector = { collection = "fx-runtime", ft = "tex" }, ctx = { ft = "tex" } } }, "on")
H.eq("on for tex: written with that ft", r.results[1].written, { { collection = "fx-runtime", ft = "tex", state = "on" } })
L.buf("tex")
H.eq("its snippets expand in tex", L.tab("fxrt1"), "one")
H.eq("its autosnippet stays held", L.type(";fxrt"), ";fxrt")

-- A collection with no members here: choose a filetype.
L.buf("python")
r = L.set({ collection = "fx-runtime" }, "off")
H.eq("no members here: asked for one of its filetypes (fxrtft files itself under markdown)", { r.results[1].refused, r.results[1].fts }, { "choose_ft", { "markdown", "tex" } })

-- S54: an ms() of yours off: both aliases; survives a restart.
reset()
L.buf("markdown")
local ms = L.row("fxumsa")
local msr = L.set(ms.id, "off")
H.eq("S54: an entry record is written for the ms()", msr.results[1].written,
  { { collection = "@user", file = "markdown.lua", name = "user multi", hint = { trigger = "fxumsa", nth = 1 }, state = "off" } })
H.ok("S54: both aliases off", L.tab("fxumsa") == "fxumsa" and L.tab("fxumsb") == "fxumsb")
local out = L.child([[local L = ... L.buf("markdown") return L.tab("fxumsa") .. "|" .. L.tab("fxumsb")]])
H.eq("S54: after a restart", out, "fxumsa|fxumsb")

-- S60: three rows from different filetypes, one unnamed; one write.
reset()
local writes = 0
local orig_write = P.write_text
P.write_text = function(...) writes = writes + 1 return orig_write(...) end
L.buf("markdown")
-- Two rows that are on, from different filetypes (markdown, rmd), each
-- judged in its own context, and an unnamed one.
local VARS = { collection = "fx-vscode", file = "snippets/markdown.json", name = "Vars" }
r = snipdex.set({
  { selector = HEADING, ctx = { ft = "markdown" } },
  { selector = VARS, ctx = { ft = "rmd" } },
  { selector = unnamed.id, ctx = { ft = "markdown" } },
}, "off")
P.write_text = orig_write
H.eq("S60: two switched, each a record; the unnamed refused alone",
  { #r.results[1].written, #r.results[2].written, r.results[3].refused }, { 1, 1, "unnamed" })
L.buf("rmd")
H.eq("S60: the rmd row is off in rmd", L.tab("fxvars"), "fxvars")
H.eq("S60: one write", writes, 1)
H.done()
