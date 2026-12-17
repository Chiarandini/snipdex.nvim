-- Repro: TreeWatcher:stop() leaves the watchers of subdirectories running,
-- because it walks the string-keyed `dir_watchers` with ipairs. A file
-- created in a subdirectory after stop() is still reported.
vim.opt.rtp:prepend(vim.env.LUASNIP)
local fs_watchers = require("luasnip.loaders.fs_watchers")
local root = vim.fn.tempname()
vim.fn.mkdir(root .. "/markdown", "p")
vim.fn.writefile({ "return {}" }, root .. "/markdown/a.lua")
local seen = {}
local w = fs_watchers.tree(root, 2, {
  new_file = function(p) seen[#seen + 1] = "new " .. vim.fn.fnamemodify(p, ":s?" .. root .. "/??") end,
  change_file = function(p) seen[#seen + 1] = "change " .. vim.fn.fnamemodify(p, ":s?" .. root .. "/??") end,
}, { lazy = false, fs_event_providers = { libuv = true, autocmd = false } })
vim.wait(300)
seen = {}
w:stop()
vim.fn.writefile({ "return {}" }, root .. "/markdown/b.lua")
vim.fn.writefile({ "return {}" }, root .. "/top.lua")
vim.wait(1000, function() return false end, 50)
print("reported after stop(): " .. (#seen > 0 and table.concat(seen, ", ") or "nothing"))
