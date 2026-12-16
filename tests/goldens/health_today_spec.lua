-- Golden (design §20 Phase 0): today's NoetherVim snippet health section,
-- over the fixture set, as a baseline for the Phase 5 rewrite (which changes
-- it on purpose: "the later one wins" is G7, the #1451 link is G9).
-- SNIPDEX_RECORD=1 records tests/goldens/health_today.txt.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
local fx = T.fixtures
local nv = vim.env.NOETHERVIM_DIR or vim.fn.expand("~/git/NoetherVim")
H.skip_unless(vim.uv.fs_stat(nv .. "/lua/noethervim/health/snippets.lua"), "NoetherVim checkout not found")
-- The baseline is of the health section before Phase 5 rewrote it on top of
-- snipdex; from then on NoetherVim's live harness holds the expected output
-- (S17), and this file stays as the record of what changed.
H.skip_unless(vim.uv.fs_stat(nv .. "/lua/noethervim/snippets/engine.lua"),
  "NoetherVim's health is snipdex's since Phase 5 (S17 checks it)")
package.path = nv .. "/lua/?.lua;" .. nv .. "/lua/?/init.lua;" .. package.path
vim.opt.rtp:prepend(T.root .. "/tests/goldens/healthprobe")
package.loaded["lazy.core.config"] = { options = { root = T.tmp .. "/lazy" },
  plugins = { ["fx-lua"] = { dir = fx .. "/fx-lua" } } }
package.loaded["noethervim.config"] = {
  get = function() return { snippets_disabled = {
    { ft = "markdown", owner = "fx-lua", file = "luasnippets/markdown.lua", trigger = "fxlow" } } } end,
  user_dir = function() return fx .. "/user" end,
}
local ls = require("luasnip")
ls.setup({ loaders_store_source = true, enable_autosnippets = true })
require("luasnip.loaders.from_lua").load({ paths = { fx .. "/fx-lua/luasnippets", fx .. "/user/LuaSnip" } })
vim.cmd("silent checkhealth snipdexhealth")
local lines = {}
for _, l in ipairs(vim.api.nvim_buf_get_lines(0, 0, -1, false)) do
  l = l:gsub(vim.pesc(vim.fn.fnamemodify(T.root, ":~")), "<snipdex>"):gsub(vim.pesc(T.root), "<snipdex>")
  if not l:match("^=+$") and not l:match("^snipdexhealth:") then lines[#lines + 1] = l end
end
local path = T.root .. "/tests/goldens/health_today.txt"
if vim.env.SNIPDEX_RECORD == "1" then
  vim.fn.writefile(lines, path)
  H.note("recorded %d lines", #lines)
  H.done()
end
H.skip_unless(vim.uv.fs_stat(path), "no golden yet: run with SNIPDEX_RECORD=1")
H.eq("today's health section", lines, vim.fn.readfile(path))
H.done()
