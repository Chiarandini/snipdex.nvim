-- The acceptance matrix (design §21.3), state rows, every source column:
-- expands and is offered; off (gone from menu and Tab, survives a
-- restart, seen by another instance on focus); on again with the policy
-- file byte-identical.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
H.skip_unless(T.blink, "blink.cmp not installed")
local L = require("l2")
L.start()

local columns = {
  { name = "user Lua", ft = "markdown", trig = "fxprio", label = "fxprio", out = "user low priority",
    id = { collection = "@user", file = "markdown.lua", name = "fxprio", hint = { trigger = "fxprio", nth = 1 } } },
  { name = "curated Lua", ft = "markdown", trig = "fxmain", label = "fxmain", out = "main",
    id = { collection = "fx-manifest", file = "markdown.lua", name = "fxmain", hint = { trigger = "fxmain", nth = 1 } } },
  { name = "plugin JSON single-prefix", ft = "markdown", trig = "fxh", label = "fxh", out = "# ",
    id = { collection = "fx-vscode", file = "snippets/markdown.json", name = "Heading" } },
  { name = "plugin JSON multi-prefix", ft = "markdown", trig = "fxb", label = "fxbold", out = "****",
    also = "fxbold", id = { collection = "fx-vscode", file = "snippets/markdown.json", name = "Bold text" } },
  { name = "plugin runtime", ft = "tex", trig = "fxrt1", label = "fxrt1", out = "one",
    id = { collection = "fx-runtime", name = "runtime one" } },
}

for _, c in ipairs(columns) do
  local tag = "[" .. c.name .. "] "
  L.buf(c.ft)
  H.ok(tag .. "offered in the menu", L.offered("fx", c.label), vim.inspect(L.menu("fx")))
  H.eq(tag .. "expands by Tab", L.tab(c.trig), c.out)
  local row = L.row(c.trig)
  H.eq(tag .. "its row's identity", row and row.id, c.id)
  local before = L.policy() or ""

  local res = L.set(row.id, "off")
  H.ok(tag .. "off: saved", res.saved and #res.results[1].written == 1, vim.inspect(res))
  H.ok(tag .. "off: gone from the menu", not L.offered("fx", c.label))
  H.eq(tag .. "off: no Tab expansion", L.tab(c.trig), c.trig)
  if c.also then H.eq(tag .. "off: the other alias too", L.tab(c.also), c.also) end
  local id_json = vim.json.encode(c.id)
  local restart, err = L.child(([[
    local L = ...
    L.buf(%q)
    local row
    for _, r in ipairs(require("snipdex").snippets({ win = 0 })) do
      if vim.deep_equal(r.id, vim.json.decode(%q)) then row = r end
    end
    return L.tab(%q) .. "|" .. tostring(L.offered("fx", %q)) .. "|" .. (row and row.state or "?")
  ]]):format(c.ft, id_json, c.trig, c.label))
  H.eq(tag .. "off: survives a restart", restart, c.trig .. "|false|off")
  if restart ~= c.trig .. "|false|off" then H.note("%s", err) end

  local off_text = L.policy()
  res = L.set(row.id, "on")
  H.ok(tag .. "on again: offered and expands", L.offered("fx", c.label) and L.tab(c.trig) == c.out)
  H.eq(tag .. "on again: the policy file is byte-identical", L.policy() or "", before == "" and
    '{\n  "version": 1,\n  "migrated": [],\n  "records": []\n}\n' or before)

  -- Another instance changes the file; this one sees it on focus.
  local fd = assert(io.open(L.policy_path, "wb"))
  fd:write(off_text)
  fd:close()
  vim.api.nvim_exec_autocmds("FocusGained", {})
  H.eq(tag .. "a change from another instance is seen on focus", L.tab(c.trig), c.trig)
  res = L.set(row.id, "on")
  H.eq(tag .. "and switching on again works", L.tab(c.trig), c.out)
end
H.done()
