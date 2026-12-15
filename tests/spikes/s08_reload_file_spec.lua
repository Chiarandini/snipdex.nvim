-- Spike S8 (design §8.4, §22): require("luasnip.loaders").reload_file on a
-- changed file loads the new body and leaves the previous instances dead
-- (raw `matches` is LuaSnip's no_match), for Lua and VS Code files alike.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
local ls = require("luasnip")
ls.setup({ loaders_store_source = true })

-- NO_MATCH, as §8.2's attach check obtains it.
local probe = ls.snippet("fxprobe", { ls.text_node("x") })
probe:invalidate()
local NO_MATCH = rawget(probe, "matches")
H.ok("an invalidated probe carries a raw matches", type(NO_MATCH) == "function")

-- Live instances only: LuaSnip keeps invalidated ones in its lists (G13).
local function find(ft, trig)
  for _, s in ipairs(ls.get_snippets(ft) or {}) do
    if s.trigger == trig and rawget(s, "matches") ~= NO_MATCH then return s end
  end
end
local function body(s)
  local d = s:get_docstring()
  return type(d) == "table" and table.concat(d, "\n") or tostring(d)
end

-- Lua
local root = T.tmp .. "/lua"
vim.fn.mkdir(root, "p")
local file = root .. "/markdown.lua"
vim.fn.writefile({ 'local ls = require("luasnip")', 'return { ls.snippet("fxrl", { ls.text_node("v1") }) }' }, file)
require("luasnip.loaders.from_lua").load({ paths = { root } })
local old = find("markdown", "fxrl")
H.ok("Lua v1 loaded", old and body(old):find("v1"))
vim.fn.writefile({ 'local ls = require("luasnip")', 'return { ls.snippet("fxrl", { ls.text_node("v2") }) }' }, file)
require("luasnip.loaders").reload_file(file)
vim.wait(200, function() local n = find("markdown", "fxrl"); return n ~= nil and n ~= old end)
local new = find("markdown", "fxrl")
H.ok("Lua: reload_file loads v2", new and new ~= old and body(new):find("v2"))
H.ok("Lua: the v1 instance is dead (raw matches == NO_MATCH)", rawget(old, "matches") == NO_MATCH)

-- VS Code
local vroot = T.tmp .. "/vs"
vim.fn.mkdir(vroot .. "/snippets", "p")
vim.fn.writefile({ '{"contributes":{"snippets":[{"language":"markdown","path":"./snippets/md.json"}]}}' }, vroot .. "/package.json")
local jfile = vroot .. "/snippets/md.json"
vim.fn.writefile({ '{"R":{"prefix":"fxrj","body":"j1"}}' }, jfile)
require("luasnip.loaders.from_vscode").load({ paths = { vroot } })
local jold = find("markdown", "fxrj")
H.ok("JSON v1 loaded", jold ~= nil)
vim.fn.writefile({ '{"R":{"prefix":"fxrj","body":"j2"}}' }, jfile)
require("luasnip.loaders").reload_file(jfile)
vim.wait(200, function() local n = find("markdown", "fxrj"); return n ~= nil and n ~= jold end)
local jnew = find("markdown", "fxrj")
H.ok("JSON: reload_file loads j2", jnew and jnew ~= jold and body(jnew):find("j2"), jnew and body(jnew))
H.ok("JSON: the j1 instance is dead", rawget(jold, "matches") == NO_MATCH)

-- A missing path is refused, not raised (§8.4 relies on this to notice removals).
local ok, res, msg = pcall(require("luasnip.loaders").reload_file, root .. "/gone.lua")
H.ok("reload_file on a missing path does not raise", ok)
H.note("reload_file(missing) returns %s, %s", tostring(res), tostring(msg))

H.done()
