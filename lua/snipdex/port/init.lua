--- The plugin-manager port (design §6.1). v1 implements lazy.nvim; the
--- interface is what discovery and attribution use, so vim.pack can follow.
local M = {}

local impl

---@param name? "auto"|"lazy"
function M.use(name)
  if name == nil or name == "auto" then
    impl = require("snipdex.port.lazy")
  else
    impl = require("snipdex.port." .. name)
  end
end

--- For tests: a stub with the same interface.
function M._set(stub) impl = stub end

local function get()
  if not impl then M.use("auto") end
  return impl
end

function M.list() return get().list() end
function M.installed_root() return get().installed_root() end
function M.loading_plugin() return get().loading_plugin() end
function M.own_dir() return get().own_dir and get().own_dir() or nil end

return M
