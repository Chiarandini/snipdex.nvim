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
H.done()
