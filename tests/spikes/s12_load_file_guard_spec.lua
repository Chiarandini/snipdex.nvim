-- Spike S12 (design §8.4, §22): reach LuaSnip's Lua Collection class before
-- any collection exists, through the upvalue chain lazy_load -> _load ->
-- Collection, and wrap load_file so a deleted or broken snippet file costs
-- only its own snippets instead of raising.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
local ls = require("luasnip")
ls.setup({ loaders_store_source = true })

local function upvalue(fn, name)
  for i = 1, 200 do
    local n, v = debug.getupvalue(fn, i)
    if not n then return nil end
    if n == name then return v end
  end
end

local from_lua = require("luasnip.loaders.from_lua")
local data = require("luasnip.loaders.data")
H.eq("no Lua collection exists yet", #data.lua_collections, 0)
local _load = upvalue(from_lua.lazy_load, "_load")
local Collection = _load and upvalue(_load, "Collection")
H.ok("the upvalue chain reaches Collection before any collection exists",
  type(Collection) == "table" and type(Collection.load_file) == "function")

-- The guard, as §8.4 specifies it.
local errors = {}
local orig = Collection.load_file
Collection.load_file = function(self, path, ft)
  if not vim.uv.fs_stat(path) then
    self.loaded_path_ft[path] = ft
    return
  end
  local ok, err = pcall(orig, self, path, ft)
  if not ok then errors[#errors + 1] = tostring(err) end
end

-- A root with three files for three filetypes, none loaded yet.
local root = T.tmp .. "/root"
vim.fn.mkdir(root, "p")
local function write(name, lines) vim.fn.writefile(lines, root .. "/" .. name) end
write("markdown.lua", { 'local ls = require("luasnip")', 'return { ls.snippet("fxmd", { ls.text_node("md") }) }' })
write("tex.lua", { 'local ls = require("luasnip")', 'return { ls.snippet("fxtex", { ls.text_node("tex") }) }' })
write("python.lua", { 'local ls = require("luasnip")', 'return { ls.snippet("fxpy", { ls.text_node("py") }) }' })
from_lua.lazy_load({ paths = { root } })
H.eq("one collection registered", #data.lua_collections, 1)
H.ok("the instance's class is the one reached through upvalues",
  getmetatable(data.lua_collections[1]).__index == Collection)

-- 1. A registered, not-yet-loaded file is deleted, then its filetype opens.
os.remove(root .. "/tex.lua")
vim.cmd("enew")
local ok, err = pcall(function() vim.bo.filetype = "tex" end)
H.ok("opening the deleted file's filetype does not raise", ok, err)

-- 2. A syntax error in another not-yet-loaded file.
write("python.lua", { "return { this is not lua" })
vim.cmd("enew")
ok, err = pcall(function() vim.bo.filetype = "python" end)
H.ok("a broken file does not raise", ok, err)
H.ok("the broken file's error was caught by the guard", #errors == 1, vim.inspect(errors))

-- 3. The rest of the collection still loads.
vim.cmd("enew")
vim.bo.filetype = "markdown"
local md = vim.tbl_map(function(s) return s.trigger end, ls.get_snippets("markdown") or {})
H.ok("the collection survives: markdown loads", vim.tbl_contains(md, "fxmd"), vim.inspect(md))
H.eq("still one collection", #data.lua_collections, 1)

-- 4. The deleted file reappears and is saved: it loads, because the guard
-- recorded loaded_path_ft as LuaSnip does before a load.
write("tex.lua", { 'local ls = require("luasnip")', 'return { ls.snippet("fxtex2", { ls.text_node("tex") }) }' })
ok, err = pcall(require("luasnip.loaders").reload_file, root .. "/tex.lua")
H.ok("reload_file on the reappeared file does not raise", ok, err)
local tex = vim.tbl_map(function(s) return s.trigger end, ls.get_snippets("tex") or {})
H.ok("the reappeared file's snippets load", vim.tbl_contains(tex, "fxtex2"), vim.inspect(tex))

-- 5. Without the guard, the same deletion raises (the G14 baseline).
Collection.load_file = orig
local root2 = T.tmp .. "/root2"
vim.fn.mkdir(root2, "p")
vim.fn.writefile({ 'local ls = require("luasnip")', 'return { ls.snippet("fxlua", { ls.text_node("x") }) }' }, root2 .. "/lua.lua")
from_lua.lazy_load({ paths = { root2 } })
os.remove(root2 .. "/lua.lua")
vim.cmd("enew")
ok = pcall(function() vim.bo.filetype = "lua" end)
local raised = not ok or (vim.v.errmsg or ""):find("Failed to load", 1, true) ~= nil
H.note("without the guard, a deleted unloaded file %s", raised and "raises (G14 reproduced)" or "did not raise here")

H.done()
