local C = require("corpus")
assert(C.load_full())
local intake, state, store, catalog = require("snipdex.intake"), require("snipdex.state"), require("snipdex.store"), require("snipdex.catalog")
vim.cmd("enew"); vim.bo.filetype = "markdown"
local function t(label, fn, n)
  n = n or 10
  local ts = {}
  for i = 1, n do local t0 = vim.uv.hrtime(); fn(); ts[i] = (vim.uv.hrtime() - t0) / 1e6 end
  table.sort(ts); print(("%-28s %.3f ms"):format(label, ts[math.ceil(n / 2)]))
end
t("catalog.list()", function() catalog.list() end)
t("store.records() cold", function() store._reset(); store.records() end)
t("intake.each count", function() local n = 0; intake.each(function() n = n + 1 end) end)
local ctx
t("context+index cold", function() store._reset(); ctx = state.context({ win = 0 }) end)
t("full pass cold", function() store._reset(); ctx = state.context({ win = 0 }); intake.each(function(i) state.visible(i, ctx) end) end)
t("full pass warm", function() intake.each(function(i) state.visible(i, ctx) end) end)
os.exit(0)
