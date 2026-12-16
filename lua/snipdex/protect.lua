--- File protection (design §13): a plugin's snippet files open read-only.
--- Your files are editable; an installed plugin's are `readonly` and
--- `nomodifiable` (only `readonly` when the buffer already holds changes);
--- a dev checkout's are `readonly`, so `:w!` still writes.
local catalog = require("snipdex.catalog")
local paths = require("snipdex.paths")
local port = require("snipdex.port")

local M = {}

local META = { ["package.json"] = true, ["package.jsonc"] = true, ["snippet-collections.json"] = true }

local function under(p, dir) return p == dir or vim.startswith(p, dir .. "/") end

--- Who owns a file: "yours", "installed", "checkout" or nil, with its
--- collection and file (§14 `C.access`).
---@param path string
---@return string?, string?, string?
function M.access(path)
  if path == "" then return nil end
  local cpath = paths.comparable(vim.fs.normalize(vim.fn.fnamemodify(path, ":p")))
  local c, rel = catalog.locate(cpath)
  local plugin = catalog.plugin_of(cpath)
  if plugin == "LuaSnip" then return nil end -- LuaSnip's own tree
  if c and c.tier == "user" then return "yours", c.id, rel end
  if not c and plugin then
    -- Its plugin may not be discovered yet (a file opened before LuaSnip
    -- loads, as `nvim <plugin>/snippets/x.json` does): discover it, then
    -- look again.
    local entry = catalog.discover(plugin)
    if entry and entry.status == "ok" then
      c, rel = catalog.locate(cpath)
      -- A plugin's package.json or manifest, when the plugin has collections.
      if not c and META[vim.fs.basename(cpath)] then
        c, rel = catalog.get(entry.ids[1]), nil
      end
    end
  end
  if not c then return nil end
  local p
  for _, q in ipairs(port.list()) do
    if q.name == (c and c.plugin) then p = q end
  end
  local root = port.installed_root()
  local real_root = root and paths.real(root) or root
  local dir = p and (paths.real(p.dir) or p.dir)
  if p and not p.dev and real_root and dir and under(dir, real_root) then
    return "installed", c and c.id, rel
  end
  return "checkout", c and c.id, rel
end

--- Apply the rule to a buffer just read (BufReadPost; reapplies on :edit).
---@param buf integer
function M.apply(buf)
  local name = vim.api.nvim_buf_get_name(buf)
  local ok, access, collection, file = pcall(M.access, name)
  if not ok or not access then return end
  if access == "installed" then
    vim.bo[buf].readonly = true
    if not vim.bo[buf].modified then vim.bo[buf].modifiable = false end
  elseif access == "checkout" then
    vim.bo[buf].readonly = true
  end
  pcall(vim.api.nvim_exec_autocmds, "User", { pattern = "SnipdexFile", modeline = false,
    data = { buf = buf, access = access, collection = collection, file = file } })
end

return M
