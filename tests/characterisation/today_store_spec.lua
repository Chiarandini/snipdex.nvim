-- Characterisation (design §17, M-DIFF oracle, Phase 0): what today's
-- NoetherVim switches off for each kind of record it can hold, run through
-- its own modules (lua/noethervim/snippets/) over the fixtures. Phase 4's
-- converter is checked against these sets. SNIPDEX_RECORD=1 records
-- tests/characterisation/today_store.json.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
local fx = T.fixtures
local nv = vim.env.NOETHERVIM_DIR or vim.fn.expand("~/git/NoetherVim")
H.skip_unless(vim.uv.fs_stat(nv .. "/lua/noethervim/snippets/store.lua"), "NoetherVim checkout not found")
package.path = nv .. "/lua/?.lua;" .. nv .. "/lua/?/init.lua;" .. package.path

local disabled = {}
package.loaded["lazy.core.config"] = { options = { root = T.tmp .. "/lazy" }, plugins = {
  ["fx-lua"] = { dir = fx .. "/fx-lua" }, ["fx-vscode"] = { dir = fx .. "/fx-vscode" } } }
package.loaded["noethervim.config"] = { get = function() return { snippets_disabled = disabled } end,
  user_dir = function() return nil end }
package.loaded["noethervim.util"] = { write_state = function(path, lines)
  vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p"); vim.fn.writefile(lines, path) end }
local toggles = vim.fn.stdpath("state") .. "/noethervim/snippet-toggles.json"
local function set_toggles(list)
  vim.fn.mkdir(vim.fn.fnamemodify(toggles, ":h"), "p")
  vim.fn.writefile({ vim.json.encode(list) }, toggles)
end

local ls = require("luasnip")
ls.setup({ loaders_store_source = true, enable_autosnippets = true })
require("luasnip.loaders.from_lua").load({ paths = { fx .. "/fx-lua/luasnippets" } })
require("luasnip.loaders.from_vscode").load({ paths = { fx .. "/fx-vscode" } })
local store = require("noethervim.snippets.store")

local maths_line
for _, s in ipairs(ls.get_snippets("markdown")) do
  if s.name == "fxiff maths" then maths_line = ls.snippet_source.get(s).line end
end

local function off_set()
  local want = store.wanted()
  local out = {}
  for snip, w in pairs(want) do
    if w.state == "off" then
      local src = ls.snippet_source.get(snip)
      out[#out + 1] = ("%s %s %s (%s)"):format(snip.trigger, snip.name or "", w.source,
        src and vim.fn.fnamemodify(src.file, ":t") or "?")
    end
  end
  table.sort(out)
  return out
end

local scenarios = {
  { "config: one trigger", { { ft = "markdown", owner = "fx-lua", file = "luasnippets/markdown.lua", trigger = "fxlow" } }, {} },
  { "config: nth picks the second fxiff", { { ft = "markdown", owner = "fx-lua", file = "luasnippets/markdown.lua", trigger = "fxiff", nth = 2 } }, {} },
  { "config: a trigger without nth means every match", { { ft = "markdown", owner = "fx-lua", file = "luasnippets/markdown.lua", trigger = "fxiff" } }, {} },
  { "config: an old line-based record", { { ft = "markdown", owner = "fx-lua", file = "luasnippets/markdown.lua", trigger = "fxiff", line = maths_line } }, {} },
  { "config: a whole file", { { ft = "markdown", owner = "fx-lua", file = "luasnippets/markdown/more.lua" } }, {} },
  { "config: no ft covers every filetype the file serves", { { owner = "fx-vscode", file = "snippets/global.json", trigger = "fxdate" } }, {} },
  { "config: a trigger now unnamed", { { ft = "markdown", owner = "fx-lua", file = "luasnippets/markdown/more.lua", trigger = "fxsame" } }, {} },
  { "config: nth on a JSON file", { { ft = "markdown", owner = "fx-vscode", file = "snippets/markdown.json", trigger = "fxdup", nth = 1 } }, {} },
  { "toggle: off", {}, { { ft = "markdown", owner = "fx-vscode", file = "snippets/markdown.json", trigger = "fxh", state = "off" } } },
  { "toggle: on beats config off", { { ft = "markdown", owner = "fx-lua", file = "luasnippets/markdown.lua", trigger = "fxlow" } },
    { { ft = "markdown", owner = "fx-lua", file = "luasnippets/markdown.lua", trigger = "fxlow", state = "on" } } },
  { "toggle: a whole file, one snippet back on", {}, {
    { ft = "markdown", owner = "fx-lua", file = "luasnippets/markdown/more.lua", state = "off" },
    { ft = "markdown", owner = "fx-vscode", file = "snippets/markdown.json", state = "off" },
    { ft = "markdown", owner = "fx-vscode", file = "snippets/markdown.json", trigger = "fxh", state = "on" } } },
}
local got = {}
for _, sc in ipairs(scenarios) do
  disabled = sc[2]
  set_toggles(sc[3])
  got[sc[1]] = off_set()
end
-- Last, because loaded snippets persist: a copy made by today's system.
disabled = {}
set_toggles({})
require("luasnip.loaders.from_lua").load({ paths = { T.root .. "/tests/characterisation/user_copy/LuaSnip" } })
got["replaces: an old-shape copy"] = off_set()

local path = T.root .. "/tests/characterisation/today_store.json"
local names = vim.tbl_map(function(s) return s[1] end, scenarios)
names[#names + 1] = "replaces: an old-shape copy"
if vim.env.SNIPDEX_RECORD == "1" then
  local out = { "{" }
  for i, n in ipairs(names) do
    out[#out + 1] = ("  %s: %s%s"):format(vim.json.encode(n), vim.json.encode(got[n]), i < #names and "," or "")
  end
  out[#out + 1] = "}"
  vim.fn.writefile(out, path)
  for _, n in ipairs(names) do H.note("%-52s %s", n, table.concat(got[n], "; ")) end
  H.done()
end
H.skip_unless(vim.uv.fs_stat(path), "no oracle yet: run with SNIPDEX_RECORD=1")
local want = vim.json.decode(table.concat(vim.fn.readfile(path), "\n"))
for _, n in ipairs(names) do H.eq(n, got[n], want[n]) end
H.done()
