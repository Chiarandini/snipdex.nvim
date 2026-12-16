-- The converter's other duties (design §17): the listed classes, NoetherVim-
-- tex's options, existing records winning, the toggle file's trimming,
-- pending records (F-CONV), a second start (S19), a second machine (S35)
-- and a damaged policy file (S21's converter half).
local H = require("helpers")
local T = _G.SNIPDEX_TEST
local fx = T.fixtures
local C = require("corpus")
local ls = require("luasnip")
ls.setup({ loaders_store_source = true, enable_autosnippets = true })

-- A NoetherVim-tex stand-in with its optional sets (manifest, default off).
local nvt = T.tmp .. "/plugins/NoetherVim-tex"
vim.fn.mkdir(nvt .. "/LuaSnip/tex", "p")
vim.fn.mkdir(nvt .. "/snippets/acronyms/tex", "p")
vim.fn.mkdir(nvt .. "/snippets/conventions/tex", "p")
vim.fn.writefile({ 'local ls = require("luasnip")', 'return { ls.snippet("fxwlog", { ls.text_node("without loss of generality") }) }' },
  nvt .. "/snippets/acronyms/tex/acronyms.lua")
vim.fn.writefile({ 'local ls = require("luasnip")', 'return { ls.snippet("fxthm", { ls.text_node("thm") }) }' },
  nvt .. "/snippets/conventions/tex/theorems.lua")
vim.fn.writefile({ 'local ls = require("luasnip")', 'return { ls.snippet("fxtex", { ls.text_node("tex") }) }' },
  nvt .. "/LuaSnip/tex/math.lua")
vim.fn.writefile({ vim.json.encode({ version = 1, name = "NoetherVim-tex", collections = {
  { format = "lua", path = "LuaSnip" },
  { id = "conventions", format = "lua", path = "snippets/conventions", default = "off" },
  { id = "acronyms", format = "lua", path = "snippets/acronyms", default = "off" } } }) },
  nvt .. "/snippet-collections.json")
-- Your config, with a LuaSnip/ root.
local cfg = T.tmp .. "/config"
vim.fn.mkdir(cfg .. "/LuaSnip", "p")
vim.fn.writefile({ 'local ls = require("luasnip")', 'return { ls.snippet("fxmine", { ls.text_node("mine") }) }' },
  cfg .. "/LuaSnip/markdown.lua")
local policy_path = cfg .. "/snippet-policy.json"
local toggles = T.tmp .. "/state/snippet-toggles.json"
vim.fn.mkdir(T.tmp .. "/state", "p")
local function read(p) local fd = io.open(p, "rb") if not fd then return nil end local t = fd:read("*a") fd:close() return t end

local list = { { name = "fx-lua", dir = fx .. "/fx-lua" }, { name = "fx-vscode", dir = fx .. "/fx-vscode" },
  { name = "NoetherVim-tex", dir = nvt } }
C.stub_port(list)
local snipdex = require("snipdex")
snipdex.setup({ user_root = cfg .. "/LuaSnip", policy_file = policy_path })
assert(snipdex.attach())
local notices = {}
vim.api.nvim_create_autocmd("User", { pattern = "SnipdexNotice", callback = function(ev) notices[#notices + 1] = ev.data end })

local L = "luasnippets/markdown.lua"
local disabled = {
  { ft = "markdown", owner = "fx-lua", file = L, trigger = "gone" },                     -- unresolved
  { ft = "markdown", owner = "fx-lua", file = L, trigger = "fxiff", nth = 5 },           -- ambiguous
  { ft = "markdown", owner = "fx-vscode", file = "snippets/markdown.json", trigger = "fxdup", nth = 1 }, -- unreliable
  { ft = "markdown", owner = "fx-lua", file = "luasnippets/markdown/more.lua", trigger = "fxsame" }, -- now unnamed
  { ft = "markdown", owner = "config", file = "LuaSnip/markdown.lua", trigger = "fxmine" },  -- yours
  { ft = "markdown", owner = "friendly-snippets", file = "snippets/markdown.json", trigger = "h1" }, -- pending
  { ft = "markdown", owner = "fx-lua", file = L, trigger = "fxlow" },                    -- loses to the toggle
}
vim.fn.writefile({ vim.json.encode({
  { ft = "markdown", owner = "fx-lua", file = L, trigger = "fxlow", state = "on" },
  { ft = "markdown", owner = "fx-vscode", file = "snippets/markdown.json", trigger = "fxh", state = "off" },
  { ft = "markdown", owner = "friendly-snippets", file = "snippets/markdown.json", trigger = "h2", state = "off" },
}) }, toggles)
local tex = { acronyms = true, conventions = false }

local r = snipdex.migrate({ disabled = disabled, toggles = toggles, tex = tex, config_dir = cfg })
H.eq("listed by class", { #r.unresolved, #r.ambiguous, #r.unreliable, #r.unnamed, #r.pending }, { 1, 1, 1, 1, 2 })
local text = read(policy_path)
H.ok("yours: owner = config becomes @user", text:find('{"collection":"@user","file":"markdown.lua","name":"fxmine"', 1, true) ~= nil, text)
H.ok("the toggle beats snippets_disabled on a shared selector", text:find('"name":"fxlow","hint":{"trigger":"fxlow","nth":1},"state":"on"}', 1, true) ~= nil
  and not text:find('"name":"fxlow","hint":{"trigger":"fxlow","nth":1},"state":"off"}', 1, true), text)
H.ok("a toggle off is persistent, with ft kept for a file serving two filetypes",
  text:find('"name":"Heading","ft":"markdown","state":"off"}', 1, true) ~= nil, text)
H.ok("NoetherVim-tex's acronyms option becomes a collection record",
  text:find('{"collection":"NoetherVim-tex/acronyms","state":"on"}', 1, true) ~= nil)
H.eq("its conventions = false writes nothing", text:find("conventions", 1, true), nil)
local _, nmigrated = text:gsub('"sha256:', "")
H.eq("hashes: every processed travelling record, none for pending ones (F-CONV)", nmigrated, 6 + 2)
H.eq("the toggle file keeps only the pending record", vim.json.decode(read(toggles)), {
  { ft = "markdown", owner = "friendly-snippets", file = "snippets/markdown.json", trigger = "h2", state = "off" } })
H.ok("its original is kept once", read(toggles .. ".premigration") ~= nil)
H.ok("one converted notice", #vim.tbl_filter(function(n) return n.kind == "converted" end, notices) == 1)
vim.cmd("enew")
vim.bo.filetype = "tex"
H.ok("acronyms now load and expand", vim.iter(ls.get_snippets("tex")):any(function(s) return s.trigger == "fxwlog" end))

-- S19: a second start does nothing.
local before = read(policy_path)
local r2 = snipdex.migrate({ disabled = disabled, toggles = toggles, tex = tex, config_dir = cfg })
-- already: six processed snippets_disabled entries (the pending one is
-- not hashed) and both NoetherVim-tex options.
H.eq("S19: a second run converts nothing new", { #r2.converted, r2.already, read(policy_path) }, { 0, 8, before })
H.eq("and says which inputs were already in", r2.already_by, { config = 6, tex = 2 })

-- A choice you changed since is never reverted: <C-y> on the converted h.
snipdex.set({ { selector = { collection = "fx-vscode", file = "snippets/markdown.json", name = "Heading", ft = "markdown" },
  ctx = { ft = "markdown" } } }, "on")
local r3 = snipdex.migrate({ disabled = disabled, toggles = toggles, tex = tex, config_dir = cfg })
H.ok("a changed choice is not reverted", not read(policy_path):find('"name":"Heading","ft":"markdown","state":"off"}', 1, true)
  and #r3.converted == 0)

-- Existing records win over a new snippets_disabled entry naming the
-- same snippet (fxlow is on, from the toggle).
local more = vim.list_extend(vim.deepcopy(disabled), { { ft = "markdown", owner = "fx-lua",
  file = L, trigger = "fxlow", line = 1 } })
local r4 = snipdex.migrate({ disabled = more, toggles = toggles, config_dir = cfg })
H.eq("an existing record wins; the new entry is processed and reported", { #r4.kept_existing, r4.already }, { 1, 6 })
H.ok("fxlow stays on", read(policy_path):find('"name":"fxlow","hint":{"trigger":"fxlow","nth":1},"state":"on"}', 1, true) ~= nil)

-- F-CONV: on a machine with friendly-snippets, the pending records convert.
local fr = T.tmp .. "/plugins/friendly-snippets"
vim.fn.mkdir(fr .. "/snippets", "p")
vim.fn.writefile({ '{"contributes":{"snippets":[{"language":"markdown","path":"./snippets/markdown.json"}]}}' }, fr .. "/package.json")
vim.fn.writefile({ '{"Heading 1":{"prefix":"h1","body":"# $0"},"Heading 2":{"prefix":"h2","body":"## $0"}}' }, fr .. "/snippets/markdown.json")
list[#list + 1] = { name = "friendly-snippets", dir = fr }
local r5 = snipdex.migrate({ disabled = more, toggles = toggles, config_dir = cfg })
local t5 = read(policy_path)
H.ok("F-CONV: with the plugin installed, its records convert",
  t5:find('"name":"Heading 1","state":"off"}', 1, true) ~= nil and t5:find('"name":"Heading 2","state":"off"}', 1, true) ~= nil, t5)
H.ok("and the toggle file, now empty, is renamed", r5.toggles_renamed and read(toggles) == nil and read(toggles .. ".migrated") ~= nil)

-- S35: a second machine with the synced policy file and its own toggle file.
vim.fn.writefile({ vim.json.encode({ { ft = "markdown", owner = "fx-lua", file = "luasnippets/markdown/more.lua", state = "off" } }) }, toggles)
local synced = read(policy_path)
local r6 = snipdex.migrate({ disabled = more, toggles = toggles, tex = tex, config_dir = cfg })
local t6 = read(policy_path)
H.ok("S35: its toggles merge in", t6:find('{"collection":"fx-lua","file":"markdown/more.lua","state":"off"}', 1, true) ~= nil, t6)
-- already: all eight snippets_disabled entries (friendly's too, since
-- F-CONV) and both NoetherVim-tex options.
H.eq("S35: migrated keeps the synced inputs from converting again", r6.already, 10)
local kept = true
for line in synced:gmatch("[^\n]+") do
  if line:match("^{") and not t6:find(line:gsub(",$", ""), 1, true) then kept = false end
end
H.ok("S35: nothing of the first machine's is lost", kept)

-- S21: a damaged policy file: the converter does not run.
vim.fn.writefile({ vim.json.encode({ { ft = "markdown", owner = "fx-lua", file = L, trigger = "fxhigh", state = "off" } }) }, toggles)
local fd = assert(io.open(policy_path, "wb"))
fd:write("{ <<<<<<< HEAD\n")
fd:close()
snipdex.reread()
local r7 = snipdex.migrate({ toggles = toggles, config_dir = cfg })
H.eq("S21: refused on a damaged file; nothing removed from the toggle file", { r7.refused, #vim.json.decode(read(toggles)) },
  { "damaged", 1 })
H.done()
