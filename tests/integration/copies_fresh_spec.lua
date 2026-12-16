-- S39: a fresh config without LuaSnip/: copy, save, and the copy expands
-- without a restart. S55: a dev checkout changed outside lazy, then its
-- filetype opened after a restart: the copy reads expired, with the notice.
-- An unknown hash tag reads untracked.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
H.skip_unless(T.blink, "blink.cmp not installed")
local fx = T.fixtures
local L = require("l2")

local root = T.tmp .. "/fresh/LuaSnip"
H.ok("the root does not exist", vim.uv.fs_stat(root) == nil)
local dev = T.tmp .. "/dev/fx-updatable"
vim.fn.mkdir(dev, "p")
vim.system({ "cp", "-R", fx .. "/fx-updatable/v1/luasnippets", dev .. "/luasnippets" }):wait()
local plugins = { { name = "fx-updatable", dir = dev } }
local snipdex = L.start({ user_root = root, plugins = plugins })
local function row(ft, trig, collection)
  for _, r in ipairs(snipdex.snippets({ ft = ft })) do
    if vim.tbl_contains(r.triggers, trig) and (not collection or r.collection == collection) then return r end
  end
end

L.buf("markdown")
local r = snipdex.copy(row("markdown", "fxh", "fx-vscode").id, { ft = "markdown" })
vim.api.nvim_buf_call(r.buf, function()
  vim.cmd([[silent %s/# \${0}/fresh ${0}/]])
  vim.cmd("silent write")
end)
vim.wait(1000, function() return row("markdown", "fxh", "@user") ~= nil end)
L.buf("markdown")
H.eq("S39: the first copy in a fresh config expands without a restart", L.tab("fxh"), "fresh ")

-- S55: copy from the dev checkout, then change it outside lazy.
r = snipdex.copy(row("markdown", "fxup", "fx-updatable").id, { ft = "markdown" })
vim.api.nvim_buf_call(r.buf, function() vim.cmd("silent write") end)
vim.wait(500, function() return row("markdown", "fxup", "@user") ~= nil end)
vim.fn.writefile({ 'local ls = require("luasnip")', 'return { ls.snippet({ trig = "fxup" }, { ls.text_node("changed") }) }' },
  dev .. "/luasnippets/markdown.lua")
local out = L.child([[
  local L = ...
  local n = 0
  vim.api.nvim_create_autocmd("User", { pattern = "SnipdexNotice", callback = function(ev)
    if ev.data.kind == "expired" then n = n + 1 end
  end })
  L.buf("markdown")
  vim.wait(300, function() return n > 0 end)
  local st
  for _, r in ipairs(require("snipdex").snippets({ ft = "markdown" })) do
    if r.collection == "@user" and vim.tbl_contains(r.triggers, "fxup") then st = r.copy and r.copy.status end
  end
  return n .. "|" .. tostring(st)
]], plugins, root)
H.eq("S55: after a restart, opening the filetype marks the copy expired, once", out, "1|expired")

-- An unknown hash tag: untracked, never expired.
local f = root .. "/markdown/fx-updatable.lua"
local text = table.concat(vim.fn.readfile(f), "\n"):gsub("snipdex1:sha256:%x+", "snipdex9:sha3:abc")
vim.fn.writefile(vim.split(text, "\n"), f)
vim.cmd("edit! " .. f)
vim.cmd("silent write")
vim.wait(300)
H.eq("a copy with an unknown hash tag reads untracked", row("markdown", "fxup", "@user").copy.status, "untracked")
H.done()
