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
    installed_root = function() return C.installed_root end,
    loading_plugin = function() return C.loading end,
    own_dir = function() return C.manager_dir end,
  })
end

--- Attach and register every fixture collection, then load `fts` in order.
---@param fts string[]?
function C.load(fts)
  local ls = require("luasnip")
  ls.setup({ loaders_store_source = true, enable_autosnippets = true })
  -- A registration loads the current buffer's filetypes and `all` at once
  -- (lazy_load), and a collection created later loads every filetype
  -- already marked loaded, in hash order. For an order that starts with
  -- another filetype, that one is current and the only one marked loaded.
  if fts and fts[1] and fts[1] ~= "all" then
    vim.cmd("enew")
    vim.bo.filetype = fts[1]
    require("luasnip.session").loaded_fts = { [fts[1]] = true }
  end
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

--- The large corpus: the fixtures plus friendly-snippets (pinned) and
--- NoetherVim-tex's snippets behind the manifest Phase 6 gives it, every
--- filetype friendly declares loaded. Returns false and why when either is
--- missing.
---@return boolean, string?
function C.load_full()
  local friendly, tex = T.friendly, T.noethervim_tex
  if not vim.uv.fs_stat(friendly .. "/package.json") then return false, "friendly-snippets missing: tests/deps.sh" end
  if not vim.uv.fs_stat(tex .. "/LuaSnip") then return false, "NoetherVim-tex missing" end
  -- NoetherVim-tex's own manifest since Phase 6; before it, the one
  -- Phase 6 gives it, beside links to its trees.
  local nvtex = tex
  if not vim.uv.fs_stat(tex .. "/snippet-collections.json") then
    nvtex = T.tmp .. "/plugins/NoetherVim-tex"
    vim.fn.mkdir(nvtex, "p")
    for _, d in ipairs({ "LuaSnip", "snippets", "lua" }) do vim.uv.fs_symlink(tex .. "/" .. d, nvtex .. "/" .. d) end
    vim.fn.writefile({ vim.json.encode({ version = 1, name = "NoetherVim-tex", collections = {
      { label = "LaTeX snippets", format = "lua", path = "LuaSnip" },
      { id = "conventions", format = "lua", path = "snippets/conventions", default = "off" },
      { id = "acronyms", format = "lua", path = "snippets/acronyms", default = "off" },
    } }) }, nvtex .. "/snippet-collections.json")
  end
  package.path = tex .. "/lua/?.lua;" .. tex .. "/lua/?/init.lua;" .. package.path

  require("luasnip").setup({ loaders_store_source = true, enable_autosnippets = true })
  local list = C.plugins()
  list[#list + 1] = { name = "friendly-snippets", dir = friendly }
  list[#list + 1] = { name = "NoetherVim-tex", dir = nvtex }
  C.stub_port(list)
  -- Default-off collections are not loaded (§8.3); I-STAB covers every
  -- snippet, so they are switched on.
  local policy = T.tmp .. "/full-policy.json"
  vim.fn.writefile({ "{", '  "version": 1,', '  "records": [',
    '{"collection":"NoetherVim-tex/acronyms","state":"on"},',
    '{"collection":"NoetherVim-tex/conventions","state":"on"},',
    '{"collection":"fx-manifest/extra","state":"on"}', "  ]", "}" }, policy)
  local snipdex = require("snipdex")
  snipdex.setup({ user_root = T.fixtures .. "/user/LuaSnip", curated = { "NoetherVim-tex", "NoetherVim-tex/*" },
    policy_file = policy })
  assert(snipdex.attach())
  package.path = T.fixtures .. "/fx-runtime/lua/?.lua;" .. T.fixtures .. "/fx-runtime/lua/?/init.lua;" .. package.path
  require("fx_runtime").setup()
  local fts, seen = {}, {}
  for _, e in ipairs(require("snipdex.jsonc").read(friendly .. "/package.json").contributes.snippets) do
    for _, l in ipairs(type(e.language) == "table" and e.language or { e.language }) do
      if not seen[l] then seen[l] = true; fts[#fts + 1] = l end
    end
  end
  table.sort(fts)
  for _, ft in ipairs(vim.list_extend(vim.deepcopy(C.FTS), fts)) do snipdex.load(nil, ft) end
  return true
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
