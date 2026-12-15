-- A user root: `<ft>.lua` beside `<ft>/*.lua`.
local ls = require("luasnip")
local s, t = ls.snippet, ls.text_node
return {
  s({ trig = "b", name = "bold" }, { t("****") }),
  s({ trig = "fxiff", name = "fxiff mine", condition = function(line) return line:match("!") ~= nil end },
    { t("mine") }),
  s({ trig = "fxprio", priority = 500 }, { t("user low priority") }),
  ls.multi_snippet({ { trig = "fxumsa" }, { trig = "fxumsb" }, common = { name = "user multi" } }, { t("um") }),
}
