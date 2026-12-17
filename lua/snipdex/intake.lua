--- The intake hook (design §8.2) and the Lua loader's load_file guard (§8.4).
---
--- Every snippet LuaSnip files passes through the internal
--- `snippet_collection.add_snippets`, from its loaders and from
--- `ls.add_snippets` alike. Wrapping it once gives snipdex each instance
--- synchronously, before LuaSnip files it: it records LuaSnip's own values
--- in `originals`, attributes the instance to a collection, applies the tier
--- offset, and afterwards keeps the bookkeeping identity and policy read.
---
--- UPSTREAM: the hook on an internal function, and the wrappers on
--- `matches` and `show_condition` (state.lua), go when LuaSnip offers a
--- non-destructive enable/disable (#458; docs/upstream/05-issue-458.md).
local catalog = require("snipdex.catalog")
local paths = require("snipdex.paths")
local port = require("snipdex.port")

local M = {}

local OFFSET = { plugin = 0, curated = 10000, user = 20000 }

local S = {
  attached = false,
  stood_down = nil, ---@type string?
  guard = nil,      ---@type string? "on", or why it is off
  orig = nil,       -- LuaSnip's add_snippets
  NO_MATCH = nil,   -- LuaSnip's no_match, what invalidate() leaves on an instance
  originals = setmetatable({}, { __mode = "k" }), -- base -> LuaSnip's values
  info = setmetatable({}, { __mode = "k" }),      -- instance -> what snipdex knows
  superseded = setmetatable({}, { __mode = "k" }),
  by_key = {},  -- comparable add key -> { raw, insts }
  keyless = {}, -- collection id -> { list, set }
  sets = {},    -- load-set key -> set (§7.2): what identity keys together
  set_gen = 0,
  seq = 0,
  generation = 0,
  load_errors = {}, -- path -> message, once each
  listeners = {},
  dirs = {},    -- frames under these are never an author
}

--- The link a copy's object carries (set by snipdex.copies).
---@type fun(obj: table): table?
M.link_of = nil

--- Called for every live instance after an add, with its `originals`
--- entry: where policy installs its wrappers (Phase 2).
---@type fun(inst: table, o: table, info: table)?
M.on_alive = nil

local function upvalue(fn, name)
  for i = 1, 255 do
    local n, v = debug.getupvalue(fn, i)
    if not n then return nil end
    if n == name then return v end
  end
end

local function upvalue_names(fn)
  local out = {}
  for i = 1, 255 do
    local n = debug.getupvalue(fn, i)
    if not n then break end
    out[n] = true
  end
  return out
end

local function base_of(inst) return rawget(inst, "_expandable") or inst end
function M.base_of(inst) return base_of(inst) end

--- Dead: LuaSnip invalidated it, leaving its own `matches` as no_match.
--- Never the `invalidated` flag (§8.2 pass 2, step 1).
function M.alive(inst) return rawget(inst, "matches") ~= S.NO_MATCH end
local alive = M.alive

local function stand_down(reason)
  if not S.stood_down then S.stood_down = reason end
end
M.stand_down = stand_down

--- Whether a function is one of snipdex's wrappers (set by state).
---@type fun(fn: any): boolean
M.is_ours = function() return false end

-- Attach checks (§8.2). Returns nil and a reason on the first that fails.
local function checks()
  local ok, ls = pcall(require, "luasnip")
  if not ok then return nil, "LuaSnip is not installed" end
  local sc = require("luasnip.session.snippet_collection")
  if type(sc.add_snippets) ~= "function" then return nil, "snippet_collection.add_snippets is missing" end
  local nparams = debug.getinfo(sc.add_snippets, "u").nparams
  if nparams ~= 2 then return nil, ("snippet_collection.add_snippets takes %d parameters, not 2"):format(nparams) end

  local probe = ls.snippet({ trig = "snipdex-probe" }, { ls.text_node("") })
  local rep = rawget(probe, "resolveExpandParams")
  local names = type(rep) == "function" and upvalue_names(rep) or {}
  if not (names.condition and names.user_resolve) then
    return nil, "resolveExpandParams no longer closes over condition and user_resolve"
  end

  local dok, dup = pcall(function() return require("luasnip.nodes.duplicate").duplicate_expandable(probe) end)
  if not dok or type(dup) ~= "table" or rawget(dup, "_expandable") ~= probe then
    return nil, "duplicate_expandable no longer keeps _expandable"
  end

  local dead = ls.snippet({ trig = "snipdex-dead" }, { ls.text_node("") })
  local before = rawget(dead, "matches")
  dead:invalidate()
  local nm = rawget(dead, "matches")
  if type(nm) ~= "function" or nm == before then
    return nil, "invalidate() no longer leaves a raw matches"
  end
  S.NO_MATCH = nm
  return true
end

-- Where frames are never the author of a runtime add: snipdex's own modules,
-- LuaSnip, the plugin manager and Neovim's runtime.
local function author_skip_dirs(sc)
  local dirs = {}
  local me = debug.getinfo(1, "S").source:gsub("^@", "")
  dirs[#dirs + 1] = vim.fs.dirname(me) -- lua/snipdex
  local lsrc = debug.getinfo(S.orig or sc.add_snippets, "S").source:gsub("^@", "")
  local lroot = lsrc:match("^(.*/lua/luasnip)/")
  if lroot then dirs[#dirs + 1] = lroot end
  dirs[#dirs + 1] = vim.fs.normalize(vim.env.VIMRUNTIME or "")
  return dirs
end

local function under(p, dir) return dir ~= "" and (p == dir or vim.startswith(p, dir .. "/")) end

-- The plugin a runtime add comes from (§7.2): the nearest frame that is not
-- snipdex's, LuaSnip's or Neovim's. A plugin-manager frame there means the
-- manager called in on a plugin's behalf (lazy's `opts`/`config = true`), so
-- the plugin it is configuring is credited.
local function runtime_author()
  -- Cached once known; the manager may not be loaded when snipdex attaches.
  local manager = S.manager_dir
  if not manager then
    local ok, d = pcall(port.own_dir)
    manager = ok and d and vim.fs.normalize(d) or nil
    S.manager_dir = manager
  end
  for level = 3, 80 do
    local info = debug.getinfo(level, "Sl")
    if not info then break end
    local src = info.source
    if src:sub(1, 1) == "@" then
      local p = vim.fs.normalize(src:sub(2))
      local skip = false
      for _, d in ipairs(S.dirs) do
        if under(p, d) then skip = true break end
      end
      if not skip then
        if manager and under(p, manager) then
          return port.loading_plugin() or "@user", p .. ":" .. info.currentline
        end
        local plugin = catalog.plugin_of(paths.comparable(p))
        return plugin or "@user", p .. ":" .. info.currentline
      end
    end
  end
  return "@user", nil
end

-- `__snippets__<ft>__<path>` and `__autosnippets__<ft>__<path>`
-- (`loaders/util.lua:233`): the loader's add keys.
local function parse_key(key)
  if type(key) ~= "string" then return nil end
  local typ, ft, path = key:match("^__(%a+)__(.-)__(/.+)$")
  if typ ~= "snippets" and typ ~= "autosnippets" then return nil end
  return typ, ft, path
end

-- Add keys compare by (type, filetype, comparable path) (§8.2).
local function norm_key(key)
  local typ, ft, path = parse_key(key)
  if not (typ and ft and path) then return "raw\0" .. key end
  return typ .. "\0" .. ft .. "\0" .. paths.comparable(path)
end

local function clamp(p)
  p = tonumber(p) or 1000
  return math.min(math.max(p, 1), 9999)
end

-- Attribution for a recorded or keyed file path.
local function attribute_file(file)
  local cpath = paths.comparable(file)
  local c, rel, fmt = catalog.locate(cpath)
  if not c and paths.refresh_missing() then
    -- A root that did not exist when registered exists now: compare again,
    -- and re-key what was recorded under its old spelling.
    M.rekey()
    catalog.rescan_user_roots()
    cpath = paths.comparable(file)
    c, rel, fmt = catalog.locate(cpath)
  end
  if not c then
    -- A plugin not discovered yet: discover it, then look again.
    local plugin = catalog.plugin_of(cpath)
    local entry = plugin and catalog.discover(plugin)
    if entry and entry.status == "ok" then c, rel, fmt = catalog.locate(cpath) end
  end
  if c then
    return { collection = c.id, tier = c.tier, file = rel, fmt = fmt, unnamed = c.unnamed, cpath = cpath }
  end
  -- A file under no declared root (§9.6): its plugin's main collection, or
  -- yours; its snippets are unnamed.
  local plugin = catalog.plugin_of(cpath)
  local col = plugin and catalog.main_collection(plugin) or catalog.runtime_collection("@user")
  return { collection = col.id, tier = col.tier, file = nil, path = cpath, cpath = cpath,
    fmt = file:match("%.lua$") and "lua" or "vscode", unnamed = "outside a declared root" }
end

local function pass1(snippets, opts)
  S.seq = S.seq + 1
  local add = { seq = S.seq, key = opts.key, type = opts.type, entries = {} }
  local ktype, kft, kpath = parse_key(opts.key)
  add.kft = kft
  local by_file, runtime = {}, nil
  local function attr_for(file)
    if file then
      local a = by_file[file]
      if not a then a = attribute_file(file); by_file[file] = a end
      return a
    end
    if not runtime then
      local plugin, site = runtime_author()
      local col = catalog.runtime_collection(plugin)
      runtime = { collection = col.id, tier = col.tier, runtime = true, site = site, unnamed = col.unnamed }
    end
    return runtime
  end

  for ft, list in pairs(snippets) do
    for _, addable in ipairs(list) do
      local container = rawget(addable, "addable") or addable -- a DupAddable's original
      local csrc = rawget(container, "_source")
      -- A copy's link (§12.1), recorded by replaces() on the object it wraps.
      local link = M.link_of and M.link_of(container)
      for pos, inst in ipairs(addable:retrieve_all()) do
        local base = base_of(inst)
        local o = S.originals[base]
        if not o then
          -- A base already wrapped but missing from originals: its own
          -- values are lost, so snipdex stands down (§8.2).
          if M.is_ours(rawget(base, "show_condition")) or M.is_ours(rawget(base, "matches")) then
            error("a miss in originals")
          end
          o = { show_condition = base.show_condition, matches = base.matches,
            own_priority = rawget(base, "priority"), hidden = rawget(base, "hidden") }
          S.originals[base] = o
        end
        -- A multisnippet's children get the container's source (G2).
        -- UPSTREAM: removed when LuaSnip gives ms() children their source
        -- (docs/upstream/01-multisnippet-source.md).
        if csrc and base == inst and rawget(inst, "_source") == nil then rawset(inst, "_source", csrc) end
        local src = rawget(inst, "_source") or rawget(base, "_source")
        local file = (type(src) == "table" and type(src.file) == "string" and src.file) or kpath
        local a = attr_for(file)
        local p = opts.override_priority or o.own_priority or opts.default_priority or 1000
        rawset(inst, "priority", (OFFSET[a.tier] or 0) + clamp(p))
        add.entries[#add.entries + 1] = { inst = inst, base = base, o = o, ft = ft, pos = pos, attr = a,
          link = link or (M.link_of and M.link_of(base)),
          line = type(src) == "table" and src.line or nil }
      end
    end
  end
  local pass = {}
  for k, v in pairs(opts) do pass[k] = v end
  pass.override_priority, pass.default_priority = nil, nil
  return add, pass
end

-- The load sets an instance belongs to (§7.2): its file as loaded for one
-- filetype, or its runtime collection under each registered filetype.
local function touch(set)
  S.set_gen = S.set_gen + 1
  set.gen = S.set_gen
end

local function join_set(inst, info, kind, collection, file, ft)
  local key = table.concat({ kind, collection, file or "", ft or "" }, "\0")
  local set = S.sets[key]
  if not set then
    set = { key = key, kind = kind, collection = collection, file = file, ft = ft, fmt = info.fmt,
      unnamed = info.unnamed, insts = {}, member = {}, gen = 0, fts = {} }
    S.sets[key] = set
  end
  set.unnamed = info.unnamed
  -- The file as it was when loaded, for the reload pass (§8.4).
  if kind ~= "runtime" and info.cpath then
    set.cpath = info.cpath
    local st = vim.uv.fs_stat(info.cpath)
    set.stamp = st and (st.mtime.sec .. "." .. st.mtime.nsec .. ":" .. st.size) or nil
  end
  -- Every filetype its members are filed under, so a context finds the
  -- sets that can apply without walking every instance.
  for _, f in ipairs(info.ftlist) do set.fts[f] = true end
  if not set.member[inst] then
    set.member[inst] = true
    set.insts[#set.insts + 1] = inst
  end
  touch(set)
  -- Sets dropped by ls.cleanup() leave the instance's list.
  local keep = {}
  for _, s in ipairs(info.sets or {}) do
    if S.sets[s.key] == s and s ~= set then keep[#keep + 1] = s end
  end
  keep[#keep + 1] = set
  info.sets = keep
end

local function pass2(add, opts)
  local nk = add.key and norm_key(add.key)
  local rec
  if nk then
    local prev = S.by_key[nk]
    if prev then
      -- Replaced. Under another spelling LuaSnip keeps the old ones live.
      for _, inst in ipairs(prev.insts) do
        if prev.raw ~= add.key and alive(inst) then S.superseded[inst] = true end
        local pinfo = S.info[inst]
        for _, set in ipairs(pinfo and pinfo.sets or {}) do touch(set) end
      end
    end
    rec = { raw = add.key, insts = {}, set = {} }
    S.by_key[nk] = rec
  end

  for _, e in ipairs(add.entries) do
    local inst = e.inst
    if alive(inst) then
      if e.base ~= inst and rawget(inst, "invalidated") then
        -- A duplicate born invalidated from a cached original still expands
        -- on Tab: it is alive, so its flags are reset (§8.2, E54).
        -- UPSTREAM: removed when duplicate_expandable stops copying
        -- `invalidated` and `hidden` (docs/upstream/07-duplicate-invalidated.md).
        rawset(inst, "invalidated", false)
        rawset(inst, "hidden", e.o.hidden)
      end
      S.superseded[inst] = nil
      local info = S.info[inst]
      if not info then
        info = { fts = {}, ftlist = {} }
        S.info[inst] = info
      end
      local a = e.attr
      info.collection, info.tier, info.file, info.fmt = a.collection, a.tier, a.file, a.fmt
      info.path, info.runtime, info.site, info.unnamed = a.path, a.runtime or false, a.site, a.unnamed
      info.cpath, info.link = a.cpath, e.link
      info.base, info.pos, info.line, info.seq = e.base, e.pos, e.line, add.seq
      info.kind = inst.snippetType or opts.type or "snippets"
      info.load_ft = add.kft or e.ft
      info.keyed = nk ~= nil
      local rft = inst.filetype or e.ft
      if not info.fts[rft] then
        info.fts[rft] = true
        info.ftlist[#info.ftlist + 1] = rft
      end
      local bucket
      if rec then
        bucket = rec
      else
        bucket = S.keyless[a.collection]
        if not bucket then bucket = { insts = {}, set = {} }; S.keyless[a.collection] = bucket end
      end
      if not bucket.set[inst] then
        bucket.set[inst] = true
        bucket.insts[#bucket.insts + 1] = inst
      end
      if info.runtime then
        join_set(inst, info, "runtime", a.collection, nil, rft)
      elseif info.file then
        join_set(inst, info, "file", a.collection, info.file, info.load_ft)
      else
        join_set(inst, info, "outside", a.collection, info.path, info.load_ft)
      end
      if M.on_alive then M.on_alive(inst, e.o, info) end
    end
  end
  S.generation = S.generation + 1
  for _, fn in ipairs(S.listeners) do pcall(fn, S.generation) end
end

local function hook(snippets, opts)
  if S.stood_down or type(snippets) ~= "table" then return S.orig(snippets, opts) end
  opts = opts or {}
  local ok, add, pass = pcall(pass1, snippets, opts)
  if not ok then
    stand_down("the intake hook failed: " .. tostring(add))
    return S.orig(snippets, opts)
  end
  local r = S.orig(snippets, pass)
  local ok2, err = pcall(pass2, add, opts)
  if not ok2 then stand_down("the intake hook failed: " .. tostring(err)) end
  return r
end

-- The Lua loader's Collection class, reached before any collection exists
-- (§8.4, S12): from_lua.lazy_load -> _load -> Collection.
local function install_guard()
  local ok, from_lua = pcall(require, "luasnip.loaders.from_lua")
  if not ok then return "the Lua loader is missing" end
  local _load = type(from_lua.lazy_load) == "function" and upvalue(from_lua.lazy_load, "_load")
  local Collection = type(_load) == "function" and upvalue(_load, "Collection")
  if type(Collection) ~= "table" or type(Collection.load_file) ~= "function" then
    return "the Lua loader's Collection class cannot be reached"
  end
  local orig = Collection.load_file
  if rawget(Collection, "__snipdex_guard") then return "on" end
  -- UPSTREAM: removed when from_lua stops raising for a registered file
  -- deleted before it loaded (G14; docs/upstream/02-from-lua-deleted-file.md).
  Collection.load_file = function(self, path, ft)
    if not vim.uv.fs_stat(path) then
      -- As LuaSnip records it before a load, so a file that reappears reloads.
      if type(self.loaded_path_ft) == "table" then self.loaded_path_ft[path] = ft end
      return
    end
    local lok, err = pcall(orig, self, path, ft)
    if not lok then
      if not S.load_errors[path] then
        S.load_errors[path] = tostring(err)
        for _, fn in ipairs(S.listeners) do pcall(fn, S.generation, { load_error = path }) end
      end
    else
      S.load_errors[path] = nil
    end
  end
  rawset(Collection, "__snipdex_guard", orig)
  return "on"
end

--- Attach to LuaSnip (§8.2): run the checks, then wrap add_snippets once and
--- install the load_file guard. Returns false and the reason when snipdex
--- stands down.
---@return boolean attached, string? reason
function M.attach()
  if S.attached then return not S.stood_down, S.stood_down end
  S.attached = true
  local ok, why = checks()
  if not ok then
    stand_down(why)
    return false, why
  end
  local sc = require("luasnip.session.snippet_collection")
  S.orig = sc.add_snippets
  S.dirs = author_skip_dirs(sc)
  catalog.index_plugins()
  sc.add_snippets = hook
  S.guard = install_guard()
  return true
end

--- Recompute every add key's comparable form after a root resolved; two
--- records that now share one are one key: the later supersedes the other.
function M.rekey()
  local fresh = {}
  for _, rec in pairs(S.by_key) do
    local nk = norm_key(rec.raw)
    local prev = fresh[nk]
    if prev then
      local older, newer = prev, rec
      local ps = prev.insts[1] and S.info[prev.insts[1]] and S.info[prev.insts[1]].seq or 0
      local rs = rec.insts[1] and S.info[rec.insts[1]] and S.info[rec.insts[1]].seq or 0
      if ps > rs then older, newer = rec, prev end
      for _, inst in ipairs(older.insts) do
        if alive(inst) then S.superseded[inst] = true end
        local info = S.info[inst]
        for _, set in ipairs(info and info.sets or {}) do touch(set) end
      end
      fresh[nk] = newer
    else
      fresh[nk] = rec
    end
  end
  S.by_key = fresh
  S.generation = S.generation + 1
end

--- Live instances snipdex has recorded, with what it knows of each:
--- `fn(inst, info)`. Dead and superseded instances are skipped.
---@param fn fun(inst: table, info: table)
function M.each(fn)
  for _, rec in pairs(S.by_key) do
    for _, inst in ipairs(rec.insts) do
      if alive(inst) and not S.superseded[inst] then fn(inst, S.info[inst]) end
    end
  end
  for _, bucket in pairs(S.keyless) do
    local keep = {}
    for _, inst in ipairs(bucket.insts) do
      if alive(inst) then
        keep[#keep + 1] = inst
        fn(inst, S.info[inst])
      else
        bucket.set[inst] = nil
      end
    end
    bucket.insts = keep
  end
end

---@return table?
function M.info(inst) return S.info[inst] end
---@return table?
function M.originals(inst) return S.originals[base_of(inst)] end
function M.is_superseded(inst) return S.superseded[inst] == true end
function M.generation() return S.generation end
function M.stood_down() return S.stood_down end
function M.guard() return S.guard end
function M.load_errors() return vim.deepcopy(S.load_errors) end
function M.store_source()
  local ok, session = pcall(require, "luasnip.session")
  return ok and session.config and session.config.loaders_store_source == true
end

--- Count of superseded instances still live in LuaSnip, for health.
function M.superseded_count()
  local n = 0
  for inst in pairs(S.superseded) do
    if alive(inst) then n = n + 1 end
  end
  return n
end

---@param fn fun(generation: integer, what: table?)
function M.on_change(fn) S.listeners[#S.listeners + 1] = fn end

--- `User LuasnipCleanup` (§8.4): forget key and collection bookkeeping,
--- keep `originals`.
function M.cleanup()
  S.by_key, S.keyless, S.sets = {}, {}, {}
  S.generation = S.generation + 1
end

--- Every load set: `{ key, kind, collection, file, ft, fmt, unnamed, insts, gen }`.
--- `insts` may hold dead or superseded instances; identity filters them.
---@return table<string, table>
function M.sets() return S.sets end

--- Mark the sets of an instance changed (it died outside an add).
function M.touch_instance(inst)
  local info = S.info[inst]
  for _, set in ipairs(info and info.sets or {}) do touch(set) end
  S.generation = S.generation + 1
end

M.OFFSET = OFFSET

--- For tests: the raw state.
function M._state() return S end

return M
