-- fx-lua: a plugin following LuaSnip's own `luasnippets/` convention.
local ls = require("luasnip")
local s, t, i = ls.snippet, ls.text_node, ls.insert_node
local line_begin = require("luasnip.extras.conditions.expand").line_begin

-- Built by a helper: one call site, several snippets (same recorded line).
local function wrap(trig, l, r)
  return s({ trig = trig, name = "wrap " .. trig }, { t(l), i(1), t(r) })
end

local snippets = {
  -- Conditional siblings: one trigger, two snippets, told apart by condition.
  s({ trig = "fxiff", name = "fxiff prose", condition = line_begin }, { t("if and only if") }),
  s({ trig = "fxiff", name = "fxiff maths", condition = function(line) return line:match("%$") ~= nil end },
    { t("\\iff") }),
  -- Shown in the menu only somewhere (show_condition false at line start).
  s({ trig = "fxshow", show_condition = function(line) return not line:match("^%s*$") end }, { t("shown") }),
  -- Pattern triggers, older and newer spelling.
  s({ trig = "fx(%d)x", regTrig = true, name = "fx digit" }, { t("digit") }),
  s({ trig = "fx(%a)y", trigEngine = "pattern", name = "fx letter" }, { t("letter") }),
  -- Explicit priorities: low, and higher than any user tier offset alone.
  s({ trig = "fxlow", priority = 100 }, { t("low") }),
  s({ trig = "fxhigh", priority = 5000 }, { t("high") }),
  -- Hidden by its author: expands on Tab, never in the menu.
  s({ trig = "fxhidden", hidden = true }, { t("hidden") }),
  -- A multisnippet with a common name, and one without.
  ls.multi_snippet({ { trig = "fxms1" }, { trig = "fxms2" }, common = { name = "fx multi" } }, { t("multi") }),
  ls.multi_snippet({ { trig = "fxmsa" }, { trig = "fxmsb" } }, { t("multi unnamed") }),
  wrap("fxparen", "(", ")"),
  wrap("fxbracket", "[", "]"),
}

-- Built in a loop: one line, several snippets.
for _, w in ipairs({ "alpha", "beta" }) do
  table.insert(snippets, s({ trig = "fx" .. w }, { t(w) }))
end

local autosnippets = {
  -- Shares its name with a snippet in the first table.
  s({ trig = ";fxa", name = "fxiff prose", wordTrig = false }, { t("auto") }),
}

return snippets, autosnippets
