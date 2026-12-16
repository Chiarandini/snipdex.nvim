-- Fixes from the independent review after Phase 3 (2026-12-15), one test
-- per finding: F1 (a skipped manifest stays skipped), F2 (one directory,
-- one root), labels (§6.4), pending ids for unknown formats.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
local fx = T.fixtures
local C = require("corpus")
local ls = require("luasnip")
ls.setup({ loaders_store_source = true })

-- F1: a manifest of a later version; the plugin then loads its own snippets.
local nv = T.tmp .. "/plugins/nv-tex"
vim.fn.mkdir(nv .. "/LuaSnip/tex", "p")
vim.fn.writefile({ '{ "version": 2, "collections": [] }' }, nv .. "/snippet-collections.json")
vim.fn.writefile({ 'local ls = require("luasnip")', 'return { ls.snippet({ trig = "fxnv" }, { ls.text_node("nv") }) }' },
  nv .. "/LuaSnip/tex/a.lua")
-- A plugin with a manifest entry in a format this snipdex does not know.
local later = T.tmp .. "/plugins/fx-later"
vim.fn.mkdir(later .. "/l", "p")
vim.fn.writefile({ vim.json.encode({ version = 1, collections = {
  { format = "snipmate", path = "s", id = "later" }, { format = "lua", path = "l" } } }) },
  later .. "/snippet-collections.json")
local list = C.plugins()
list[#list + 1] = { name = "nv-tex", dir = nv }
list[#list + 1] = { name = "fx-later", dir = later }
C.stub_port(list)
local snipdex = require("snipdex")
local root = T.tmp .. "/config/LuaSnip"
vim.fn.mkdir(root, "p")
snipdex.setup({ user_root = root, policy_file = false })
assert(snipdex.attach())
local identity = require("snipdex.identity")
H.eq("F1: claims is false for a skipped manifest", snipdex.claims(nv), false)
require("luasnip.loaders.from_lua").load({ paths = { nv .. "/LuaSnip" } })
snipdex.load(nil, "tex")
H.eq("F1: after the plugin loads its own snippets, claims stays false", snipdex.claims(nv), false)
H.eq("F1: its plugin stays skipped", require("snipdex.catalog").plugins()["nv-tex"].status, "skipped")
H.eq("F1: its <plugin>/<id> records still read pending",
  identity.resolve({ collection = "nv-tex/acronyms", file = "tex.lua", name = "x" }).status, "pending")
H.eq("pending for an entry in an unknown format",
  identity.resolve({ collection = "fx-later/later", file = "x", name = "y" }), { status = "pending", why = "needs a newer snipdex" })

-- F2: an extra root that is the config root again is refused.
local id, why = snipdex.add_user_root({ path = root })
H.eq("F2: the same directory under a second id is refused", { id, why }, { nil, "duplicate root" })
local link = T.tmp .. "/link-to-root"
vim.uv.fs_symlink(root, link)
id, why = snipdex.add_user_root({ path = link, label = "again" })
H.eq("F2: also through a symlink", { id, why }, { nil, "duplicate root" })

-- Labels (§6.4): anything but empty, duplicate, or containing /.
local spaced = T.tmp .. "/Dropbox/My Snippets"
vim.fn.mkdir(spaced, "p")
H.eq("a folder name with a space is a label", snipdex.add_user_root({ path = spaced }), "@user/My Snippets")
local umlaut = T.tmp .. "/Schnipsel-ä"
vim.fn.mkdir(umlaut, "p")
H.eq("and non-ASCII", snipdex.add_user_root({ path = umlaut }), "@user/Schnipsel-ä")
H.eq("a / in an explicit label is refused", select(2, snipdex.add_user_root({ path = T.tmp .. "/x", label = "a/b" })),
  "no usable label")
H.done()
