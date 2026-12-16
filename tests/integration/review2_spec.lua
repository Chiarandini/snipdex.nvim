-- Findings of the verification of the review fixes (2026-12-15): one
-- test each.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
local C = require("corpus")
local ls = require("luasnip")
ls.setup({ loaders_store_source = true })
local catalog = require("snipdex.catalog")
local M = require("snipdex.manifest")

-- #1: the same path for both formats is refused; a tie would go by extension.
local m = M.parse(vim.json.encode({ version = 1, collections = {
  { format = "vscode", path = "." }, { format = "lua", path = "." } } }))
H.eq("#1: the same path for two formats is refused", #m.entries, 1)

-- F1's claims half alone: a plugin with neither manifest nor convention
-- that loads its own snippets is not claimed.
local own = T.tmp .. "/plugins/fx-own"
vim.fn.mkdir(own .. "/snips/tex", "p")
vim.fn.writefile({ 'local ls = require("luasnip")', 'return { ls.snippet("fxown", { ls.text_node("o") }) }' },
  own .. "/snips/tex/a.lua")
-- #6: an id-less entry in an unknown format.
local pa = T.tmp .. "/plugins/fx-pa"
vim.fn.mkdir(pa .. "/l", "p")
vim.fn.writefile({ vim.json.encode({ version = 1, collections = {
  { format = "snipmate", path = "s" }, { format = "lua", path = "l" } } }) }, pa .. "/snippet-collections.json")
-- #7: package.json paths are joined literally; a leaving one is skipped.
local pj = T.tmp .. "/plugins/fx-pj"
vim.fn.mkdir(pj, "p")
vim.fn.writefile({ '{"contributes":{"snippets":[{"language":"markdown","path":"./~/x.json"},{"language":"tex","path":"../y.json"}]}}' },
  pj .. "/package.json")
-- #2: a snipmate collection beside snipdex.
local smr = T.tmp .. "/snipmate"
vim.fn.mkdir(smr, "p")
vim.fn.writefile({ "snippet fxsm", "\tsnipmate body" }, smr .. "/tex.snippets")

local list = C.plugins()
list[#list + 1] = { name = "fx-own", dir = own }
list[#list + 1] = { name = "fx-pa", dir = pa }
list[#list + 1] = { name = "fx-pj", dir = pj }
C.stub_port(list)
local snipdex = require("snipdex")
local root = T.tmp .. "/config/LuaSnip"
vim.fn.mkdir(root, "p")
snipdex.setup({ user_root = root, policy_file = false })
assert(snipdex.attach())
require("luasnip.loaders.from_snipmate").lazy_load({ paths = { smr } })

require("luasnip.loaders.from_lua").load({ paths = { own .. "/snips" } })
H.eq("F1: a plugin loading its own snippets, with nothing declared, is not claimed", snipdex.claims(own), false)
H.eq("#6: records of an id-less entry in an unknown format read pending",
  require("snipdex.identity").resolve({ collection = "fx-pa", file = "tex.snippets", name = "x" }).status, "pending")
local files = catalog.get("fx-pj") and catalog.get("fx-pj").files or {}
H.ok("#7: a ~ path is catalogued literally, not expanded", files["~/x.json"] ~= nil and files[vim.fn.expand("~/x.json")] == nil,
  vim.inspect(vim.tbl_keys(files)))
H.eq("#7: a path leaving the package is skipped", files["../y.json"], nil)

-- #1's tie-break, should two equal roots ever exist: the file's format decides.
local tie = T.tmp .. "/tie"
vim.fn.mkdir(tie, "p")
catalog._add({ id = "tie-lua", plugin = "x", default = "on", provenance = "manifest", roots = { lua = tie }, files = {}, runtime = false })
catalog._add({ id = "tie-vs", plugin = "x", default = "on", provenance = "manifest", roots = { vscode = tie }, files = {}, runtime = false })
local paths = require("snipdex.paths")
local function where(p) local c, _, fmt = catalog.locate(paths.comparable(p)) return c and (c.id .. ":" .. fmt) end
H.eq("#1: a tie goes by the file's format", { where(tie .. "/a.json"), where(tie .. "/tex.lua") }, { "tie-vs:vscode", "tie-lua:lua" })

-- #2: set() and snippets() loading a filetype keep snipmate's snippets.
snipdex.set({ { selector = { collection = "fx-vscode", file = "snippets/global.json", name = "Date" }, ctx = { ft = "tex" } } }, "off")
vim.cmd("enew")
vim.bo.filetype = "tex"
local found = false
for _, s in ipairs(ls.get_snippets("tex") or {}) do if s.trigger == "fxsm" then found = true end end
H.ok("#2: after set() loaded tex, snipmate's tex snippets are there", found)

-- #3: set() with an { F, E } context loads E's filetypes.
snipdex.set({ { selector = { collection = "fx-vscode", file = "snippets/lua.jsonc", name = "Function" },
  ctx = { F = { "python" }, E = { "python", "all" } } } }, "off")
H.ok("#3: an { F, E } context's filetypes are loaded", require("luasnip.session").loaded_fts.python == true)

-- #4: filetype_extend on `all` reaches a window's context at once.
local state = require("snipdex.state")
vim.cmd("enew")
vim.bo.filetype = "markdown"
local before = table.concat(state.context({ win = 0 }).E, ",")
ls.filetype_extend("all", { "allx" })
local after = table.concat(state.context({ win = 0 }).E, ",")
H.ok("#4: filetype_extend on all changes E without an edit", before ~= after and after:find("allx", 1, true) ~= nil, after)

-- #5: integers between 2^53 and 10^16.
local X = require("snipdex.hash")
for _, n in ipairs({ 2 ^ 53, 2 ^ 53 + 2, 9e15, 2 ^ 60 }) do
  local ok, t = pcall(X.json_text, { prefix = "p", body = "b", n = n })
  H.ok("#5: hashing " .. ("%.17g"):format(n) .. " does not raise", ok, t)
end
local P = require("snipdex.policy")
local big = P.decode('{"version":1,"records":[{"collection":"c","file":"f.lua","trigger":"t","nth":9007199254740993,"state":"off"}]}')
H.eq("#5: an nth beyond 2^53 makes a record invalid, kept as written", { #big.records, #big.invalid }, { 0, 1 })
H.done()
