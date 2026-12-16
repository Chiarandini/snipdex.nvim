-- Copy links (design §12.1, F-LINK): what replaces nothing.
local H = require("helpers")
local Cp = require("snipdex.copies")
local function kind(link)
  local p, why = Cp.parse_link(link)
  return p and p.kind or ("invalid: " .. tostring(why))
end
H.eq("a format-1 link", kind({ collection = "c", file = "f.lua", name = "n", hash = "x" }), "v1")
H.eq("with _ fields", kind({ collection = "c", file = "f.lua", name = "n", _note = "mine" }), "v1")
H.ok("an unknown field: invalid", kind({ collection = "c", file = "f.lua", name = "n", except = "tex" }):find("^invalid"))
H.ok("a link must name one snippet", kind({ collection = "c", file = "f.lua" }):find("^invalid"))
H.eq("an old-shape link", kind({ owner = "o", file = "LuaSnip/tex/a.lua", trigger = "t", nth = 2 }), "old")
H.ok("F8: owner mixed with format-1 fields is invalid, not widened",
  kind({ collection = "c", file = "f.lua", name = "n", owner = "o" }):find("^invalid"))
H.ok("F8: an old-shape link with an unknown field is invalid", kind({ owner = "o", file = "f.lua", except = "tex" }):find("^invalid"))
H.done()
