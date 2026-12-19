-- summary() (the host's collection card, §15.4) and collections() with
-- counts: what a collection is, what of it applies in a context, what has
-- loaded, the user's records and copies touching it, and health's notes.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
local C = require("corpus")
local ls = require("luasnip")
ls.setup({ loaders_store_source = true, enable_autosnippets = true })

local policy = T.tmp .. "/policy.json"
vim.fn.writefile({ "{", '  "version": 1,', '  "records": [',
  '{"collection":"fx-vscode","file":"snippets/markdown.json","name":"Heading","state":"off"}',
  "  ]", "}" }, policy)
C.stub_port(C.plugins())
local snipdex = require("snipdex")
snipdex.setup({ user_root = T.fixtures .. "/user/LuaSnip", policy_file = policy })
assert(snipdex.attach())
vim.cmd("enew")
vim.bo.filetype = "markdown"
snipdex.load(nil, "markdown")

local s = snipdex.summary("fx-vscode", { win = 0 })
H.ok("a summary for fx-vscode", s ~= nil)
H.eq("what it is", { s.tier, s.provenance, s.formats, s.file_count }, { "plugin", "convention", { "vscode" }, 3 })
H.eq("the filetypes its files serve", s.ft_count, 5)
local n = #snipdex.snippets({ win = 0 }, { collection = "fx-vscode" })
H.eq("here: as many as its rows in the window", s.here.count, n)
H.eq("here: its autosnippet", s.here.auto, 1)
H.eq("here: the switched-off Heading and the shadowed b are not on", s.here.not_on, 2)
H.eq("here: shadowed by your b", s.here.shadowed, 1)
local md
for _, f in ipairs(s.here.files) do if f.file == "snippets/markdown.json" then md = f end end
H.eq("by file, with examples in file order, at most 8", md and { md.count, md.examples[1], md.examples[2], #md.examples },
  { 11, "fxb/fxbold", "fxh", 8 })
H.eq("the record naming it, with its line", s.records[1] and { s.records[1].name, s.records[1].line }, { "Heading", 4 })
H.ok("loaded so far, by filetype", vim.iter(s.loaded_fts):any(function(x) return x.ft == "markdown" and x.count > 0 end),
  vim.inspect(s.loaded_fts))
H.eq("no copies of it", #s.copies, 0)

local u = snipdex.summary("@user", { win = 0 }, { examples = 2 })
H.eq("yours: tier and root", { u.tier, #u.roots }, { "user", 1 })
H.ok("examples capped", vim.iter(u.here.files):all(function(f) return #f.examples <= 2 end))
H.eq("no such collection", snipdex.summary("nope", { win = 0 }), nil)

local counts = {}
for _, c in ipairs(snipdex.collections({ win = 0 }, { counts = true })) do counts[c.id] = c.here end
H.eq("collections() with counts: here per collection", counts["fx-vscode"], n)
H.eq("a collection that does not apply here counts none", counts["fx-manifest/extra"], 0)
H.done()
