-- tests/harness_spec.lua: the test environment itself is sound.
local H = require("helpers")
local T = _G.SNIPDEX_TEST

H.ok("LuaSnip is on the runtimepath", pcall(require, "luasnip"))
H.ok("snipdex is on the runtimepath", pcall(require, "snipdex"))
H.ok("XDG state is a throwaway dir", vim.fn.stdpath("state"):find(T.tmp, 1, true) == 1, vim.fn.stdpath("state"))
H.ok("no user config is loaded", vim.fn.stdpath("config"):find(T.tmp, 1, true) == 1)
H.ok("friendly-snippets fetched (bash tests/deps.sh)", vim.uv.fs_stat(T.friendly .. "/package.json") ~= nil)
H.done()
