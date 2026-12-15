--- The fixture corpus loaded through snipdex, as the identity tests and
--- I-STAB's child processes need it.
local T = _G.SNIPDEX_TEST
local fx = T.fixtures
local C = {}

C.FTS = { "all", "markdown", "tex", "lua", "rmd" }

function C.plugins()
  return {
    { name = "fx-vscode", dir = fx .. "/fx-vscode" },
    { name = "fx-lua", dir = fx .. "/fx-lua" },
    { name = "fx-manifest", dir = fx .. "/fx-manifest" },
    { name = "fx-runtime", dir = fx .. "/fx-runtime" },
  }
end

--- A port listing `list`; `C.loading` stands in for lazy's loading stack.
function C.stub_port(list)
  require("snipdex.port")._set({
    list = function() return list end,
    installed_root = function() return nil end,
    loading_plugin = function() return C.loading end,
    own_dir = function() return C.manager_dir end,
  })
end

--- Attach and register every fixture collection, then load `fts` in order.
---@param fts string[]?
function C.load(fts)
  local ls = require("luasnip")
  ls.setup({ loaders_store_source = true, enable_autosnippets = true })
  C.stub_port(C.plugins())
  local catalog = require("snipdex.catalog")
  catalog.add_user_root(fx .. "/user/LuaSnip", false)
  catalog.discover_all()
  local ok, why = require("snipdex.intake").attach()
  assert(ok, why)
  local vs, lua = require("luasnip.loaders.from_vscode"), require("luasnip.loaders.from_lua")
  vs.lazy_load({ paths = { fx .. "/fx-vscode" } })
  lua.lazy_load({ paths = { fx .. "/fx-lua/luasnippets", fx .. "/fx-manifest/main", fx .. "/fx-manifest/extra",
    fx .. "/user/LuaSnip" } })
  package.path = fx .. "/fx-runtime/lua/?.lua;" .. fx .. "/fx-runtime/lua/?/init.lua;" .. package.path
  require("fx_runtime").setup()
  for _, ft in ipairs(fts or C.FTS) do
    vs._load_lazy_loaded_ft(ft)
    lua._load_lazy_loaded_ft(ft)
  end
end

-- Canonical text for a plain value: keys sorted, so two dumps compare.
local function canon(v)
  if type(v) ~= "table" then return vim.json.encode(v) end
  if vim.islist(v) then
    local parts = {}
    for _, x in ipairs(v) do parts[#parts + 1] = canon(x) end
    return "[" .. table.concat(parts, ",") .. "]"
  end
  local keys = vim.tbl_keys(v)
  table.sort(keys)
  local parts = {}
  for _, k in ipairs(keys) do parts[#parts + 1] = vim.json.encode(k) .. ":" .. canon(v[k]) end
  return "{" .. table.concat(parts, ",") .. "}"
end
C.canon = canon

--- One sorted line per entry: filetype, triggers, identity.
---@return string[]
function C.dump()
  local lines = {}
  for _, e in ipairs(require("snipdex.identity").entries()) do
    lines[#lines + 1] = ("%s\t%s\t%s"):format(e.ft or "", table.concat(e.triggers, ","), canon(e.id))
  end
  table.sort(lines)
  return lines
end

return C
