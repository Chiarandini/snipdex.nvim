--- Discovery (design §6): which collections exist, where their roots are,
--- which files they serve for which filetypes, and their tier. Known from
--- each plugin's directory, whether or not the plugin has loaded; a plugin
--- that adds snippets from code joins when it first does (§6.2).
local paths = require("snipdex.paths")
local port = require("snipdex.port")
local manifest = require("snipdex.manifest")
local jsonc = require("snipdex.jsonc")

local M = {}

---@class snipdex.Collection
---@field id string
---@field plugin string? the install name, nil for your roots
---@field tier "user"|"curated"|"plugin"
---@field label string?
---@field default "on"|"off"
---@field provenance "convention"|"manifest"|"user"|"runtime"
---@field roots table<"lua"|"vscode", string> comparable root per format
---@field runtime boolean adds snippets from code too
---@field files table<string, { format: "lua"|"vscode", fts: string[] }> by path relative to its root
---@field unnamed string? why none of its snippets can be named (its id is not usable)

local state = {
  collections = {}, ---@type table<string, snipdex.Collection>
  plugins = {},     -- install name -> { dir, real, status = "ok"|"skipped"|"none", reason?, ids = {} }
  labels = {},      -- @user labels in use
  notes = {},       -- health lines
  opts = { curated = {}, tiers = {} },
  discovered_all = false,
  version = 0,      -- bumped when collections or tiers change
}

--- A number that changes whenever a collection is added or tiers change.
function M.version() return state.version end

local function note(s) state.notes[#state.notes + 1] = s end

local function stat_key(p)
  local st = vim.uv.fs_stat(p)
  return st and (st.mtime.sec .. "." .. st.mtime.nsec .. ":" .. st.size) or nil
end

local memo = {}
local function read_json(p)
  local key = stat_key(p)
  if not key then return nil end
  local hit = memo[p]
  if hit and hit.key == key then return hit.data, hit.err end
  local data, err = jsonc.read(p)
  memo[p] = { key = key, data = data, err = err }
  return data, err
end

local tier_of -- defined below

--- Configure from setup(): `curated` patterns, `tiers` promotions, roots.
function M.configure(opts)
  state.opts.curated = opts.curated or {}
  state.opts.tiers = opts.tiers or {}
  for id, c in pairs(state.collections) do c.tier = tier_of(id) end
  state.version = state.version + 1
end

local function matches_pattern(id, pat)
  if pat == id then return true end
  local plugin = pat:match("^(.+)/%*$")
  return plugin ~= nil and vim.startswith(id, plugin .. "/")
end

function tier_of(id)
  if id == "@user" or vim.startswith(id, "@user/") then return "user" end
  local promoted = state.opts.tiers[id]
  if promoted == "curated" then return "curated" end
  for _, pat in ipairs(state.opts.curated) do
    if matches_pattern(id, pat) then return "curated" end
  end
  return "plugin"
end

-- Files of a Lua root: `<ft>.lua` and `<ft>/*.lua`, one level deep.
local function lua_files(root)
  local files = {}
  for name, kind in vim.fs.dir(root) do
    if (kind == "file" or kind == "link") and name:match("%.lua$") then
      files[name] = { format = "lua", fts = { (name:gsub("%.lua$", "")) } }
    elseif kind == "directory" or kind == "link" then
      local sub = root .. "/" .. name
      if vim.fn.isdirectory(sub) == 1 then
        for f, k in vim.fs.dir(sub) do
          if (k == "file" or k == "link") and f:match("%.lua$") then
            files[name .. "/" .. f] = { format = "lua", fts = { name } }
          end
        end
      end
    end
  end
  return files
end

-- Files of a VS Code root: what its package.json contributes. A
-- package.json without `contributes.snippets` is not a snippet package and
-- passes silently; one that cannot be read, or whose snippets list yields
-- nothing, gets a health note (§21.6).
local function vscode_files(root, who)
  local pkg
  for _, n in ipairs({ "package.json", "package.jsonc" }) do
    if vim.uv.fs_stat(root .. "/" .. n) then pkg = root .. "/" .. n break end
  end
  if not pkg then return nil end
  local data, err = read_json(pkg)
  if data == nil then
    if err and who then note(("%s: %s could not be read (%s)"):format(who, vim.fs.basename(pkg), err)) end
    return nil
  end
  local contributes = type(data) == "table" and data.contributes
  local list = type(contributes) == "table" and contributes.snippets or nil
  if list == nil then return nil end
  if type(list) ~= "table" then
    if who then note(("%s: contributes.snippets in %s is not a list"):format(who, vim.fs.basename(pkg))) end
    return nil
  end
  local files = {}
  for _, e in ipairs(list) do
    if type(e) == "table" and type(e.path) == "string" then
      -- Joined literally, as LuaSnip joins it: no ~ or $ expansion.
      local rel = e.path:gsub("\\", "/"):gsub("^%./", ""):gsub("/%./", "/")
      if rel:sub(1, 1) == "/" or ("/" .. rel .. "/"):find("/../", 1, true) then
        if who then note(("%s: snippet path %s leaves its package; skipped"):format(who, e.path)) end
        rel = nil
      end
      local langs = type(e.language) == "table" and e.language or { e.language }
      if rel then
        local f = files[rel] or { format = "vscode", fts = {} }
        for _, l in ipairs(langs) do
          if type(l) == "string" and not vim.tbl_contains(f.fts, l) then table.insert(f.fts, l) end
        end
        files[rel] = f
      end
    end
  end
  if not next(files) then
    if who then note(("%s: %s contributes no usable snippet files"):format(who, vim.fs.basename(pkg))) end
    return nil
  end
  return files
end

local ID = "^[A-Za-z0-9._-]+$"

-- Manifest names by install name, for settling a name two manifests claim.
local function manifest_name_of(p)
  local real = paths.real(p.dir)
  local m = real and manifest.read(real)
  return type(m) == "table" and m.name or nil
end

-- The `<plugin>` prefix of a plugin's collection ids (§6.3, §7.1): the
-- manifest's `name` unless another plugin's install name is that name, or a
-- manifest of a plugin whose install name sorts first claims it; then the
-- install name; nil when that is not a usable id either.
local function prefix_for(p, m)
  local listed = port.list()
  if m and m.name and m.name ~= p.name then
    local taken
    for _, q in ipairs(listed) do
      if q.name ~= p.name and (q.name == m.name or (q.name < p.name and manifest_name_of(q) == m.name)) then
        taken = q.name
        break
      end
    end
    if not taken then return m.name end
    note(("%s: manifest name %s is taken by %s; the install name is used"):format(p.name, m.name, taken))
  end
  if p.name:match(ID) then return p.name end
  note(("%s: the install name is not [A-Za-z0-9._-]+; its snippets are unnamed"):format(p.name))
  return nil
end

local function add_collection(c)
  if state.collections[c.id] then
    note(("collection id %s is taken; %s is reported, not merged"):format(c.id, c.plugin or "a root"))
    return nil
  end
  c.tier = tier_of(c.id)
  state.collections[c.id] = c
  state.version = state.version + 1
  for fmt, root in pairs(c.roots) do paths.add_root(root) end
  return c
end

-- A collection's root for one format, registered for comparison at once
-- (§7.1): a root may be a symlink leading out of its plugin's directory.
local function set_root(c, fmt, root)
  c.roots[fmt] = root
  paths.add_root(root)
end

local function merge_files(c, fmt, root, files)
  set_root(c, fmt, root)
  for rel, f in pairs(files) do c.files[rel] = f end
end

--- Discover one plugin's collections. Idempotent.
---@param p { name: string, dir: string }
function M.discover_plugin(p)
  local known = state.plugins[p.name]
  if known and known.status then return known end
  local real = paths.real(p.dir)
  local entry = { dir = p.dir, real = real, ids = {} }
  state.plugins[p.name] = entry
  if not real then entry.status = "none"; return entry end
  paths.add_root(p.dir)

  local m, why = manifest.read(real)
  if m == false then
    entry.status, entry.reason = "skipped", why
    note(("%s: manifest skipped (%s); its records read pending"):format(p.name, why))
    return entry
  end
  local prefix = prefix_for(p, m or nil)
  entry.prefix = prefix
  local function new_id(sub)
    if not prefix then return "!" .. p.name .. (sub and ("/" .. sub) or ""), "collection id" end
    return prefix .. (sub and ("/" .. sub) or ""), nil
  end
  if m then
    for _, n in ipairs(m.notes) do note(p.name .. ": " .. n) end
    -- Ids of entries in a format this snipdex does not know: pending.
    entry.pending_ids = {}
    for _, sid in ipairs(m.skipped_ids or {}) do
      entry.pending_ids[(new_id(sid))] = true
    end
    -- An id-less entry in an unknown format: part of the main collection
    -- waits for a later snipdex, so its missing files read pending.
    if m.skipped_main then entry.pending_ids[(new_id(nil))] = "main" end
    local main -- the main collection, which one id-less entry per format joins
    for _, e in ipairs(m.entries) do
      local root = e.path == "." and real or (real .. "/" .. e.path)
      local id, unnamed = new_id(e.id)
      local c
      if e.id == nil and main then
        c = main
      else
        c = add_collection({ id = id, plugin = p.name, label = e.label, default = e.default,
          provenance = "manifest", roots = {}, runtime = false, files = {}, unnamed = unnamed })
        if c and e.id == nil then main = c end
        if c then entry.ids[#entry.ids + 1] = id end
      end
      if c then
        if e.format == "lua" then
          if vim.fn.isdirectory(root) == 1 then merge_files(c, "lua", root, lua_files(root)) else set_root(c, "lua", root) end
        else
          merge_files(c, "vscode", root, vscode_files(root, p.name) or {})
        end
      end
    end
    entry.declared = #entry.ids
    entry.status = #entry.ids > 0 and "ok" or "none"
    return entry
  end

  -- Conventions.
  local vs = vscode_files(real, p.name)
  local lua_root = real .. "/luasnippets"
  local lua = vim.fn.isdirectory(lua_root) == 1 and lua_files(lua_root) or nil
  if vs or lua then
    local id, unnamed = new_id(nil)
    local c = add_collection({ id = id, plugin = p.name, default = "on", provenance = "convention",
      roots = {}, runtime = false, files = {}, unnamed = unnamed })
    if c then
      if vs then merge_files(c, "vscode", real, vs) end
      if lua then merge_files(c, "lua", lua_root, lua) end
      entry.ids[1] = id
      entry.declared = 1
      entry.status = "ok"
      return entry
    end
  end
  entry.status = "none"
  return entry
end

--- Discover one plugin by install name, if the port lists it.
---@param name string
---@return table? entry
function M.discover(name)
  if state.plugins[name] and state.plugins[name].status then return state.plugins[name] end
  for _, p in ipairs(port.list()) do
    if p.name == name then return M.discover_plugin(p) end
  end
end

--- Discover every plugin the port lists.
function M.discover_all()
  for _, p in ipairs(port.list()) do M.discover_plugin(p) end
  state.discovered_all = true
end

--- A root of yours: `@user` (no label) or `@user/<label>`.
---@param path string
---@param label string|false|nil derived from the path when absent (§6.4); false for `@user`
---@return snipdex.Collection?, string?
function M.add_user_root(path, label)
  local norm = vim.fs.normalize(path)
  local id
  if label == false then
    id = "@user"
  else
    label = label or vim.fs.basename(norm)
    -- §6.4: an empty or duplicate label is rejected; so is `/`, which
    -- would make `@user/<label>` ambiguous.
    if type(label) ~= "string" or label == "" or label:find("/", 1, true) then
      note(("extra root %s: no usable label (got %s)"):format(path, vim.inspect(label)))
      return nil, "no usable label"
    end
    if state.labels[label] then
      if state.labels[label] == norm then return state.collections["@user/" .. label] end
      note(("extra root %s: label %s is already used by %s"):format(path, label, state.labels[label]))
      return nil, "duplicate label"
    end
    state.labels[label] = norm
    id = "@user/" .. label
  end
  local existing = state.collections[id]
  if existing then return existing end
  local real = paths.real(norm)
  -- One directory is one root: a second id for it would make snippets'
  -- names depend on which id wins a tie.
  for oid, oc in pairs(state.collections) do
    for _, r in pairs(oc.roots) do
      local orr = paths.real(r) or vim.fs.normalize(r)
      if orr == (real or norm) then
        if label then state.labels[label] = nil end
        note(("root %s is already registered as %s; not added again"):format(path, oid))
        return nil, "duplicate root"
      end
    end
  end
  local c = add_collection({ id = id, label = label or nil, default = "on", provenance = "user",
    roots = { lua = real or norm }, runtime = false, files = real and lua_files(real) or {} })
  paths.add_root(norm)
  return c
end

--- Rescan every collection's files after plugins changed (§8.4), and
--- discover plugins installed since.
function M.rescan()
  for _, c in pairs(state.collections) do
    for fmt, root in pairs(c.roots) do
      local real = paths.real(root) or root
      if fmt == "lua" and vim.fn.isdirectory(real) == 1 then
        local files = lua_files(real)
        for rel, f in pairs(c.files) do
          if f.format ~= "lua" then files[rel] = f end
        end
        c.files = files
      elseif fmt == "vscode" then
        local vs = vscode_files(real) or {}
        for rel, f in pairs(c.files) do
          if f.format ~= "vscode" then vs[rel] = f end
        end
        c.files = vs
      end
    end
  end
  for _, p in ipairs(port.list()) do
    if not state.plugins[p.name] then M.discover_plugin(p) end
  end
  state.version = state.version + 1
end

--- Rescan your roots' Lua files: a root may have been created, or gained
--- files (a copy, a new `<ft>/` file) since it was registered.
function M.rescan_user_roots()
  for _, c in pairs(state.collections) do
    if c.tier == "user" and c.roots.lua then
      local real = paths.real(c.roots.lua) or (vim.uv.fs_stat(c.roots.lua) and c.roots.lua)
      if real and vim.fn.isdirectory(real) == 1 then
        if c.roots.lua ~= real then c.roots.lua = real end
        c.files = lua_files(real)
      end
    end
  end
  state.version = state.version + 1
end

--- The collection, relative path and format a comparable file belongs to.
---@param cpath string
---@return snipdex.Collection?, string?, string?
function M.locate(cpath)
  local best, best_rel, best_fmt, best_len
  for _, c in pairs(state.collections) do
    for fmt, root in pairs(c.roots) do
      local croot = paths.comparable(root)
      local rel = paths.relative(cpath, croot)
      -- Equal roots cannot be declared (one directory is one root); should
      -- two tie anyway, the file's own format decides, then the id.
      local wants = cpath:match("%.jsonc?$") and "vscode" or cpath:match("%.lua$") and "lua" or nil
      local better = not best_len or #croot > best_len
      if not better and #croot == best_len then
        local mine, theirs = fmt == wants, best_fmt == wants
        better = (mine and not theirs) or (mine == theirs and c.id < best.id)
      end
      if rel and better then
        best, best_rel, best_fmt, best_len = c, rel, fmt, #croot
      end
    end
  end
  return best, best_rel, best_fmt
end

--- The plugin whose directory holds a path, declared root or not.
---@param cpath string
---@return string?
function M.plugin_of(cpath)
  local best, best_len
  for name, e in pairs(state.plugins) do
    local root = e.real and paths.comparable(e.real)
    if root and (cpath == root or vim.startswith(cpath, root .. "/")) and (not best_len or #root > best_len) then
      best, best_len = name, #root
    end
  end
  if best then return best end
  for _, p in ipairs(port.list()) do
    for _, root in ipairs({ vim.fs.normalize(p.dir), paths.real(p.dir) }) do
      if root and vim.startswith(cpath, root .. "/") then return p.name end
    end
  end
end

--- Register every listed plugin directory as a root, so frames and
--- recorded paths under any of them compare (§7.1). Cheap: one realpath each.
function M.index_plugins()
  for _, p in ipairs(port.list()) do paths.add_root(p.dir) end
end

--- A plugin's main collection `<plugin>`, made on first need (§5): when it
--- adds snippets from code, or loads a file from outside its declared roots.
--- `@user` for your own.
---@param plugin string install name, or "@user"
---@return snipdex.Collection
function M.main_collection(plugin)
  if plugin == "@user" then
    return state.collections["@user"] or add_collection({ id = "@user", default = "on", provenance = "user",
      roots = {}, runtime = false, files = {} })
  end
  local entry = state.plugins[plugin]
  if not entry then
    for _, p in ipairs(port.list()) do
      if p.name == plugin then entry = M.discover_plugin(p) break end
    end
  end
  local prefix = entry and entry.prefix
  local id = prefix or ("!" .. plugin)
  local c = state.collections[id] or add_collection({ id = id, plugin = plugin, default = "on",
    provenance = "runtime", roots = {}, runtime = false, files = {},
    unnamed = (not prefix) and "collection id" or nil })
  if entry then
    if not vim.tbl_contains(entry.ids, id) then table.insert(entry.ids, 1, id) end
    -- A plugin whose manifest was skipped stays skipped: its records keep
    -- reading pending while it loads its own snippets (§6.3, F-CLAIMS).
    if entry.status ~= "skipped" then entry.status = "ok" end
  end
  return c
end

--- The collection a plugin's runtime adds join (§6.2): its main one.
---@param plugin string install name, or "@user"
---@return snipdex.Collection
function M.runtime_collection(plugin)
  local c = M.main_collection(plugin)
  c.runtime = true
  return c
end

--- Whether snipdex will load at least one collection from `dir` (§14).
---@param dir string
---@return boolean
function M.claims(dir)
  local real = paths.real(dir)
  if not real then return false end
  for _, p in ipairs(port.list()) do
    if paths.real(p.dir) == real then
      local e = M.discover_plugin(p)
      -- Only what a manifest or a convention declares: a plugin that
      -- loads its own snippets (or adds them from code) is not claimed.
      return e.status == "ok" and (e.declared or 0) > 0
    end
  end
  return false
end

---@return snipdex.Collection?
function M.get(id) return state.collections[id] end

local known_fts
--- VS Code language ids of a collection that match no known filetype
--- (§6.6, E6), such as `global`, `plaintext` or `shellscript`.
---@param id string
---@return string[]
function M.unknown_languages(id)
  local c = state.collections[id]
  if not c then return {} end
  if not known_fts then
    known_fts = { all = true }
    for _, ft in ipairs(vim.fn.getcompletion("", "filetype")) do known_fts[ft] = true end
  end
  local out, seen = {}, {}
  for _, f in pairs(c.files) do
    if f.format == "vscode" then
      for _, ft in ipairs(f.fts) do
        if not known_fts[ft] and not seen[ft] then seen[ft] = true; out[#out + 1] = ft end
      end
    end
  end
  table.sort(out)
  return out
end

--- Plain data, sorted by id.
---@return snipdex.Collection[]
function M.list()
  local out = {}
  for _, c in pairs(state.collections) do out[#out + 1] = vim.deepcopy(c) end
  table.sort(out, function(a, b) return a.id < b.id end)
  return out
end

---@return table<string, table>
function M.plugins() return vim.deepcopy(state.plugins) end
function M.notes() return vim.deepcopy(state.notes) end

--- For tests: add a collection as discovery would.
function M._add(c)
  local added = add_collection(c)
  for fmt, root in pairs(c.roots or {}) do set_root(added or c, fmt, root) end
  return added
end

--- For tests.
function M._reset()
  state.collections, state.plugins, state.labels, state.notes = {}, {}, {}, {}
  state.opts = { curated = {}, tiers = {} }
  state.discovered_all = false
  state.version = state.version + 1
  memo = {}
end

return M
