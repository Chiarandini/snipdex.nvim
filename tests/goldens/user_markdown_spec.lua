-- Golden (design S26, Phase 0): your own `b` and `i` markdown snippets, as
-- they expand today, from ~/.config/nvim/LuaSnip/markdown.lua (read only).
-- Phase 5 must leave these outputs unchanged.
local H = require("helpers")
local root = vim.env.SNIPDEX_USER_SNIPPETS or vim.fn.expand("~/.config/nvim/LuaSnip")
H.skip_unless(vim.uv.fs_stat(root .. "/markdown.lua"), "no user markdown.lua at " .. root)
local ls = require("luasnip")
ls.setup({ cut_selection_keys = "<Tab>", update_events = "TextChanged,TextChangedI" })
require("luasnip.loaders.from_lua").load({ paths = { root }, include = { "markdown" } })
vim.keymap.set({ "i", "s" }, "<C-k>", function() ls.expand() end)
vim.keymap.set({ "i", "s" }, "<C-j>", function() ls.jump(1) end)

local function run(line, col, keys)
  vim.cmd("enew!")
  vim.bo.filetype = "markdown"
  vim.api.nvim_buf_set_lines(0, 0, -1, false, { line })
  vim.api.nvim_win_set_cursor(0, { 1, col })
  H.feed(keys)
  vim.cmd("stopinsert")
  return vim.api.nvim_buf_get_lines(0, 0, 1, false)[1]
end

H.eq("b, typed", run("x ", 0, "Ab<C-k>word<C-j>Z"), "x **word**Z")
H.eq("i, typed", run("x ", 0, "Ai<C-k>word<C-j>Z"), "x _word_Z")
H.eq("b, around a selection", run("x word y", 2, "viw<Tab>b<C-k><C-j>Z"), "x **word**Z y")
H.eq("i, around a selection", run("x two words y", 2, "vee<Tab>i<C-k><C-j>Z"), "x _two words_Z y")
H.eq("no expansion mid-word", run("", 0, "Averb<C-k>"), "verb")
H.done()
