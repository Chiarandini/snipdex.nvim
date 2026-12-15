-- Spike S9 (design §17, §22): today's NoetherVim records (a snippets_disabled
-- entry and the machine toggle file) can be resolved by loading only the
-- filetypes they name: no buffer, no InsertEnter. Runs today's own modules
-- (lua/noethervim/snippets/) against the fixtures, with lazy's registry and
-- NoetherVim's config stubbed.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
local fx = T.fixtures
local nv = vim.env.NOETHERVIM_DIR or vim.fn.expand("~/git/NoetherVim")
H.skip_unless(vim.uv.fs_stat(nv .. "/lua/noethervim/snippets/store.lua"), "NoetherVim checkout not found")
package.path = nv .. "/lua/?.lua;" .. nv .. "/lua/?/init.lua;" .. package.path

package.loaded["lazy.core.config"] = {
  options = { root = T.tmp .. "/lazy-root" },
  plugins = {
    ["fx-lua"] = { dir = fx .. "/fx-lua" },
    ["fx-vscode"] = { dir = fx .. "/fx-vscode" },
  },
}
local disabled = {
  { ft = "markdown", owner = "fx-lua", file = "luasnippets/markdown.lua", trigger = "fxlow" },
  { ft = "markdown", owner = "fx-lua", file = "luasnippets/markdown.lua", trigger = "fxiff", nth = 2 },
}
package.loaded["noethervim.config"] = {
  get = function() return { snippets_disabled = disabled } end,
  user_dir = function() return nil end,
}
package.loaded["noethervim.util"] = {
  write_state = function(path, lines) vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p"); vim.fn.writefile(lines, path) end,
}

-- The machine toggle file, as today's store writes it.
local toggles = vim.fn.stdpath("state") .. "/noethervim/snippet-toggles.json"
vim.fn.mkdir(vim.fn.fnamemodify(toggles, ":h"), "p")
vim.fn.writefile({ vim.json.encode({
  { ft = "markdown", owner = "fx-vscode", file = "snippets/markdown.json", trigger = "fxh", state = "off" },
  { ft = "lua", owner = "fx-vscode", file = "snippets/lua.jsonc", trigger = "fxfn", state = "off" },
}) }, toggles)

local ls = require("luasnip")
ls.setup({ loaders_store_source = true, enable_autosnippets = true })
-- Registered, not loaded: as on a real start before any buffer.
require("luasnip.loaders.from_lua").lazy_load({ paths = { fx .. "/fx-lua/luasnippets" } })
require("luasnip.loaders.from_vscode").lazy_load({ paths = { fx .. "/fx-vscode" } })
H.eq("nothing loaded before the converter asks", #(ls.get_snippets("markdown") or {}), 0)

-- The converter's step 1: load the filetypes the old records name.
local fts = {}
for _, r in ipairs(disabled) do fts[r.ft] = true end
for _, r in ipairs(vim.json.decode(table.concat(vim.fn.readfile(toggles), "\n"))) do fts[r.ft] = true end
local files = require("noethervim.snippets.files")
for ft in pairs(fts) do files.load_ft(ft) end

local store = require("noethervim.snippets.store")
local want, unresolved = store.wanted()
local off = {}
for snip, w in pairs(want) do
  if w.state == "off" then off[#off + 1] = snip.trigger .. ":" .. (snip.name or "") end
end
table.sort(off)
H.note("resolved off: %s", table.concat(off, ", "))
H.ok("config record fxlow resolved", vim.tbl_contains(off, "fxlow:fxlow"))
H.ok("config record fxiff nth=2 resolved to the second fxiff only",
  vim.tbl_contains(off, "fxiff:fxiff maths") and not vim.tbl_contains(off, "fxiff:fxiff prose"))
H.ok("toggle record fxh (JSON, single prefix) resolved", vim.tbl_contains(off, "fxh:Heading"))
H.ok("toggle record for another filetype (lua, JSONC) resolved", vim.tbl_contains(off, "fxfn:Function"))
H.eq("no record left unresolved", #unresolved, 0)
H.note("filetypes loaded for conversion: %s", table.concat(vim.tbl_keys(fts), ", "))

H.done()
