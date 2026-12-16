-- Orphaned records are named once per session as they are found (§9.6):
-- one `orphaned` notice with `records = true` whose items are the new
-- ones; a second load says nothing; after the record is forgotten, a new
-- session says nothing either.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
local C = require("corpus")
local ls = require("luasnip")
ls.setup({ loaders_store_source = true, enable_autosnippets = true })

local path = T.tmp .. "/policy/snippet-policy.json"
vim.fn.mkdir(vim.fs.dirname(path), "p")
vim.fn.writefile({
  "{",
  '  "version": 1,',
  '  "records": [',
  '    {"collection": "fx-vscode", "file": "snippets/markdown.json", "name": "Bold text", "state": "off"},',
  '    {"collection": "fx-vscode", "file": "snippets/markdown.json", "name": "No such entry", "state": "off"},',
  '    {"collection": "fx-vscode", "file": "snippets/gone.json", "state": "off"}',
  "  ]",
  "}",
}, path)

local notices = {}
vim.api.nvim_create_autocmd("User", { pattern = "SnipdexNotice", callback = function(ev)
  notices[#notices + 1] = ev.data
end })
local function orphan_notices()
  return vim.tbl_filter(function(n) return n.kind == "orphaned" and n.records end, notices)
end

C.stub_port(C.plugins())
local snipdex = require("snipdex")
snipdex.setup({ user_root = false, policy_file = path })
assert(snipdex.attach())
snipdex.load("fx-vscode", "markdown")
vim.wait(200, function() return #orphan_notices() > 0 end, 10)

local got = orphan_notices()
H.eq("one notice for the orphaned records", #got, 1)
local items = got[1] and got[1].items or {}
table.sort(items, function(a, b) return a.line < b.line end)
H.eq("it names both, with their lines and why",
  vim.tbl_map(function(o) return { o.record.name or o.record.file, o.line, o.why } end, items),
  { { "No such entry", 5, "no such snippet" }, { "snippets/gone.json", 6, "no such file" } })
H.eq("a record that resolves is not named", vim.iter(items):any(function(o) return o.record.name == "Bold text" end), false)

-- Another load in the same session: nothing new.
snipdex.load("fx-vscode", "lua")
vim.wait(100)
H.eq("not repeated in the session", #orphan_notices(), 1)

-- Forgotten: the record leaves the file.
local orphaned = snipdex.records().orphaned
local res = snipdex.forget(orphaned[1].record)
H.ok("forget saves", res.saved, vim.inspect(res))
H.eq("one orphaned record left", #snipdex.records().orphaned, 1)
H.done()
