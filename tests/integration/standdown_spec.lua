-- Stand-down (design §8.2): when an attach check fails, snipdex applies no
-- state and still loads every collection.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
local C = require("corpus")
local ls = require("luasnip")
ls.setup({ loaders_store_source = true })
local sc = require("luasnip.session.snippet_collection")
local orig = sc.add_snippets
sc.add_snippets = function(snippets, opts, _extra) return orig(snippets, opts) end -- three parameters

C.stub_port(C.plugins())
local snipdex = require("snipdex")
snipdex.setup({ user_root = T.fixtures .. "/user/LuaSnip" })
local ok, why = snipdex.attach()
H.ok("attach reports standing down", not ok and type(why) == "string" and why:find("parameters", 1, true), why)
snipdex.load(nil, "markdown")
local b
for _, s in ipairs(ls.get_snippets("markdown") or {}) do
  if s.trigger == "b" and rawget(s, "name") == "bold" then b = s end
end
H.ok("collections still load", b ~= nil)
H.eq("no tier offset is applied", b and b.priority, nil)
H.eq("audit says why", snipdex.audit().checks.stood_down, why)
H.done()
