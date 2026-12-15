-- Spike S10 (design §10.2): LuaSnip compiles `condition` into a generated
-- resolveExpandParams; its upvalues `condition` and `user_resolve` tell a
-- conditional snippet from an unconditional one. Names are collected even
-- when the value is nil.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
local ls = require("luasnip")
ls.setup({ loaders_store_source = true })

local function upvalues(fn)
  local names, vals, i = {}, {}, 1
  while true do
    local n, v = debug.getupvalue(fn, i)
    if not n then break end
    names[#names + 1] = n
    vals[n] = v
    i = i + 1
  end
  return names, vals
end
local function conditional(snip)
  local _, v = upvalues(snip.resolveExpandParams)
  return v.condition ~= nil or v.user_resolve ~= nil
end

local plain = ls.snippet("fxplain", { ls.text_node("x") })
local names = upvalues(plain.resolveExpandParams)
H.ok("the attach probe sees both upvalue names on a plain snippet",
  vim.tbl_contains(names, "condition") and vim.tbl_contains(names, "user_resolve"), vim.inspect(names))
H.ok("plain: unconditional", not conditional(plain))
H.ok("context condition: conditional",
  conditional(ls.snippet({ trig = "a", condition = function() return true end }, { ls.text_node("x") })))
H.ok("opts condition: conditional",
  conditional(ls.snippet("b", { ls.text_node("x") }, { condition = function() return true end })))
H.ok("conditions object: conditional", conditional(ls.snippet({ trig = "c",
  condition = require("luasnip.extras.conditions.expand").line_begin }, { ls.text_node("x") })))
H.ok("resolveExpandParams: conditional",
  conditional(ls.snippet({ trig = "d", resolveExpandParams = function() return {} end }, { ls.text_node("x") })))
H.ok("the default show_condition is one shared function",
  plain.show_condition == ls.snippet("e", { ls.text_node("x") }).show_condition)

-- NoetherVim-tex's tex snippets: the counts §10.2 quotes.
local tex = T.noethervim_tex
if vim.uv.fs_stat(tex .. "/LuaSnip") then
  vim.opt.rtp:prepend(tex)
  package.path = tex .. "/lua/?.lua;" .. tex .. "/lua/?/init.lua;" .. package.path
  require("luasnip.loaders.from_lua").load({ paths = { tex .. "/LuaSnip" } })
  local c, u = 0, 0
  for _, kind in ipairs({ "snippets", "autosnippets" }) do
    for _, s in ipairs(ls.get_snippets("tex", { type = kind }) or {}) do
      if conditional(s) then c = c + 1 else u = u + 1 end
    end
  end
  H.note("NoetherVim-tex: %d conditional, %d unconditional", c, u)
  H.ok("NoetherVim-tex is mostly conditional, as §10.2 says (57/15 on 2026-12-15)", c > u and c + u > 0)
else
  H.note("NoetherVim-tex not found; skipping its counts")
end
H.done()
