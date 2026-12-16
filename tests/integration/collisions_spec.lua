-- Health's collisions within a tier (§10.4): a trigger whose winner on Tab
-- comes down to insertion order is reported, unless every snippet of it is
-- conditional (siblings told apart by context, like fxiff).
local H = require("helpers")
local C = require("corpus")
local ls = require("luasnip")
ls.setup({ loaders_store_source = true, enable_autosnippets = true })
C.stub_port(C.plugins())
local snipdex = require("snipdex")
snipdex.setup({ user_root = false, policy_file = false })
assert(snipdex.attach())
for _, c in ipairs({ "fx-vscode", "fx-lua" }) do snipdex.load(c, "markdown") end

local reported = {}
for _, c in ipairs(snipdex.audit().collisions or {}) do reported[c.trigger] = #c.ids end
H.eq("two unconditional entries of one JSON file are reported", reported.fxdup, 2)
H.eq("conditional siblings are not", reported.fxiff, nil)
local order = vim.tbl_map(function(c) return c.ft .. " " .. c.trigger end, snipdex.audit().collisions or {})
local sorted = vim.deepcopy(order)
table.sort(sorted)
H.eq("in a stable order: filetype, then trigger", order, sorted)
H.done()
