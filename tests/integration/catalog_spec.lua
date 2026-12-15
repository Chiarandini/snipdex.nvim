-- Discovery over the fixture corpus (design §6, §7.1), through a stub port.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
local fx = T.fixtures
local port = require("snipdex.port")
local catalog = require("snipdex.catalog")
local paths = require("snipdex.paths")

local plugins
local function use(list)
  plugins = list
  port._set({ list = function() return plugins end, installed_root = function() return nil end,
    loading_plugin = function() return nil end })
  catalog._reset()
  paths._reset()
end

-- A symlinked copy of the plugin directories, as a dev checkout or a stowed
-- config would have.
local link = T.tmp .. "/links"
vim.fn.mkdir(link, "p")
vim.uv.fs_symlink(fx .. "/fx-lua", link .. "/fx-lua")
vim.uv.fs_symlink(fx .. "/user/LuaSnip", link .. "/LuaSnip")

use({
  { name = "fx-vscode", dir = fx .. "/fx-vscode" },
  { name = "fx-lua", dir = link .. "/fx-lua" },
  { name = "fx-manifest", dir = fx .. "/fx-manifest" },
  { name = "fx-runtime", dir = fx .. "/fx-runtime" },
  { name = "not-a-dir", dir = fx .. "/missing" },
})
catalog.discover_all()
local real = function(p) return vim.uv.fs_realpath(p) end

local vs = catalog.get("fx-vscode")
H.ok("fx-vscode is a convention collection", vs and vs.provenance == "convention" and vs.tier == "plugin")
H.eq("its VS Code root is the plugin directory", vs.roots.vscode, real(fx .. "/fx-vscode"))
H.eq("files and filetypes from package.json", vs.files, {
  ["snippets/markdown.json"] = { format = "vscode", fts = { "markdown", "rmd" } },
  ["snippets/global.json"] = { format = "vscode", fts = { "all", "markdown", "tex" } },
  ["snippets/lua.jsonc"] = { format = "vscode", fts = { "lua" } },
})

local lua = catalog.get("fx-lua")
H.eq("fx-lua's root is the real luasnippets/ directory", lua.roots.lua, real(fx .. "/fx-lua/luasnippets"))
H.eq("both Lua layouts are found", lua.files, {
  ["markdown.lua"] = { format = "lua", fts = { "markdown" } },
  ["markdown/more.lua"] = { format = "lua", fts = { "markdown" } },
})

local main, extra = catalog.get("fx-manifest"), catalog.get("fx-manifest/extra")
H.ok("an id-less manifest entry is the main collection", main and main.provenance == "manifest" and main.default == "on")
H.ok("an entry with an id is <plugin>/<id>, default off", extra and extra.default == "off" and extra.label == "optional set")
H.eq("each manifest root holds its own files", { main.files["markdown.lua"] ~= nil, extra.files["markdown.lua"] ~= nil },
  { true, true })

H.eq("a plugin with nothing to discover makes no collection", catalog.get("fx-runtime"), nil)
H.eq("fx-runtime is known with status none", catalog.plugins()["fx-runtime"].status, "none")
H.eq("collections are listed in id order", vim.tbl_map(function(c) return c.id end, catalog.list()),
  { "fx-lua", "fx-manifest", "fx-manifest/extra", "fx-vscode" })

-- locate(): a recorded path, in any spelling, to (collection, file, format).
local function where(p)
  local c, rel, fmt = catalog.locate(paths.comparable(p))
  return c and { c.id, rel, fmt } or nil
end
H.eq("a file under a real root", where(real(fx .. "/fx-lua/luasnippets") .. "/markdown/more.lua"),
  { "fx-lua", "markdown/more.lua", "lua" })
H.eq("the same file through the symlinked plugin dir", where(link .. "/fx-lua/luasnippets/markdown/more.lua"),
  { "fx-lua", "markdown/more.lua", "lua" })
H.eq("a deleted file still locates", where(link .. "/fx-lua/luasnippets/gone.lua"), { "fx-lua", "gone.lua", "lua" })
H.eq("a VS Code file", where(fx .. "/fx-vscode/snippets/global.json"), { "fx-vscode", "snippets/global.json", "vscode" })
H.eq("a path under no root", where("/nowhere/x.lua"), nil)
catalog.index_plugins()
H.eq("plugin_of a frame under a plugin with no collection",
  catalog.plugin_of(paths.comparable(fx .. "/fx-runtime/lua/fx_runtime/init.lua")), "fx-runtime")
H.eq("plugin_of through a symlinked plugin dir",
  catalog.plugin_of(paths.comparable(link .. "/fx-lua/luasnippets/markdown.lua")), "fx-lua")

-- Runtime adds make the plugin's main collection.
local rt = catalog.runtime_collection("fx-runtime")
H.ok("a runtime add makes <plugin>", rt.id == "fx-runtime" and rt.runtime and rt.provenance == "runtime")
local vsr = catalog.runtime_collection("fx-vscode")
H.ok("a runtime add to a plugin with a conventional collection joins it", vsr == catalog.get("fx-vscode") and vsr.runtime)
H.eq("your own runtime adds are @user", catalog.runtime_collection("@user").id, "@user")

-- claims (§14): only a plugin that yields at least one collection.
H.eq("claims: conventions", catalog.claims(fx .. "/fx-vscode"), true)
H.eq("claims: a manifest", catalog.claims(fx .. "/fx-manifest"), true)
H.eq("claims: through a symlink", catalog.claims(link .. "/fx-lua"), true)
H.eq("claims: not a plugin", catalog.claims(fx .. "/user"), false)

-- Your roots (§6.4).
use({ { name = "fx-lua", dir = fx .. "/fx-lua" } })
local u = catalog.add_user_root(link .. "/LuaSnip", false)
H.ok("the config root is @user", u and u.id == "@user" and u.tier == "user")
local ufiles = vim.tbl_keys(u.files)
table.sort(ufiles)
H.eq("its files", ufiles, { "markdown.lua", "markdown/extra.lua" })
H.eq("a file under the symlinked config root", where(link .. "/LuaSnip/markdown/extra.lua"),
  { "@user", "markdown/extra.lua", "lua" })
local ex = catalog.add_user_root(T.tmp .. "/my/snips/")
H.eq("an extra root's label is its last component", ex and ex.id, "@user/snips")
H.eq("the same root again is the same collection", catalog.add_user_root(T.tmp .. "/my/snips"), ex)
local dup, why = catalog.add_user_root(T.tmp .. "/other/snips")
H.ok("a duplicate label is rejected", dup == nil and why == "duplicate label")
local bad, why2 = catalog.add_user_root("/")
H.ok("an empty label is rejected", bad == nil and why2 == "no usable label")
H.ok("both have health notes", #vim.tbl_filter(function(n) return n:find("label", 1, true) end, catalog.notes()) == 2)
H.eq("a root that does not exist yet has no files", ex.files, {})

-- Tiers (§9.4, §9.7): curated patterns, and promotion.
use({
  { name = "fx-manifest", dir = fx .. "/fx-manifest" },
  { name = "fx-lua", dir = fx .. "/fx-lua" },
  { name = "fx-vscode", dir = fx .. "/fx-vscode" },
})
catalog.configure({ curated = { "fx-manifest/*" }, tiers = { ["fx-lua"] = "curated" } })
catalog.discover_all()
H.eq("<plugin>/* covers manifest collections only", { catalog.get("fx-manifest").tier, catalog.get("fx-manifest/extra").tier },
  { "plugin", "curated" })
H.eq("tiers promotes an exact id", catalog.get("fx-lua").tier, "curated")
H.eq("others stay plugin tier", catalog.get("fx-vscode").tier, "plugin")

-- Manifest names (§6.3, §7.1, F-IDS).
use({ { name = "fx-manifest-fork", dir = fx .. "/fx-manifest" } })
catalog.discover_all()
H.ok("a manifest name overrides a differing install name",
  catalog.get("fx-manifest") ~= nil and catalog.get("fx-manifest/extra") ~= nil and catalog.get("fx-manifest-fork") == nil)
use({ { name = "fx-manifest", dir = fx .. "/fx-lua" }, { name = "fx-manifest-fork", dir = fx .. "/fx-manifest" } })
catalog.discover_all()
H.ok("a manifest name that is another plugin's install name falls back",
  catalog.get("fx-manifest-fork") ~= nil and catalog.get("fx-manifest-fork/extra") ~= nil
  and catalog.get("fx-manifest").provenance == "convention")
use({ { name = "@odd", dir = fx .. "/fx-lua" } })
catalog.discover_all()
local odd = catalog.list()[1]
H.ok("an unusable install name leaves the collection unnamed", odd and odd.unnamed == "collection id" and odd.id:sub(1, 1) == "!")

-- A root inside a plugin that is a symlink leading out of it (E56), as a
-- manifest path or `luasnippets/` may be: LuaSnip records the real path.
local linked = T.tmp .. "/fx-linked"
vim.fn.mkdir(linked, "p")
vim.uv.fs_symlink(fx .. "/fx-lua/luasnippets", linked .. "/luasnippets")
use({ { name = "fx-linked", dir = linked } })
catalog.discover_all()
H.eq("a file recorded under the symlinked root's real path locates",
  where(real(fx .. "/fx-lua/luasnippets") .. "/markdown/more.lua"), { "fx-linked", "markdown/more.lua", "lua" })
H.eq("and under its as-given path", where(linked .. "/luasnippets/markdown.lua"), { "fx-linked", "markdown.lua", "lua" })

-- A broken manifest skips the plugin and its records read pending (§6.3).
local broken = T.tmp .. "/broken"
vim.fn.mkdir(broken .. "/luasnippets", "p")
vim.fn.writefile({ '{ "collections": [] }' }, broken .. "/snippet-collections.json")
vim.fn.writefile({ "return {}" }, broken .. "/luasnippets/tex.lua")
use({ { name = "broken", dir = broken } })
catalog.discover_all()
local b = catalog.plugins().broken
H.ok("a manifest without version skips the plugin, conventions included",
  b.status == "skipped" and catalog.get("broken") == nil)
H.eq("claims is false for it (F-CLAIMS)", catalog.claims(broken), false)

H.done()
