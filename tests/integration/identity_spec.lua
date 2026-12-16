-- Identity over the fixture corpus (design §7, §8.2): the golden dump,
-- every snippet named or unnamed with a cause, resolution by key form, and
-- the Phase 1 gate tests I-STAB, I-DUPORDER and I-READD.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
local fx = T.fixtures
local C = require("corpus")
local ls = require("luasnip")
local intake = require("snipdex.intake")
local identity = require("snipdex.identity")
local catalog = require("snipdex.catalog")

local alive_calls = 0
intake.on_alive = function() alive_calls = alive_calls + 1 end
C.load()
H.eq("attached, not stood down", intake.stood_down(), nil)
H.eq("the load_file guard is on", intake.guard(), "on")

-- The golden dump (record with SNIPDEX_RECORD=1).
local golden = T.root .. "/tests/integration/identity_golden.txt"
local dump = C.dump()
if vim.env.SNIPDEX_RECORD == "1" then
  vim.fn.writefile(dump, golden)
  H.note("recorded %d entries", #dump)
end
H.eq("the corpus's identities match the golden dump", dump, vim.fn.readfile(golden))

-- Every snippet named, or unnamed with a cause.
local named, unnamed, bad = 0, {}, {}
for _, e in ipairs(identity.entries()) do
  if e.id.unnamed then
    unnamed[e.id.unnamed] = (unnamed[e.id.unnamed] or 0) + 1
  elseif e.id.name or (e.id.trigger and e.id.nth) then
    named = named + 1
  else
    bad[#bad + 1] = e
  end
end
H.eq("no entry is neither named nor unnamed with a cause", #bad, 0)
H.eq("unnamed, by cause", unnamed, {
  ["a trigger that repeats with no usable lines"] = 2,
  ["a name repeated within a runtime collection"] = 2,
})
H.note("%d entries named", named)

-- Finding live instances.
local function find(ft, trig, pred)
  for _, kind in ipairs({ "snippets", "autosnippets" }) do
    for _, s in ipairs(ls.get_snippets(ft, { type = kind }) or {}) do
      if s.trigger == trig and intake.alive(s) and (not pred or pred(s)) then return s end
    end
  end
end
local function named_as(n) return function(s) return rawget(intake.base_of(s), "name") == n end end

local fxb = find("markdown", "fxb")
H.ok("a multi-prefix alias has its source file (G2)", fxb and ls.snippet_source.get(fxb) ~= nil)
local mdate, adate = find("markdown", "fxdate"), find("all", "fxdate")
H.ok("global.json's markdown instance is a LuaSnip duplicate", mdate and rawget(mdate, "_expandable") ~= nil)
H.eq("a duplicate and its original share one identity", identity.of(mdate), identity.of(adate))
H.eq("the duplicate's kind and filetypes are its own", intake.info(mdate).ftlist, { "markdown" })
H.eq("a JSON autotrigger entry is an autosnippet by its own field", intake.info(find("markdown", "fx->")).kind,
  "autosnippets")

-- Tier offsets (§10.1): user 20000, plugin 0; priorities clamped to 1..9999.
H.eq("your b: 20000 + 1000", find("markdown", "b", named_as("bold")).priority, 21000)
H.eq("a plugin b at its own 5000", find("markdown", "b", named_as("Greedy b")).priority, 5000)
H.eq("your priority 500 stays above every plugin", find("markdown", "fxprio").priority, 20500)
H.eq("default_priority 0 is clamped to 1", find("tex", "fxrt1").priority, 1)

-- Resolution by key form (§7.3).
local function st(rec) return identity.resolve(rec).status end
local L = { collection = "fx-lua", file = "markdown.lua" }
local function rec(t) return vim.tbl_extend("force", {}, L, t) end
H.eq("a unique name resolves", st(rec({ name = "fxiff maths" })), "resolved")
H.eq("a repeated name without a hint is ambiguous", st(rec({ name = "fxiff prose" })), "ambiguous")
H.eq("the hint picks one of several", st(rec({ name = "fxiff prose", hint = { trigger = "fxiff", nth = 1 } })),
  "resolved")
H.eq("a hint matching none leaves it ambiguous", st(rec({ name = "fxiff prose", hint = { trigger = "fxiff", nth = 9 } })),
  "ambiguous")
H.eq("a name matching nothing is orphaned, never rebound", st(rec({ name = "gone", hint = { trigger = "fxiff", nth = 1 } })),
  "orphaned")
H.eq("{trigger, nth} resolves by position", st(rec({ trigger = "fxiff", nth = 2 })), "resolved")
H.eq("{trigger, nth} past the end is orphaned", st(rec({ trigger = "fxiff", nth = 3 })), "orphaned")
H.eq("positions that lines cannot tell apart are ambiguous",
  st({ collection = "fx-lua", file = "markdown/more.lua", trigger = "fxsame", nth = 1 }), "ambiguous")
H.eq("a file that does not exist is orphaned", st({ collection = "fx-lua", file = "tex.lua", name = "x" }), "orphaned")
H.eq("a runtime name resolves", st({ collection = "fx-runtime", name = "runtime one" }), "resolved")
H.eq("a repeated runtime name is ambiguous", st({ collection = "fx-runtime", name = "runtime twin" }), "ambiguous")
H.eq("a runtime name never added is orphaned", st({ collection = "fx-runtime", name = "nope" }), "orphaned")
H.eq("a plugin not installed is pending", identity.resolve({ collection = "friendly-snippets", file = "x.json", name = "a" }),
  { status = "pending", why = "not installed" })
H.eq("a root not registered yet is pending", identity.resolve({ collection = "@user/tex", file = "tex.lua", name = "a" }),
  { status = "pending", why = "root not registered" })
H.eq("a manifest collection that no longer exists is orphaned",
  identity.resolve({ collection = "fx-manifest/gone", file = "markdown.lua", name = "a" }).status, "orphaned")

local prose, maths = find("markdown", "fxiff", named_as("fxiff prose")), find("markdown", "fxiff", named_as("fxiff maths"))
H.ok("selects: a record selects its own snippet", identity.selects(rec({ name = "fxiff maths" }), maths))
H.ok("selects: and not its sibling", not identity.selects(rec({ name = "fxiff maths" }), prose))
H.ok("selects: by position", identity.selects(rec({ trigger = "fxiff", nth = 1 }), prose))

-- A file in a registered root whose filetype has not loaded yet.
local late = T.tmp .. "/late"
vim.fn.mkdir(late, "p")
vim.fn.writefile({ 'local ls = require("luasnip")', 'return { ls.snippet("fxlate", { ls.text_node("x") }) }' },
  late .. "/python.lua")
catalog.add_user_root(late)
require("luasnip.loaders.from_lua").lazy_load({ paths = { late } })
H.eq("a catalog file not loaded yet is unloaded", st({ collection = "@user/late", file = "python.lua", name = "fxlate" }),
  "unloaded")
require("luasnip.loaders.from_lua")._load_lazy_loaded_ft("python")
H.eq("and resolves once loaded", st({ collection = "@user/late", file = "python.lua", name = "fxlate" }), "resolved")

-- A file loaded from no declared root (§9.6).
local stray = T.tmp .. "/stray"
vim.fn.mkdir(stray, "p")
vim.fn.writefile({ 'local ls = require("luasnip")', 'return { ls.snippet("fxstray", { ls.text_node("x") }) }' },
  stray .. "/markdown.lua")
require("luasnip.loaders.from_lua").load({ paths = { stray } })
local stray_id = identity.of(find("markdown", "fxstray"))
H.ok("a file outside every root is yours, unnamed, with its path for health",
  stray_id.collection == "@user" and stray_id.unnamed == "outside a declared root" and stray_id.file == nil
  and vim.endswith(stray_id.path, "/stray/markdown.lua"), vim.inspect(stray_id))

-- One object filed under two filetypes (F-APPLY's premise).
local both = ls.snippet({ trig = "fxboth" }, { ls.text_node("x") })
ls.add_snippets(nil, { tex = { both }, markdown = { both } })
H.eq("its registered filetypes", intake.info(both).ftlist and #intake.info(both).ftlist, 2)
H.eq("named in each, as your runtime add", { identity.of(both, "tex"), identity.of(both, "markdown") },
  { { collection = "@user", name = "fxboth" }, { collection = "@user", name = "fxboth" } })

-- Attribution through the plugin manager (§7.2, E42): a plugin's setup that
-- tail-calls add_snippets, run by the manager, is credited to the plugin
-- the manager is configuring.
local mgr, plug = T.tmp .. "/manager", T.tmp .. "/plugins/fx-tail"
vim.fn.mkdir(mgr, "p")
vim.fn.mkdir(plug .. "/lua", "p")
vim.fn.writefile({ "local M = {}", "function M.run(fn) local r = fn() return r end", "return M" }, mgr .. "/loader.lua")
vim.fn.writefile({ "local M = {}", "function M.setup()", "  local ls = require('luasnip')",
  "  return ls.add_snippets('tex', { ls.snippet({ trig = 'fxmgr', name = 'via manager' }, { ls.text_node('x') }) })",
  "end", "return M" }, plug .. "/lua/fx_tail.lua")
local list = C.plugins()
list[#list + 1] = { name = "fx-tail", dir = plug }
C.stub_port(list)
catalog.index_plugins()
C.manager_dir, C.loading = mgr, "fx-tail"
package.path = plug .. "/lua/?.lua;" .. package.path
dofile(mgr .. "/loader.lua").run(require("fx_tail").setup)
H.eq("a tail call run by the manager is credited to the plugin being configured",
  identity.of(find("tex", "fxmgr")), { collection = "fx-tail", name = "via manager" })
C.manager_dir, C.loading = nil, nil
-- S50's other half: the same tail-calling setup run from a config file is
-- credited to you, with its call site for health.
local cfg = T.tmp .. "/config-snips.lua"
vim.fn.writefile({ "require('fx_tail2').setup()", "return true" }, cfg)
vim.fn.writefile({ "local M = {}", "function M.setup()", "  local ls = require('luasnip')",
  "  return ls.add_snippets('tex', { ls.snippet({ trig = 'fxcfg', name = 'from config' }, { ls.text_node('x') }) })",
  "end", "return M" }, plug .. "/lua/fx_tail2.lua")
dofile(cfg)
H.eq("S50: from a config file, a tail-called add is yours", identity.of(find("tex", "fxcfg")),
  { collection = "@user", name = "from config" })
local credited = require("snipdex").audit().runtime_credited_to_user
H.ok("S50: health lists it with its call site", vim.iter(credited):any(function(c)
  return c.site and c.site:find("config-snips.lua:1", 1, true) ~= nil end), vim.inspect(credited))

-- I-READD (§8.2, E12): a re-added object keeps one offset; an object
-- re-added under its own key is invalidated by LuaSnip, and not wrapped.
local re = ls.snippet({ trig = "fxre" }, { ls.text_node("x") })
ls.add_snippets("tex", { re })
ls.add_snippets("tex", { re })
H.eq("I-READD: a re-added plain object has no compounded priority", re.priority, 21000)
local keyed = ls.snippet({ trig = "fxkeyed" }, { ls.text_node("x") })
ls.add_snippets("tex", { keyed }, { key = "fxkey" })
local before = alive_calls
ls.add_snippets("tex", { keyed }, { key = "fxkey" })
H.ok("I-READD: re-added under its own key, LuaSnip invalidates it", not intake.alive(keyed))
H.eq("I-READD: a dead instance is not wrapped", alive_calls, before)
local listed = false
intake.each(function(inst) if inst == keyed then listed = true end end)
H.ok("I-READD: and not listed", not listed)

-- Superseded (§8.2, E58): the same file's key under another spelling.
local sc = require("luasnip.session.snippet_collection")
local link = T.tmp .. "/linked"
vim.uv.fs_symlink(fx .. "/user/LuaSnip", link)
require("snipdex.paths").add_root(link)
local s1 = ls.snippet({ trig = "fxspell" }, { ls.text_node("1") })
local s2 = ls.snippet({ trig = "fxspell" }, { ls.text_node("2") })
sc.add_snippets({ markdown = { s1 } }, { type = "snippets", key = "__snippets__markdown__" .. link .. "/spell.lua" })
sc.add_snippets({ markdown = { s2 } },
  { type = "snippets", key = "__snippets__markdown__" .. vim.uv.fs_realpath(fx .. "/user/LuaSnip") .. "/spell.lua" })
H.ok("the first spelling's instance stays live in LuaSnip", intake.alive(s1))
H.ok("but is superseded", intake.is_superseded(s1) and not intake.is_superseded(s2))
H.eq("and counted for health", intake.superseded_count(), 1)

-- I-DUPORDER (§18 E7): `all` before markdown, or after, gives the same
-- identities. I-STAB (§7.7): 20 fresh processes give the same dump.
local function child(fts)
  local env = vim.fn.environ()
  env.SNIPDEX_FTS = fts
  env.SNIPDEX_ORDER_PROBE = "1"
  local r = vim.system({ "nvim", "--headless", "--clean", "-u", T.root .. "/tests/minimal_init.lua", "-l",
    T.root .. "/tests/integration/corpus_dump.lua" }, { env = env, text = true }):wait()
  return r.stdout, r.code, r.stderr
end
local first, _, order = child("markdown,all,tex,lua,rmd")
local _, _, default_order = child("")
H.eq("I-DUPORDER: the two orders really differ", { order, default_order }, { "markdown-original", "markdown-duplicate" })
H.eq("I-DUPORDER: markdown before all gives the golden dump", vim.split(first, "\n", { trimempty = true }),
  vim.fn.readfile(golden))
local runs, same = 20, 0
for _ = 1, runs do
  local out, code = child("all,markdown,tex,lua,rmd")
  if code == 0 and vim.deep_equal(vim.split(out, "\n", { trimempty = true }), vim.fn.readfile(golden)) then
    same = same + 1
  end
end
H.eq("I-STAB: identical in 20 fresh processes", same, runs)

H.done()
