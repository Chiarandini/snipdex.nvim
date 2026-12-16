-- More copies (design §12): S32, S53, S56, S72, S78, F-LINK, and the
-- staleness rows for JSON originals, single- and multi-prefix.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
H.skip_unless(T.blink, "blink.cmp not installed")
local fx = T.fixtures
local C = require("corpus")
local L = require("l2")
local ls = require("luasnip")

local root = L.config .. "/LuaSnip"
vim.fn.mkdir(root, "p")
local lazy = T.tmp .. "/lazy"
-- A JSON plugin that updates (v1 -> v2 body changed -> v3 keys renamed).
local ju = lazy .. "/fx-jsonup"
local function jtree(v)
  vim.fn.mkdir(ju .. "/snippets", "p")
  vim.fn.writefile({ '{"contributes":{"snippets":[{"language":"markdown","path":"./snippets/markdown.json"}]}}' },
    ju .. "/package.json")
  local up, multi = v == "v3" and "Up2" or "Up", v == "v3" and "Multi2" or "Multi"
  local body = v == "v1" and "one" or "two"
  vim.fn.writefile({ vim.json.encode({ [up] = { prefix = "fxju", body = body },
    [multi] = { prefix = { "fxjm1", "fxjm2" }, body = "m-" .. body } }) }, ju .. "/snippets/markdown.json")
end
jtree("v1")
-- Two LaTeX files sharing a key (S56).
local two = lazy .. "/fx-twofiles"
vim.fn.mkdir(two .. "/snippets", "p")
vim.fn.writefile({ '{"contributes":{"snippets":[{"language":"tex","path":"./snippets/a.json"},{"language":"tex","path":"./snippets/b.json"}]}}' },
  two .. "/package.json")
vim.fn.writefile({ '{"Itemize":{"prefix":"fxitem","body":"A"}}' }, two .. "/snippets/a.json")
vim.fn.writefile({ '{"Itemize":{"prefix":"fxitemb","body":"B"}}' }, two .. "/snippets/b.json")
-- fx-updatable at v3, markdown not yet opened (S32).
local upd = lazy .. "/fx-updatable"
vim.fn.mkdir(upd, "p")
vim.system({ "cp", "-R", fx .. "/fx-updatable/v3/luasnippets", upd .. "/luasnippets" }):wait()
C.installed_root = lazy

local notices = {}
vim.api.nvim_create_autocmd("User", { pattern = "SnipdexNotice", callback = function(ev) notices[#notices + 1] = ev.data end })
local function count(kind) return #vim.tbl_filter(function(n) return n.kind == kind end, notices) end

-- S32 first: the removed file belongs to a filetype not opened yet.
local snipdex = L.start({ user_root = root, plugins = {
  { name = "fx-jsonup", dir = ju }, { name = "fx-twofiles", dir = two }, { name = "fx-updatable", dir = upd } } })
local function lines(buf) return vim.api.nvim_buf_get_lines(buf, 0, -1, false) end
local function save(buf)
  vim.api.nvim_buf_call(buf, function() vim.cmd("silent write") end)
  vim.wait(300, function() return false end)
end
local function row(ft, trig, collection)
  for _, r in ipairs(snipdex.snippets({ ft = ft })) do
    if vim.tbl_contains(r.triggers, trig) and (not collection or r.collection == collection) then return r end
  end
end
L.buf("tex")
os.remove(upd .. "/luasnippets/markdown.lua")
vim.api.nvim_exec_autocmds("User", { pattern = "LazyUpdate" })
vim.wait(100)
local ok, err = pcall(L.buf, "markdown")
H.ok("S32: opening the removed file's filetype raises nothing", ok, err)
H.eq("S32: its snippets are absent", row("markdown", "fxup2", "fx-updatable"), nil)
H.eq("S32: a record naming it is orphaned",
  require("snipdex.identity").resolve({ collection = "fx-updatable", file = "markdown.lua", name = "fxup2" }).status,
  "orphaned")

-- JSON staleness, single and multi prefix.
L.buf("markdown")
local up, multi = row("markdown", "fxju", "fx-jsonup"), row("markdown", "fxjm1", "fx-jsonup")
for _, o in ipairs({ up, multi }) do
  local r = snipdex.copy(o.id, { ft = "markdown" })
  save(r.buf)
end
L.buf("markdown")
local cu, cm = row("markdown", "fxju", "@user"), row("markdown", "fxjm1", "@user")
H.eq("[JSON] fresh copies read identical", { cu.copy.status, cm.copy.status }, { "identical", "identical" })
jtree("v2")
vim.api.nvim_exec_autocmds("User", { pattern = "LazyUpdate" })
vim.wait(500, function() return count("expired") > 0 end)
cu, cm = row("markdown", "fxju", "@user"), row("markdown", "fxjm1", "@user")
H.eq("[JSON] v2: both expired, one notice", { cu.copy.status, cm.copy.status, count("expired") }, { "expired", "expired", 1 })
H.ok("[JSON] the diff side shows the new body", table.concat(snipdex.original(up.id).text, "\n"):find("two", 1, true) ~= nil)
for _, c in ipairs({ cu, cm }) do save(snipdex.acknowledge(c.id).buf) end
L.buf("markdown")
H.eq("[JSON] acknowledged: tracked again, not identical (the bodies differ)",
  { row("markdown", "fxju", "@user").copy.status, row("markdown", "fxjm1", "@user").copy.status }, { "ok", "ok" })
jtree("v3")
vim.api.nvim_exec_autocmds("User", { pattern = "LazyUpdate" })
vim.wait(500, function() return count("orphaned") >= 2 end)
cu, cm = row("markdown", "fxju", "@user"), row("markdown", "fxjm1", "@user")
H.eq("[JSON] v3: both orphaned, a notice each", { cu.copy.status, cm.copy.status, count("orphaned") }, { "orphaned", "orphaned", 2 })
H.eq("[JSON] they still expand", { L.tab("fxju"), L.tab("fxjm2") }, { "one", "m-one" })
local un = snipdex.acknowledge(cm.id)
H.ok("[JSON] unlink leaves a plain ms() of yours", un.unlinked
  and table.concat(lines(un.buf), "\n"):find("ms({ { trig = \"fxjm1\" }", 1, true) ~= nil)

-- S56: one key in two files: the second copy's name gets a suffix.
L.buf("tex")
local a, b = row("tex", "fxitem", "fx-twofiles"), row("tex", "fxitemb", "fx-twofiles")
snipdex.copy(a.id, { ft = "tex" })
local rb = snipdex.copy(b.id, { ft = "tex" })
local text = table.concat(lines(rb.buf), "\n")
H.ok("S56: the second copy is named with a suffix", text:find('name = "Itemize (2)"', 1, true) ~= nil, text)
H.ok("S56: each links its own original", text:find('file = "snippets/a.json", name = "Itemize"', 1, true) ~= nil
  and text:find('file = "snippets/b.json", name = "Itemize"', 1, true) ~= nil)
save(rb.buf)

-- S53 and S72: fx-vscode entries with luasnip fields and awkward bodies.
L.buf("markdown")
local want = {}
for _, key in ipairs({ "Leading newline", "Trailing empty line", "Brackets", "Ends in bracket" }) do
  local rr
  for _, r in ipairs(snipdex.snippets({ ft = "markdown" }, { collection = "fx-vscode" })) do
    if r.id.name == key then rr = r end
  end
  vim.cmd("enew!")
  vim.bo.filetype = "markdown"
  vim.api.nvim_feedkeys(vim.keycode("i" .. rr.triggers[1] .. "<C-k><Esc>"), "tx", false)
  want[key] = table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n")
  if ls.session.current_nodes[vim.api.nvim_get_current_buf()] then pcall(ls.unlink_current) end
  local c = snipdex.copy(rr.id, { ft = "markdown" })
  save(c.buf)
  want[key] = { trig = rr.triggers[1], text = want[key] }
end
for _, key in ipairs({ "Greedy b", "Auto arrow" }) do
  for _, r in ipairs(snipdex.snippets({ ft = "markdown" }, { collection = "fx-vscode" })) do
    if r.id.name == key then save(snipdex.copy(r.id, { ft = "markdown" }).buf) end
  end
end
L.buf("markdown")
for key, w in pairs(want) do
  vim.cmd("enew!")
  vim.bo.filetype = "markdown"
  vim.api.nvim_feedkeys(vim.keycode("i" .. w.trig .. "<C-k><Esc>"), "tx", false)
  local got = table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, false), "\n")
  if ls.session.current_nodes[vim.api.nvim_get_current_buf()] then pcall(ls.unlink_current) end
  H.eq("S72: the copy of " .. key .. " expands exactly as the original did", got, w.text)
  local orig_row
  for _, rr in ipairs(snipdex.snippets({ ft = "markdown" }, { collection = "fx-vscode" })) do
    if rr.id.name == key then orig_row = rr end
  end
  H.eq("S72: and the original reads replaced: " .. key, orig_row and orig_row.state, "replaced")
end
local function copy_inst(trig)
  for _, kind in ipairs({ "snippets", "autosnippets" }) do
    for _, s in ipairs(ls.get_snippets("markdown", { type = kind })) do
      local info = require("snipdex.intake").info(s)
      if s.trigger == trig and info and info.collection == "@user" and require("snipdex.intake").alive(s) then
        return s, info
      end
    end
  end
end
local greedy = copy_inst("b")
local arrow, arrow_info = copy_inst("fx->")
H.eq("S53: the copy keeps priority 5000 (at your tier's offset)", greedy and greedy.priority, 25000)
H.eq("S53: and autotrigger, as an autosnippet", arrow_info and arrow_info.kind, "autosnippets")
H.eq("S53: and wordTrig = false", arrow and rawget(arrow, "wordTrig"), false)

-- S78 and F-LINK: hand-written links.
local hand = root .. "/markdown/hand.lua"
vim.fn.writefile({
  'local ok_sd, sd = pcall(require, "snipdex")',
  "local replaces = ok_sd and sd.replaces or function(_, snip) return snip end",
  'local ls = require("luasnip")',
  "return {",
  '  replaces({ owner = "fx-lua", file = "luasnippets/markdown.lua", trigger = "fxhigh" },',
  '    ls.snippet({ trig = "fxhigh" }, { ls.text_node("old shape") })),',
  '  replaces({ collection = "fx-vscode", file = "snippets/markdown.json", name = "Vars", except = "tex" },',
  '    ls.snippet({ trig = "fxvars" }, { ls.text_node("narrowed") })),',
  '  replaces({ collection = "fx-vscode", file = "snippets/markdown.json", name = "Heading", _note = "mine" },',
  '    ls.snippet({ trig = "fxh" }, { ls.text_node("noted") })),',
  "}",
}, hand)
vim.cmd("edit " .. hand)
vim.cmd("silent write")
vim.wait(300)
L.buf("markdown")
local old = row("markdown", "fxhigh", "@user")
H.eq("S78: an old-shape copy reads untracked, never expired", old.copy.status, "untracked")
H.eq("S78: and replaces its original by the old rules", row("markdown", "fxhigh", "fx-lua").state, "replaced")
local acked = snipdex.acknowledge(old.id)
local htext = table.concat(lines(acked.buf), "\n")
H.ok("S78: <A-a> records a hash, the link becoming a tracked one",
  htext:find('{ collection = "fx-lua", file = "markdown.lua", name = "fxhigh", hint = { trigger = "fxhigh", nth = 1 }, hash = "snipdex1:sha256:', 1, true) ~= nil, htext)
save(acked.buf)
L.buf("markdown")
H.eq("S78: after saving, tracked", row("markdown", "fxhigh", "@user").copy.status, "ok")
local vars = row("markdown", "fxvars", "fx-vscode")
H.ok("F-LINK: a link with an unknown field replaces nothing (only shadowed by your same trigger)",
  vars.state ~= "replaced" and vars.replaced_by == nil, vars.state)
H.ok("F-LINK: and is reported", next(snipdex.audit().invalid_links) ~= nil)
H.eq("F-LINK: a _ field is fine", row("markdown", "fxh", "fx-vscode").state, "replaced")
H.done()
