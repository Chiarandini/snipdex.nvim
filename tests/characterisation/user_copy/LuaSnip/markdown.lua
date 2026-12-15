-- A copy made the way today's NoetherVim makes them (old-shape link).
local ls = require("luasnip")
local replaces = require("noethervim.snippets").replaces
return {
  replaces({ owner = "fx-lua", file = "luasnippets/markdown.lua", trigger = "fxhigh" },
    ls.snippet({ trig = "fxhigh" }, { ls.text_node("my high") })),
}
