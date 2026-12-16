-- S34: third_party.autosnippets = true, then fx-vscode stepped from
-- on+auto to on: a gate record is written and its autosnippet stops.
local H = require("helpers")
local T = _G.SNIPDEX_TEST
H.skip_unless(T.blink, "blink.cmp not installed")
local L = require("l2")
L.start({
  host_config = { third_party = { autosnippets = true } },
  host_defaults = function(_, host)
    local out = {}
    if not (host.third_party or {}).autosnippets then out[#out + 1] = { tier = "plugin", kind = "auto", state = "off" } end
    return out
  end,
})
L.buf("markdown")
H.eq("with third-party autosnippets allowed, fx-> fires", L.type("fx->"), "→")
local r = L.set({ collection = "fx-vscode", kind = "auto" }, "off")
H.eq("S34: a gate record is written", r.results[1].written, { { collection = "fx-vscode", kind = "auto", state = "off" } })
H.eq("S34: the autosnippet stops firing", L.type("fx->"), "fx->")
H.eq("its other snippets stay on", L.tab("fxh"), "# ")
H.done()
