-- What the host shows (design §14, §15.4-15.6): the collections view in a
-- context, files per filetype, records by status and forgetting one, the
-- audit's health fields, and the new_collection_off notice.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
H.skip_unless(T.blink, "blink.cmp not installed")
local L = require("l2")
local notices = {}
vim.api.nvim_create_autocmd("User", { pattern = "SnipdexNotice", callback = function(ev) notices[#notices + 1] = ev.data end })
local policy = '{\n  "version": 1,\n  "records": [\n{"collection":"fx-vscode","file":"snippets/gone.json","state":"off"},\n{"collection":"fx-lua","file":"markdown.lua","name":"nope","state":"off"},\n{"collection":"friendly-snippets","state":"off"},\n{"collection":"fx-vscode","state":"on","weird":1}\n  ]\n}\n'
local snipdex = L.start({ policy = policy,
  host_defaults = function() return { { tier = "plugin", kind = "auto", state = "off" }, { tier = "plugin", ft = "tex", state = "off" } } end })
L.buf("markdown")
L.menu("fx")
vim.wait(400, function() return #notices > 0 end)

local function col(id, ctx)
  for _, c in ipairs(snipdex.collections(ctx)) do if c.id == id then return c end end
end
local vs = col("fx-vscode", { win = 0 })
H.eq("a collection with autosnippets reads on (its gate held) in markdown", { vs.state, vs.value, vs.gate, vs.gate_reason },
  { "on", "on", "off", "default" })
local tex = vim.tbl_filter(function(f) return f.ft == "tex" end, vs.fts)[1]
H.eq("its tex row reads off, default·tex", { tex.state, tex.reason }, { "off", "default\194\183tex" })
local extra = col("fx-manifest/extra", { win = 0 })
H.eq("a manifest's default-off collection reads off, default", { extra.state, extra.reason, extra.loaded }, { "off", "default", false })
local fl = col("fx-lua", { ft = "lua" })
H.eq("a collection not applying here (fx-lua in lua) has no state, only per-filetype ones",
  { fl.applies, fl.state, fl.fts[1] and fl.fts[1].ft }, { false, nil, "markdown" })
snipdex.set({ { selector = { collection = "fx-vscode", kind = "auto" }, ctx = { win = 0 } } }, "on")
H.eq("after <C-a>, on+auto", col("fx-vscode", { win = 0 }).value, "on+auto")

local files = snipdex.files("markdown")
H.eq("files: yours first", files[1].tier, "user")
H.ok("files: a plugin's with its access", vim.iter(files):any(function(f) return f.collection == "fx-vscode" and f.access == "checkout" end))

local recs = snipdex.records()
H.eq("records: orphaned by file and by name", #recs.orphaned, 2)
H.eq("records: pending (not installed)", #recs.pending, 1)
H.ok("each with its line", recs.orphaned[1].line ~= nil)
local before = #recs.orphaned
local r = snipdex.forget(recs.orphaned[1].record)
H.ok("forget deletes one", r.saved and #snipdex.records().orphaned == before - 1)

local a = snipdex.audit()
H.ok("audit: counts per collection", a.counts["fx-vscode"] and a.counts["fx-vscode"].on > 0)
H.eq("audit: an invalid record with its line", { #a.records.invalid, a.records.invalid[1].reason }, { 1, "unknown field weird" })
H.ok("audit: the policy file", a.policy.path == L.policy_path and a.policy.status == "ok" and a.policy.writable)
H.ok("audit: may lose across tiers", vim.iter(a.may_lose):any(function(m) return m.trigger == "fxiff" end), vim.inspect(a.may_lose))
H.ok("audit: low priorities of yours", vim.iter(a.low_priorities):any(function(p) return p.priority == 500 end))

local new = vim.tbl_filter(function(n) return n.kind == "new_collection_off" end, notices)
H.eq("new_collection_off: one notice", #new, 1)
local items = {}
for _, it in ipairs(new[1] and new[1].items or {}) do items[it.id] = it end
H.ok("it names fx-vscode as off in tex and its autosnippets held", items["fx-vscode"]
  and vim.tbl_contains(items["fx-vscode"].off_in, "tex") and items["fx-vscode"].autosnippets_held, vim.inspect(items))
snipdex._check_new_collections()
H.eq("not again on this machine", #vim.tbl_filter(function(n) return n.kind == "new_collection_off" end, notices), 1)
-- A held-back collection previewed: registered, its snippets off.
H.eq("fx-manifest/extra is held back", vim.tbl_contains(snipdex.audit().held_back, "fx-manifest/extra"), true)
snipdex.load("fx-manifest/extra", "markdown")
local prev = vim.tbl_filter(function(r) return r.collection == "fx-manifest/extra" end, snipdex.snippets({ ft = "markdown" }))
H.ok("previewing loads its snippets, which stay off", #prev == 1 and prev[1].state == "off", vim.inspect(prev))
H.eq("filetypes() of a context", { snipdex.filetypes({ ft = "rmd" }) }, { { "rmd" }, { "rmd", "all" } })
H.done()
