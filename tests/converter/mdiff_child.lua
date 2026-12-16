-- M-DIFF's child: one scenario's old inputs converted on a fresh start,
-- then every loaded snippet's state; prints JSON { off, newly, report }.
local T = _G.SNIPDEX_TEST
local fx = T.fixtures
local C = require("corpus")
local sc = vim.json.decode(vim.env.SNIPDEX_SCENARIO)
local ls = require("luasnip")
ls.setup({ loaders_store_source = true, enable_autosnippets = true })
C.stub_port({ { name = "fx-lua", dir = fx .. "/fx-lua" }, { name = "fx-vscode", dir = fx .. "/fx-vscode" } })
local snipdex = require("snipdex")
-- The permanent shim NoetherVim keeps for copies made today (§12.1):
-- `require("noethervim.snippets").replaces` forwards to snipdex's.
package.loaded["noethervim.snippets"] = { replaces = function(link, snip) return snipdex.replaces(link, snip) end }
local cfg = T.tmp .. "/config"
vim.fn.mkdir(cfg, "p")
local toggles = T.tmp .. "/state/snippet-toggles.json"
vim.fn.mkdir(T.tmp .. "/state", "p")
if #sc.toggles > 0 then vim.fn.writefile({ vim.json.encode(sc.toggles) }, toggles) end
snipdex.setup({ user_root = sc.copy and (T.root .. "/tests/characterisation/user_copy/LuaSnip") or false,
  policy_file = cfg .. "/snippet-policy.json" })
assert(snipdex.attach())
for _, ft in ipairs({ "all", "markdown", "rmd", "tex", "lua" }) do snipdex.load(nil, ft) end
local report = snipdex.migrate({ disabled = sc.disabled, toggles = toggles, config_dir = cfg })
local intake, state = require("snipdex.intake"), require("snipdex.state")
local off, newly = {}, {}
intake.each(function(inst, info)
  local ctx = state.context({ ft = info.ftlist[1] })
  local r = state.result(inst, ctx)
  if r.state ~= "on" or r.replaced then
    local b = intake.base_of(inst)
    local line = ("%s %s (%s)"):format(rawget(b, "trigger"), rawget(b, "name") or "", vim.fs.basename(info.cpath or "?"))
    off[#off + 1] = line
    -- Today's system could not name a multisnippet's aliases (G2).
    local body = rawget(b, "snippet")
    if body ~= nil and body ~= b then newly[line] = true end
  end
end)
table.sort(off)
local listed = {}
for _, class in ipairs({ "unresolved", "ambiguous", "unreliable", "unnamed" }) do
  for _, item in ipairs(report[class] or {}) do
    listed[#listed + 1] = { class = class, trigger = item.old.trigger, file = vim.fs.basename(item.old.file or "") }
  end
end
io.stdout:write(vim.json.encode({ off = off, newly = vim.tbl_keys(newly), listed = listed, report = {
  converted = #report.converted, unresolved = #report.unresolved, ambiguous = #report.ambiguous,
  unreliable = #report.unreliable, unnamed = #report.unnamed, pending = #report.pending,
  refused = report.refused, renamed = report.toggles_renamed or false } }))
os.exit(0)
