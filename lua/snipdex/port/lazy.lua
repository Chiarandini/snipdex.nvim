--- The plugin-manager port for lazy.nvim (design §6.1, verified as spike S4).
local M = {}

function M.available()
  return package.loaded["lazy"] ~= nil or pcall(require, "lazy.core.config")
end

---@return { name: string, dir: string, installed: boolean, dev: boolean }[]
function M.list()
  local ok, config = pcall(require, "lazy.core.config")
  if not ok then return {} end
  local out = {}
  for name, p in pairs(config.plugins or {}) do
    if type(p.dir) == "string" then
      out[#out + 1] = { name = name, dir = p.dir, installed = (p._ and p._.installed) ~= false, dev = p.dev == true }
    end
  end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out
end

--- lazy's install root, where installed (not dev) plugins live.
---@return string?
function M.installed_root()
  local ok, config = pcall(require, "lazy.core.config")
  return ok and config.options and config.options.root or nil
end

--- The plugin lazy is configuring right now, if any: during a spec's
--- `config` or `opts` setup, `loading`'s top entry is that plugin's object.
---@return string?
function M.loading_plugin()
  local ok, loader = pcall(require, "lazy.core.loader")
  local top = ok and loader.loading and loader.loading[#loader.loading]
  return type(top) == "table" and top.name or nil
end

--- The plugin manager's own directory, whose frames attribution skips.
---@return string?
function M.own_dir()
  local info = debug.getinfo(require("lazy").setup, "S")
  local src = info and info.source:gsub("^@", "")
  return src and vim.fs.dirname(vim.fs.dirname(vim.fs.dirname(src))) or nil
end

return M
