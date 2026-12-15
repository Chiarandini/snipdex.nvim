-- fx-runtime: a pack that adds its snippets from code, shaped like
-- luasnip-latex-snippets (keyless adds, autosnippets, default_priority = 0).
local M = {}

local function tail_add(ls, list)
  -- A tail call: LuaJIT leaves no frame of this file on the stack.
  return ls.add_snippets("tex", list)
end

function M.setup()
  local ls = require("luasnip")
  local s, t = ls.snippet, ls.text_node
  ls.add_snippets("tex", {
    s({ trig = "fxrt1", name = "runtime one" }, { t("one") }),
    s({ trig = "fxrt2", name = "runtime twin" }, { t("twin a") }),
    s({ trig = "fxrt3", name = "runtime twin" }, { t("twin b") }), -- a repeated name
    s({ trig = "fxrtft", name = "runtime own ft", filetype = "markdown" }, { t("own ft") }),
  }, { default_priority = 0 })
  ls.add_snippets("tex", {
    s({ trig = ";fxrt", name = "runtime auto", wordTrig = false }, { t("auto") }),
  }, { type = "autosnippets", default_priority = 0 })
  tail_add(ls, { s({ trig = "fxrttail", name = "runtime tail" }, { t("tail") }) })
end

return M
