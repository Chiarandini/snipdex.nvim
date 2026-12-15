-- The `<ft>/*.lua` layout beside `<ft>.lua`.
local ls = require("luasnip")
local list = { ls.snippet({ trig = "fxmore" }, { ls.text_node("more") }) }
-- One trigger, built twice on one line: no name or position tells them
-- apart, so both are unnamed (design §7.2, E2).
for _, body in ipairs({ "one", "two" }) do
  list[#list + 1] = ls.snippet({ trig = "fxsame" }, { ls.text_node(body) })
end
return list
