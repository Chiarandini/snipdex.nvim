-- The Phase 1 API end to end (design §14): setup, claims, attach with real
-- registration (§8.3), collections, snippets in a context, extra roots and
-- ls.cleanup().
local H = require("helpers")
local T = _G.SNIPDEX_TEST
local fx = T.fixtures
local C = require("corpus")
local ls = require("luasnip")
ls.setup({ loaders_store_source = true, enable_autosnippets = true })
local snipdex = require("snipdex")

C.stub_port(C.plugins())
H.eq("claims is false before setup", snipdex.claims(fx .. "/fx-vscode"), false)
H.eq("not active before setup", snipdex.active(), false)
snipdex.setup({
  user_root = fx .. "/user/LuaSnip",
  curated = { "fx-manifest/*" },
  host_config = function() return { tiers = { ["fx-lua"] = "curated" } } end,
})
H.ok("active after setup", snipdex.active())
H.eq("claims: a readable manifest, before anything loads (F-CLAIMS)", snipdex.claims(fx .. "/fx-manifest"), true)
H.eq("claims: a plugin that only adds from code", snipdex.claims(fx .. "/fx-runtime"), false)

local ok, why = snipdex.attach()
H.ok("attach succeeds", ok, why)
local ids = vim.tbl_map(function(c) return c.id end, snipdex.collections())
H.eq("collections, by id", ids, { "@user", "fx-lua", "fx-manifest", "fx-manifest/extra", "fx-vscode" })
-- LuaSnip loads `all` as soon as a collection registers; nothing else.
H.eq("before a filetype is used, only `all` has loaded",
  vim.tbl_map(function(c) return c.id end, vim.tbl_filter(function(c) return c.loaded end, snipdex.collections())),
  { "fx-vscode" })

local rows = snipdex.snippets({ ft = "markdown" })
local function rows_for(trig)
  return vim.tbl_filter(function(r) return vim.tbl_contains(r.triggers, trig) end, rows)
end
H.eq("a multi-prefix entry is one row with both triggers", #rows_for("fxb"), 1)
H.eq("its triggers", rows_for("fxb")[1].triggers, { "fxb", "fxbold" })
H.eq("one identity through all and markdown is one row (E7)", #rows_for("fxdate"), 1)
H.eq("its applying filetype is the first in E", rows_for("fxdate")[1].ft, "markdown")
H.eq("and its filetypes are every one it is filed under", rows_for("fxdate")[1].fts, { "all", "markdown" })

local json = vim.fn.readfile(fx .. "/fx-vscode/snippets/markdown.json")
local bold_line
for i, l in ipairs(json) do if l:find('"Bold text"', 1, true) then bold_line = i break end end
H.eq("a JSON entry's line comes from the scan", rows_for("fxb")[1].source.line, bold_line)
H.eq("and its file is under the collection root", rows_for("fxb")[1].source.file,
  vim.uv.fs_realpath(fx .. "/fx-vscode") .. "/snippets/markdown.json")
local maths = vim.tbl_filter(function(r) return r.id.name == "fxiff maths" end, rows)[1]
local lua_src = vim.fn.readfile(fx .. "/fx-lua/luasnippets/markdown.lua")
H.ok("a Lua entry's line is LuaSnip's recorded one", maths and maths.source.line
  and lua_src[maths.source.line]:find("fxiff", 1, true) ~= nil)
H.eq("tiers: promoted fx-lua is curated", maths.tier, "curated")
H.eq("a promoted collection's priorities sit at the curated offset",
  vim.iter(ls.get_snippets("markdown", { type = "autosnippets" })):find(function(s) return s.trigger == ";fxa" end).priority,
  11000)
H.eq("an unnamed row says why", rows_for("fxsame")[1].unnamed, "a trigger that repeats with no usable lines")
H.eq("both unnamed fxsame snippets are rows", #rows_for("fxsame"), 2)
H.eq("filter by collection", #vim.tbl_filter(function(r) return r.collection ~= "fx-manifest/extra" end,
  snipdex.snippets({ ft = "markdown" }, { collection = "fx-manifest/extra" })), 0)

local by_id = {}
for _, c in ipairs(snipdex.collections()) do by_id[c.id] = c end
H.ok("collections loaded once a filetype is used", by_id["fx-vscode"].loaded and by_id["fx-lua"].loaded)
H.ok("has_auto from autosnippets", by_id["fx-vscode"].has_auto and by_id["fx-lua"].has_auto and not by_id["@user"].has_auto)
H.eq("a manifest entry's default", by_id["fx-manifest/extra"].default, "off")
H.eq("tiers in the view", { by_id["fx-manifest/extra"].tier, by_id["fx-manifest"].tier, by_id["@user"].tier },
  { "curated", "plugin", "user" })

-- A window context: E from the window's buffer.
vim.cmd("enew")
vim.bo.filetype = "rmd"
local wrows = snipdex.snippets({ win = vim.api.nvim_get_current_win() })
H.ok("a window context lists its filetype's snippets",
  vim.iter(wrows):any(function(r) return r.ft == "rmd" and vim.tbl_contains(r.triggers, "fxh") end))

-- An extra root, registered at once since snipdex is attached.
local extra = T.tmp .. "/mysnips"
vim.fn.mkdir(extra, "p")
vim.fn.writefile({ 'local ls = require("luasnip")', 'return { ls.snippet("fxpy", { ls.text_node("py") }) }' },
  extra .. "/python.lua")
H.eq("add_user_root returns its id", snipdex.add_user_root({ path = extra }), "@user/mysnips")
local py = snipdex.snippets({ ft = "python" }, { collection = "@user/mysnips" })
H.eq("its snippets load with its identity", py[1] and py[1].id,
  { collection = "@user/mysnips", file = "python.lua", name = "fxpy", hint = { trigger = "fxpy", nth = 1 } })

-- ls.cleanup() (§8.4): bookkeeping cleared, collections re-registered on
-- the next tick, loaded filetypes reload.
ls.cleanup()
vim.wait(200, function() return #(ls.get_snippets("markdown") or {}) > 0 end)
local after = snipdex.snippets({ ft = "markdown" })
H.eq("after ls.cleanup() the same rows come back", #after, #rows)
H.eq("with the same identities", vim.tbl_map(function(r) return r.id end, after),
  vim.tbl_map(function(r) return r.id end, rows))

local audit = snipdex.audit()
H.ok("audit: hook and guard on", audit.checks.hook and audit.checks.guard == "on" and audit.checks.store_source)
H.eq("audit: unnamed by cause", audit.unnamed["a trigger that repeats with no usable lines"], 2)
H.done()
