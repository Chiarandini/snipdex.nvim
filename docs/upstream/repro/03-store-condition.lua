-- Repro: whether a snippet has a condition cannot be read from it. The
-- condition is compiled into resolveExpandParams and not stored; a tool
-- that needs to know (does this snippet expand unconditionally?) has to
-- read the closure's upvalues.
vim.opt.rtp:prepend(vim.env.LUASNIP)
local ls = require("luasnip")
ls.setup({})
local s, t = ls.snippet, ls.text_node
local function upvalue(fn, name)
  for i = 1, 50 do
    local n, v = debug.getupvalue(fn, i)
    if not n then return "(no such upvalue)" end
    if n == name then return tostring(v) end
  end
end
for _, snip in ipairs({ s("plain", t("p")), s({ trig = "cond", condition = function() return true end }, t("c")) }) do
  print(("%-5s snip.condition = %s; upvalue `condition` of resolveExpandParams = %s"):format(
    snip.trigger, tostring(rawget(snip, "condition")), upvalue(snip.resolveExpandParams, "condition")))
end
