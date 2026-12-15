-- Measures one run of a NoetherVim (Phase 0 baseline, design §21.7) and
-- appends a JSON line to $SNIPDEX_PERF_OUT. Quits without writing sessions.
local out = {}
local function ms(t0) return (vim.uv.hrtime() - t0) / 1e6 end

-- First InsertEnter in markdown: LuaSnip and the snippets load here.
local t0 = vim.uv.hrtime()
vim.api.nvim_feedkeys(vim.keycode("i<Esc>"), "tx", false)
out.first_insert_ms = ms(t0)

-- One blink snippet-menu request, fresh source cache.
local ok_src, src = pcall(require, "blink.cmp.sources.snippets.luasnip")
if ok_src then
  local s = src.new({})
  t0 = vim.uv.hrtime()
  local n = 0
  s:get_completions({ line = "fx", cursor = { 1, 3 } }, function(r) n = #r.items end)
  out.blink_request_ms = ms(t0)
  out.blink_items = n
end

-- Building today's snippet picker items (Snacks needs a UI to show it).
local ls_ok, ls = pcall(require, "luasnip")
if ls_ok then
  local count = 0
  t0 = vim.uv.hrtime()
  local id = require("noethervim.snippets.id")
  for _, kind in ipairs({ "snippets", "autosnippets" }) do
    for ft, list in pairs(ls.get_snippets(nil, { type = kind }) or {}) do
      for _, snip in ipairs(list) do if not snip.invalidated then id.identity(snip, ft); count = count + 1 end end
    end
  end
  out.picker_items_ms = ms(t0)
  out.loaded_snippets = count
end

local f = io.open(vim.env.SNIPDEX_PERF_OUT, "a")
f:write(vim.json.encode(out) .. "\n")
f:close()
pcall(function() require("persistence").stop() end)
vim.g.minisessions_disable = true
vim.cmd("qa!")
