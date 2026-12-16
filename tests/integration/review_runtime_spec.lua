-- Fixes from the independent review after Phase 3 (2026-12-15), runtime
-- half: C1, C2, C5, C6, C7.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
H.skip_unless(T.blink, "blink.cmp not installed")
local C = require("corpus")
local L = require("l2")
local ls = require("luasnip")
local intake, state = require("snipdex.intake"), require("snipdex.state")

-- A plugin whose one JSON file serves markdown and rmd.
local two = T.tmp .. "/lazy/fx-twoft"
vim.fn.mkdir(two .. "/s", "p")
vim.fn.writefile({ '{"contributes":{"snippets":[{"language":["markdown","rmd"],"path":"./s/m.json"}]}}' }, two .. "/package.json")
vim.fn.writefile({ '{"Z":{"prefix":"fxzz","body":"zed"}}' }, two .. "/s/m.json")
local root = L.config .. "/LuaSnip"
vim.fn.mkdir(root, "p")
local snipdex = L.start({ user_root = root, plugins = { { name = "fx-twoft", dir = two } },
  host_defaults = function() return { { tier = "plugin", ft = "tex", state = "off" } } end })
local function alive(ft, trig)
  local n = 0
  for _, s in ipairs(ls.get_snippets(ft) or {}) do
    if s.trigger == trig and intake.alive(s) then n = n + 1 end
  end
  return n
end

-- C1: the file goes; both filetypes lose it.
L.buf("markdown")
L.buf("rmd")
H.eq("C1: loaded in both filetypes", { alive("markdown", "fxzz"), alive("rmd", "fxzz") }, { 1, 1 })
os.remove(two .. "/s/m.json")
require("snipdex.reload").pass()
H.eq("C1: after removal, gone from both", { alive("markdown", "fxzz"), alive("rmd", "fxzz") }, { 0, 0 })

-- C5: a your-roots pass and a full pass in one tick: the full one runs.
local reload = require("snipdex.reload")
local seen = {}
local orig = reload.pass
reload.pass = function(only_user) seen[#seen + 1] = only_user and "user" or "full" return orig(only_user) end
reload.schedule(true)
reload.schedule(false)
vim.wait(100, function() return #seen > 0 end)
reload.pass = orig
H.eq("C5: one pass, full", seen, { "full" })

-- C6: filetype_extend takes effect without an edit.
L.buf("markdown")
local rt
for _, s in ipairs(ls.get_snippets("tex") or {}) do
  if s.trigger == "fxrt1" and intake.alive(s) then rt = s end
end
H.eq("C6: a tex snippet does not apply in plain markdown", state.result(rt, state.context({ win = 0 })).applies, false)
ls.filetype_extend("markdown", { "tex" })
local r = state.result(rt, state.context({ win = 0 }))
H.eq("C6: right after filetype_extend it applies, off by the tex default", { r.applies, r.state }, { true, "off" })
H.eq("C6: and its menu wrapper says so", rt.show_condition("fx"), false)
ls.filetype_set("markdown", { "markdown" })

-- C2: two originals keyed {trigger, nth} in one file are two copies.
L.buf("markdown")
local auto = { collection = "fx-lua", file = "markdown.lua", trigger = ";fxa", nth = 1 }
local prose = { collection = "fx-lua", file = "markdown.lua", trigger = "fxiff", nth = 1 }
local c1 = snipdex.copy(auto, { ft = "markdown" })
vim.api.nvim_buf_call(c1.buf, function() vim.cmd("silent write") end)
vim.wait(300)
local c2 = snipdex.copy(prose, { ft = "markdown" })
H.ok("C2: the second is copied, not mistaken for the first", not c2.existing and not c2.pending and c2.line ~= nil, vim.inspect(c2))
vim.api.nvim_buf_call(c2.buf, function() vim.cmd("silent write") end)
vim.wait(300)
-- An unsaved link with nth = 12 is not the copy of nth = 1.
local dest = c2.path
local b = vim.fn.bufadd(dest)
vim.fn.bufload(b)
local lines = vim.api.nvim_buf_get_lines(b, 0, -1, false)
local text = table.concat(lines, "\n"):gsub('trigger = "fxiff", nth = 1,', 'trigger = "fxiff", nth = 12,')
vim.api.nvim_buf_set_lines(b, 0, -1, false, vim.split(text, "\n"))
local c3 = snipdex.copy({ collection = "fx-lua", file = "markdown.lua", trigger = "fxiff", nth = 2 }, { ft = "markdown" })
H.ok("C2: nth = 2 is not found as pending in a line holding nth = 12", not c3.pending, vim.inspect(c3))

-- C7: the reach names a filetype your record still keeps apart.
local EMPTY = '{\n  "version": 1,\n  "migrated": [],\n  "records": []\n}\n'
local fd = assert(io.open(L.policy_path, "wb"))
fd:write('{\n  "version": 1,\n  "records": [\n{"collection":"fx-vscode","state":"off"},\n{"collection":"fx-vscode","ft":"tex","state":"off"}\n  ]\n}\n')
fd:close()
snipdex.reread()
L.buf("markdown")
local res = L.set({ collection = "fx-vscode" }, "on")
H.eq("C7: on everywhere except tex", res.results[1].reach.text, "on everywhere except tex")
H.done()
