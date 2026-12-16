-- A restart (or a second instance) on the same config: runs SNIPDEX_L2_CODE
-- after starting the harness, printing what it returns.
local L = require("l2")
local defaults = vim.env.SNIPDEX_L2_DEFAULTS == "1" and L.noethervim_defaults({ "fx-manifest", "fx-manifest/extra" }) or nil
local plugins = vim.env.SNIPDEX_L2_PLUGINS and vim.json.decode(vim.env.SNIPDEX_L2_PLUGINS) or nil
if vim.env.SNIPDEX_L2_LAZY then require("corpus").installed_root = vim.env.SNIPDEX_L2_LAZY end
L.start({ host_defaults = defaults, plugins = plugins, user_root = vim.env.SNIPDEX_L2_ROOT })
local fn = assert(loadstring(vim.env.SNIPDEX_L2_CODE))
local ok, out = pcall(fn, L)
io.stdout:write(ok and tostring(out) or ("ERROR " .. tostring(out)))
os.exit(0)
