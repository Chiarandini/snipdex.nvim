-- S74: a row reached through filetype_extend is judged as displayed.
-- S77: a snippet file of yours with a syntax error, at startup, after
-- ls.cleanup() and after a save: nothing raises, one notice.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
H.skip_unless(T.blink, "blink.cmp not installed")
local L = require("l2")
local ls = require("luasnip")
local notices = {}
vim.api.nvim_create_autocmd("User", { pattern = "SnipdexNotice", callback = function(ev) notices[#notices + 1] = ev.data end })

-- A root of yours with one broken file beside a good one.
local root = T.tmp .. "/mine"
vim.fn.mkdir(root .. "/markdown", "p")
vim.fn.writefile({ "return { this is not lua" }, root .. "/markdown/broken.lua")
vim.fn.writefile({ 'local ls = require("luasnip")', 'return { ls.snippet("fxgood", { ls.text_node("good") }) }' },
  root .. "/markdown/good.lua")
local snipdex = L.start({ host_defaults = function()
  return { { tier = "plugin", ft = "tex", state = "off" } }
end })
local ok, err = pcall(snipdex.add_user_root, { path = root, label = "mine" })
H.ok("S77: registering a root with a broken file does not raise", ok, err)
ok, err = pcall(L.buf, "markdown")
H.ok("S77: at startup (first load) nothing raises", ok, err)
H.eq("S77: the rest of the root loads", L.tab("fxgood"), "good")
local function refused() return #vim.tbl_filter(function(n) return n.kind == "refused" and n.reason == "load_error" end, notices) end
H.eq("S77: one notice naming the file", { refused(), vim.endswith(notices[#notices].path or "", "broken.lua") }, { 1, true })
-- S74: markdown extended to tex; a tex row is judged as F = {tex}.
local EMPTY = '{\n  "version": 1,\n  "migrated": [],\n  "records": []\n}\n'
local fd = assert(io.open(L.policy_path, "wb"))
fd:write(EMPTY)
fd:close()
snipdex.reread()
ls.filetype_extend("markdown", { "tex" })
L.buf("markdown")
local rt
for _, r in ipairs(snipdex.snippets({ win = 0 })) do
  if r.collection == "fx-runtime" and r.id.name == "runtime one" then rt = r end
end
H.eq("S74: the row reached through tex reads off in tex (D2)", { rt.ft, rt.state }, { "tex", "off" })
local DATE = { collection = "fx-runtime", name = "runtime one" }
local r = snipdex.set({ { selector = DATE, ctx = { ft = rt.ft } } }, "on")
H.eq("S74: <C-y> on it writes for tex", r.results[1].written[1].ft, "tex")
H.eq("S74: it expands in the extended markdown buffer", L.tab("fxrt1"), "one")
snipdex.set({ { selector = DATE, ctx = { ft = rt.ft } } }, "off")
H.eq("S74: <C-x> returns the file to its starting bytes", L.policy(), EMPTY)
ls.filetype_set("markdown", { "markdown" })

-- (S77 continues: the runtime pack is gone after cleanup until it adds again.)
ok, err = pcall(function()
  ls.cleanup()
  vim.wait(300, function() return #(ls.get_snippets("markdown") or {}) > 0 end)
end)
H.ok("S77: after ls.cleanup() nothing raises", ok, err)
vim.cmd("edit " .. root .. "/markdown/broken.lua")
ok, err = pcall(vim.cmd, "silent write")
vim.wait(100)
H.ok("S77: after a save nothing raises", ok, err)
L.buf("markdown")
H.eq("S77: the good file still expands", L.tab("fxgood"), "good")
H.eq("S77: still one notice", refused(), 1)
H.ok("S77: health has the file", next(snipdex.audit().load_errors) ~= nil)

H.done()
