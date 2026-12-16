-- L1: snipdex.manifest (design §6.3)
local H = require("helpers")
local M = require("snipdex.manifest")
local function parse(t) return M.parse(vim.json.encode(t)) end
local m = parse({ version = 1, name = "pkg", collections = {
  { format = "lua", path = "LuaSnip" },
  { id = "extra", format = "lua", path = "snippets/extra", default = "off", unknown = 1 },
} })
H.eq("name", m.name, "pkg")
H.eq("two entries", #m.entries, 2)
H.eq("main entry has no id", m.entries[1].id, nil)
H.eq("default defaults to on", m.entries[1].default, "on")
H.eq("unknown fields ignored", m.entries[2].default, "off")
local _, why = parse({ collections = {} })
H.ok("a missing version skips the plugin", why == "no version")
_, why = parse({ version = 2, collections = {} })
H.ok("an unknown version skips the plugin", why and why:find("unknown version"))
_, why = M.parse("{ not json")
H.ok("malformed skips the plugin", why and why:find("malformed"))
m = parse({ version = 1, collections = {
  { format = "lua", path = "a" },
  { format = "lua", path = "b" },                  -- a second entry without id
  { id = "x", format = "toml", path = "c" },       -- unknown format
  { id = "y", format = "lua", path = "../out" },   -- bad path
  { id = "z", format = "lua", path = "/abs" },     -- bad path
  { id = "w/slash", format = "lua", path = "d" },  -- bad id
  { id = "v", format = "lua", path = "e", default = "maybe" },
  { id = "u", format = "lua", path = "a/sub" },    -- overlaps a
  { id = "t", format = "vscode", path = "f" },
  { id = "t", format = "lua", path = "g" },        -- duplicate id
} })
H.eq("only the good entries survive", vim.tbl_map(function(e) return e.id or "<main>" end, m.entries), { "<main>", "t" })
H.eq("each bad entry is noted", #m.notes, 8)
m = parse({ version = 1, name = "bad name!", collections = { { format = "vscode", path = "." } } })
H.eq("a bad name falls back to the install name", m.name, nil)
H.eq("path . is allowed", m.entries[1].path, ".")

-- Review fixes (2026-12-15): paths, one id-less entry per format, skipped ids.
local function entries(m) return vim.tbl_map(function(e) return (e.id or "-") .. ":" .. e.format .. ":" .. e.path end, m.entries) end
local m2 = M.parse(vim.json.encode({ version = 1, collections = {
  { format = "lua", path = "~/x" },
  { format = "lua", path = "$HOME/x", id = "env" },
} }))
H.eq("a ~ path is refused; a $ path is taken literally", entries(m2), { "env:lua:$HOME/x" })
local m3 = M.parse(vim.json.encode({ version = 1, collections = {
  { format = "vscode", path = "." },
  { format = "lua", path = "luasnippets" },
  { format = "lua", path = "more" },
  { format = "lua", path = "extra", id = "extra" },
  { format = "vscode", path = "snips", id = "vs" },
} }))
H.eq("one id-less entry per format; overlaps judged within a format", entries(m3),
  { "-:vscode:.", "-:lua:luasnippets", "extra:lua:extra" })
H.ok("the second id-less lua entry and the vscode entry under . are noted",
  #vim.tbl_filter(function(n) return n:find("second entry without id", 1, true) end, m3.notes) == 1
  and #vim.tbl_filter(function(n) return n:find("overlaps", 1, true) end, m3.notes) == 1)
local m4 = M.parse(vim.json.encode({ version = 1, collections = {
  { format = "vscode", path = "." }, { format = "lua", path = "luasnippets", default = "off" } } }))
H.eq("the main collection's entries must agree on default", entries(m4), { "-:vscode:." })
local m5 = M.parse(vim.json.encode({ version = 1, collections = {
  { format = "snipmate", path = "s", id = "later" }, { format = "lua", path = "l" } } }))
H.eq("an entry in a format this snipdex does not know: its id is kept for pending", m5.skipped_ids, { "later" })
H.done()
