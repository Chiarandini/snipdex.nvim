-- File protection is decided on BufReadPost, which runs for the file
-- Neovim starts on: a file no snippet loader reads (a markdown note)
-- leaves snipdex's catalog unloaded; a plugin's snippet file is still
-- protected.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
local C = require("corpus")
C.stub_port(C.plugins())
local snipdex = require("snipdex")
snipdex.setup({ user_root = false, policy_file = false })

local note = T.tmp .. "/note.md"
vim.fn.writefile({ "# a note" }, note)
vim.cmd("edit " .. vim.fn.fnameescape(note))
H.eq("a markdown file loads nothing of the catalog", package.loaded["snipdex.protect"], nil)
H.eq("nor the catalog itself", package.loaded["snipdex.catalog"] == nil or require("snipdex.catalog").list == nil
  or #require("snipdex.catalog").list() == 0, true)

vim.cmd("edit " .. vim.fn.fnameescape(T.fixtures .. "/fx-vscode/snippets/markdown.json"))
H.eq("a plugin's snippet file is still decided", vim.b.snipdex_checked ~= false and vim.bo.readonly, true)
H.done()
