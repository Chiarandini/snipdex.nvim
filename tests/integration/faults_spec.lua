-- Fault injection for what Phase 1 owns (design §21.6): each fault is
-- reported once and never raises.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
local fx = T.fixtures
local C = require("corpus")
local ls = require("luasnip")
ls.setup({ loaders_store_source = true })
local snipdex = require("snipdex")
local intake = require("snipdex.intake")
local catalog = require("snipdex.catalog")

local function plugin(name, files)
  local dir = T.tmp .. "/plugins/" .. name
  for rel, lines in pairs(files) do
    vim.fn.mkdir(vim.fs.dirname(dir .. "/" .. rel), "p")
    vim.fn.writefile(type(lines) == "table" and lines or { lines }, dir .. "/" .. rel)
  end
  return { name = name, dir = dir }
end
local ok_lua = { 'local ls = require("luasnip")', 'return { ls.snippet("fxok", { ls.text_node("ok") }) }' }

local list = C.plugins()
list[#list + 1] = plugin("bad-manifest", { ["snippet-collections.json"] = "{ not json", ["luasnippets/tex.lua"] = ok_lua })
list[#list + 1] = plugin("future-manifest", { ["snippet-collections.json"] = '{ "version": 2, "collections": [] }' })
list[#list + 1] = plugin("js-plugin", { ["package.json"] = '{ "name": "js-plugin", "dependencies": {} }' })
list[#list + 1] = plugin("bad-package", { ["package.json"] = '{ "contributes": { "snippets": [ ' })
list[#list + 1] = plugin("empty-package", { ["package.json"] = '{ "contributes": { "snippets": [ { "language": "tex" } ] } }' })
list[#list + 1] = plugin("weird-langs", { ["package.json"] =
  '{ "contributes": { "snippets": [ { "language": ["plaintext", "tex"], "path": "./s.json" } ] } }',
  ["s.json"] = '{ "W": { "prefix": "fxw", "body": "w" } }' })
list[#list + 1] = plugin("broken-lua", { ["luasnippets/markdown.lua"] = "return { this is not lua",
  ["luasnippets/markdown/good.lua"] = ok_lua })
list[#list + 1] = plugin("doomed", { ["luasnippets/python.lua"] = ok_lua, ["luasnippets/lua.lua"] = ok_lua })
C.stub_port(list)

snipdex.setup({ user_root = fx .. "/user/LuaSnip" })
local attached, raised = pcall(snipdex.attach)
H.ok("attach never raises over faulty plugins", attached, raised)

local notes = catalog.notes()
local function noted(pat) return #vim.tbl_filter(function(n) return n:find(pat) end, notes) end
H.eq("a malformed manifest: one note", noted("^bad%-manifest: manifest skipped"), 1)
H.eq("a manifest of a later version: one note", noted("^future%-manifest: manifest skipped"), 1)
H.eq("claims is false for both (F-CLAIMS)", { snipdex.claims(T.tmp .. "/plugins/bad-manifest"),
  snipdex.claims(T.tmp .. "/plugins/future-manifest") }, { false, false })
H.eq("a package.json that is not a snippet package passes silently", noted("^js%-plugin"), 0)
H.eq("an unreadable package.json: one note", noted("^bad%-package: package.json could not be read"), 1)
H.eq("a package.json contributing no usable file: one note", noted("^empty%-package: package.json contributes no"), 1)
local weird = vim.iter(snipdex.collections()):find(function(c) return c.id == "weird-langs" end)
H.eq("a language id matching no filetype is listed (E6)", weird and weird.unknown_languages, { "plaintext" })

-- A snippet file with a syntax error costs only its own snippets.
local ok, err = pcall(snipdex.load, nil, "markdown")
H.ok("loading a filetype with a broken file does not raise", ok, err)
local errors = intake.load_errors()
local broken_path = vim.uv.fs_realpath(T.tmp .. "/plugins/broken-lua/luasnippets") .. "/markdown.lua"
H.ok("the broken file is reported", errors[broken_path] ~= nil, vim.inspect(errors))
H.eq("once", vim.tbl_count(errors), 1)
H.ok("its sibling file still loads", vim.iter(snipdex.snippets({ ft = "markdown" }, { collection = "broken-lua" }))
  :any(function(r) return r.id.file == "markdown/good.lua" end))

-- A plugin directory deleted while running.
vim.fn.delete(T.tmp .. "/plugins/doomed", "rf")
ok, err = pcall(function() return snipdex.snippets({ ft = "python" }) end)
H.ok("a deleted plugin's filetype loads without raising", ok, err)
ok, err = pcall(snipdex.collections)
H.ok("collections() still answers", ok, err)

-- An error inside the hook stands snipdex down; the add still reaches LuaSnip.
local locate = catalog.locate
catalog.locate = function() error("injected") end
local sentinel = ls.snippet({ trig = "fxafter" }, { ls.text_node("x") })
ok, err = pcall(ls.add_snippets, "tex", { sentinel }, { key = "__snippets__tex__/nowhere/tex.lua" })
catalog.locate = locate
H.ok("the add does not raise", ok, err)
H.ok("snipdex stood down, saying why", (intake.stood_down() or ""):find("injected", 1, true) ~= nil, intake.stood_down())
H.ok("the snippet reached LuaSnip", vim.iter(ls.get_snippets("tex") or {}):any(function(s) return s == sentinel end))
H.eq("audit says why", snipdex.audit().checks.stood_down, intake.stood_down())
H.done()
