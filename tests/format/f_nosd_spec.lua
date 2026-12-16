-- F-NOSD (design §21.5a): a copy file loads, its snippets expanding, with
-- snipdex absent from the runtimepath (the pcall header, §12.1).
local H = require("helpers")
local T = _G.SNIPDEX_TEST
local L = require("l2")
local root = L.config .. "/LuaSnip"
vim.fn.mkdir(root, "p")
local snipdex = L.start({ user_root = root })
L.buf("markdown")
local function id(trig, collection)
  for _, r in ipairs(snipdex.snippets({ ft = "markdown" })) do
    if vim.tbl_contains(r.triggers, trig) and r.collection == collection then return r.id end
  end
end
for _, c in ipairs({ { "fxh", "fx-vscode" }, { "fxbold", "fx-vscode" }, { "fxmain", "fx-manifest" } }) do
  local r = snipdex.copy(id(c[1], c[2]), { ft = "markdown" })
  vim.api.nvim_buf_call(r.buf, function() vim.cmd("silent write") end)
end
local env = vim.fn.environ()
env.SNIPDEX_NOSD_ROOT = root
env.SNIPDEX_NOSD_TRIGS = "fxh,fxb,fxmain"
local res = vim.system({ "nvim", "--headless", "--clean", "--cmd", "set rtp^=" .. T.luasnip, "-l",
  T.root .. "/tests/format/nosd_child.lua" }, { env = env, text = true }):wait()
H.eq("F-NOSD: without snipdex, the copies load and expand", res.stdout, "snipdex absent|# |****|main")
if res.stdout == "" then H.note("%s", res.stderr) end
H.done()
