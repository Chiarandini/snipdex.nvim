-- Child for the Phase 2 budget: the median of 15 blink menu requests in
-- markdown over the large corpus, with snipdex (SNIPDEX_PERF=on) or
-- without it (plain LuaSnip loaders, the baseline).
local T = _G.SNIPDEX_TEST
local C = require("corpus")
local ls = require("luasnip")
if vim.env.SNIPDEX_PERF == "on" then
  assert(C.load_full())
else
  ls.setup({ loaders_store_source = true, enable_autosnippets = true })
  local fx = T.fixtures
  require("luasnip.loaders.from_vscode").lazy_load({ paths = { T.friendly, fx .. "/fx-vscode" } })
  require("luasnip.loaders.from_lua").lazy_load({ paths = { fx .. "/fx-lua/luasnippets", fx .. "/user/LuaSnip" } })
end
vim.cmd("enew")
vim.bo.filetype = "markdown"
vim.wait(50)
local src = require("blink.cmp.sources.snippets.luasnip").new({})
local line = "x"
vim.api.nvim_buf_set_lines(0, 0, -1, false, { line })
vim.api.nvim_win_set_cursor(0, { 1, 1 })
local function request()
  local n
  src:get_completions({ line = line, cursor = { 1, 2 }, bufnr = 0 }, function(r) n = #r.items end)
  return n
end
request() -- builds blink's cache
local times, n = {}, 0
for _ = 1, 15 do
  local t0 = vim.uv.hrtime()
  n = request()
  times[#times + 1] = (vim.uv.hrtime() - t0) / 1e6
end
table.sort(times)
io.stdout:write(("%.3f %d"):format(times[8], n))
os.exit(0)
