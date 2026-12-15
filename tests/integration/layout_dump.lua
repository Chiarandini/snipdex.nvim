-- F-IDS's child: one plugin, laid out as SNIPDEX_LAYOUT_DIR, installed as
-- SNIPDEX_LAYOUT_NAME; prints the identities of everything it loads.
local C = require("corpus")
require("luasnip").setup({ loaders_store_source = true })
C.stub_port({ { name = vim.env.SNIPDEX_LAYOUT_NAME, dir = vim.env.SNIPDEX_LAYOUT_DIR } })
local snipdex = require("snipdex")
snipdex.setup({ user_root = false })
assert(snipdex.attach())
for _, ft in ipairs({ "all", "markdown", "rmd", "tex", "lua" }) do snipdex.load(nil, ft) end
io.stdout:write(table.concat(C.dump(), "\n") .. "\n")
os.exit(0)
