--- Identity (design §7): what each snippet is called, so a stored record
--- finds it again in every session, and how a record resolves.
---
--- Keys are computed per load set: one file's instances as loaded for one
--- filetype (its snippets and autosnippets adds together), or a runtime
--- collection's instances registered under one filetype. A file loaded for
--- several filetypes yields the same keys in each, since its content is the
--- same; a repeat of a file never counts against itself.
local intake = require("snipdex.intake")
local catalog = require("snipdex.catalog")

local M = {}

local cache = { generation = -1 }

-- The entry an instance belongs to: a LuaSnip duplicate is its original's
-- entry, and a multisnippet's children (VS Code multi-prefix, Lua `ms()`)
-- share the object they expand to. Plain snippets are their own (`_S` sets
-- `snip.snippet = snip`); a proxy has no raw `snippet`.
local function group_of(base) return rawget(base, "snippet") or base end

local function new_set(kind, collection, file, ft, fmt)
  return { kind = kind, collection = collection, file = file, ft = ft, fmt = fmt,
    groups = {}, list = {}, by_name = {}, by_trig = {} }
end

local function add_to_set(set, inst, info)
  local g = group_of(info.base)
  local entry = set.groups[g]
  if not entry then
    entry = { group = g, insts = {}, pos = math.huge, kinds = {}, set = set }
    set.groups[g] = entry
    set.list[#set.list + 1] = entry
  end
  entry.insts[#entry.insts + 1] = inst
  entry.kinds[info.kind] = true
  -- The entry is named and triggered by its first child (§7.2): a VS Code
  -- entry's JSON key, an ms's common.name, or else its first trigger.
  if info.pos < entry.pos then
    entry.pos = info.pos
    entry.name = rawget(info.base, "name")
    entry.trigger = rawget(info.base, "trigger")
    entry.line = info.line
  end
  entry.multi = entry.multi or (rawget(info.base, "snippet") ~= nil and rawget(info.base, "snippet") ~= info.base)
end

-- Within one trigger's entries: an entry's position is defined when every
-- other entry with the trigger has a known line different from its own
-- (§7.2: unnamed when those lines are unknown or equal).
local function positions(entries)
  for _, e in ipairs(entries) do
    local defined, rank = true, 1
    for _, o in ipairs(entries) do
      if o ~= e then
        if not (e.line and o.line) or o.line == e.line then
          defined = false
        elseif o.line < e.line then
          rank = rank + 1
        end
      end
    end
    e.nth = defined and rank or nil
  end
end

local function key_set(set, store_source)
  for _, e in ipairs(set.list) do
    local n = e.name
    if n ~= nil then
      local b = set.by_name[n] or {}
      b[#b + 1] = e
      set.by_name[n] = b
    end
    local t = e.trigger
    if t ~= nil then
      local b = set.by_trig[t] or {}
      b[#b + 1] = e
      set.by_trig[t] = b
    end
  end
  for _, list in pairs(set.by_trig) do positions(list) end

  for _, e in ipairs(set.list) do
    local id = { collection = set.collection }
    if set.unnamed then
      e.unnamed = set.unnamed
    elseif set.kind == "runtime" then
      if e.name ~= nil and #set.by_name[e.name] == 1 then
        id.name = e.name
        e.id = id
      else
        e.unnamed = "a name repeated within a runtime collection"
      end
    elseif not store_source then
      e.unnamed = "no source recorded"
    else
      id.file = set.file
      local unique = e.name ~= nil and #set.by_name[e.name] == 1
      if unique then
        id.name = e.name
        -- Lua records carry a hint for when the name later matches several (§7.3).
        if set.fmt == "lua" and e.trigger ~= nil and e.nth then
          id.hint = { trigger = e.trigger, nth = e.nth }
        end
        e.id = id
      elseif set.fmt == "lua" and e.trigger ~= nil and e.nth then
        id.trigger, id.nth = e.trigger, e.nth
        e.id = id
      elseif set.fmt == "lua" then
        e.unnamed = "a trigger that repeats with no usable lines"
      else
        e.unnamed = "a repeated name"
      end
    end
  end
end

local function compute()
  local sets = {}
  local by_inst = setmetatable({}, { __mode = "k" })
  local store_source = intake.store_source()
  intake.each(function(inst, info)
    if not info then return end
    local list = {}
    if info.runtime then
      for _, ft in ipairs(info.ftlist) do
        list[#list + 1] = { "runtime", info.collection, nil, ft }
      end
    elseif info.file then
      list[1] = { "file", info.collection, info.file, info.load_ft }
    else
      list[1] = { "outside", info.collection, info.path, info.load_ft }
    end
    for _, k in ipairs(list) do
      local sk = table.concat({ k[1], k[2], k[3] or "", k[4] or "" }, "\0")
      local set = sets[sk]
      if not set then
        set = new_set(k[1], k[2], k[3], k[4], info.fmt)
        set.unnamed = info.unnamed
        sets[sk] = set
      end
      add_to_set(set, inst, info)
      local per = by_inst[inst] or {}
      per[#per + 1] = set
      by_inst[inst] = per
    end
  end)
  for _, set in pairs(sets) do key_set(set, store_source) end
  cache = { generation = intake.generation(), sets = sets, by_inst = by_inst }
end

local function fresh()
  if cache.generation ~= intake.generation() then compute() end
  return cache
end

local function entry_in(set, inst)
  local g = group_of(intake.base_of(inst))
  return set.groups[g]
end

local function public(e, set)
  if e.id then return vim.deepcopy(e.id) end
  if set.kind == "outside" then return { collection = set.collection, path = set.file, unnamed = e.unnamed } end
  return { collection = set.collection, file = set.file, unnamed = e.unnamed }
end

--- An instance's identity: `{ collection, file, name, hint? }`,
--- `{ collection, file, trigger, nth }`, `{ collection, name }` (runtime),
--- or `{ collection, file?, unnamed = cause }`. A runtime instance filed
--- under several filetypes is named per filetype; pass `ft` to choose.
---@param inst table
---@param ft string?
---@return table?
function M.of(inst, ft)
  local c = fresh()
  local sets = c.by_inst[inst]
  if not sets then return nil end
  local pick = sets[1]
  if ft then
    for _, s in ipairs(sets) do
      if s.ft == ft then pick = s break end
    end
  end
  local e = entry_in(pick, inst)
  return e and public(e, pick) or nil
end

--- Every entry, as plain data: identity or unnamed cause, the load set's
--- filetype, triggers, kinds, line, and its live instances.
---@return table[]
function M.entries()
  local c = fresh()
  local out = {}
  for _, set in pairs(c.sets) do
    for _, e in ipairs(set.list) do
      local trigs = {}
      for _, inst in ipairs(e.insts) do
        local b = intake.base_of(inst)
        trigs[rawget(b, "trigger") or "?"] = true
      end
      local tl = vim.tbl_keys(trigs)
      table.sort(tl)
      local kinds = vim.tbl_keys(e.kinds)
      table.sort(kinds)
      out[#out + 1] = { id = public(e, set), ft = set.ft, kind = set.kind, triggers = tl,
        kinds = kinds, line = e.line, instances = e.insts, group = e.group }
    end
  end
  return out
end

-- Whether a load set is the one a record names.
local function set_matches(set, rec)
  if set.collection ~= rec.collection or set.unnamed then return false end
  if rec.file ~= nil then return set.kind == "file" and set.file == rec.file end
  return set.kind == "runtime"
end

-- A record's entry within one load set, by the record's own key form
-- (§7.3): the entry, or nil and whether it was ambiguous.
local function pick_in(set, rec)
  if rec.name ~= nil then
    local cands = set.by_name[rec.name] or {}
    if #cands == 1 then return cands[1] end
    if #cands == 0 then return nil, false end
    -- Several: only a Lua record's hint may choose, and only exactly one.
    if rec.hint and rec.file ~= nil then
      local hit
      for _, e in ipairs(cands) do
        if e.trigger == rec.hint.trigger and e.nth == rec.hint.nth then
          if hit then return nil, true end
          hit = e
        end
      end
      if hit then return hit end
    end
    return nil, true
  end
  if rec.trigger ~= nil and rec.nth ~= nil then
    local list = set.by_trig[rec.trigger] or {}
    for _, e in ipairs(list) do
      if e.nth == rec.nth then return e end
    end
    return nil, #list >= rec.nth
  end
  return nil, false
end

--- How a stored entry record resolves (§7.3, §9.6), by its own key form.
---@param rec table `{ collection, file, name, hint? }` | `{ collection, file, trigger, nth }` | `{ collection, name }`
---@return { status: "resolved"|"ambiguous"|"orphaned"|"pending"|"unloaded", why: string?, entries: table[]? }
function M.resolve(rec)
  local c = fresh()
  local col = catalog.get(rec.collection)
  if not col then
    -- Pending while the collection may still appear (§9.6).
    local id = rec.collection
    if id == "@user" or vim.startswith(id, "@user/") then
      return { status = "pending", why = "root not registered" }
    end
    local prefix = id:match("^([^/]+)")
    for name, p in pairs(catalog.plugins()) do
      if p.prefix == prefix or name == prefix then
        if p.status == "skipped" then return { status = "pending", why = "manifest skipped" } end
        if not id:find("/", 1, true) then return { status = "pending", why = "no snippets added yet" } end
        return { status = "orphaned", why = "no such collection" }
      end
    end
    return { status = "pending", why = "not installed" }
  end

  local matched, ambiguous, seen = {}, false, false
  for _, set in pairs(c.sets) do
    if set_matches(set, rec) then
      seen = true
      local e, amb = pick_in(set, rec)
      if e then matched[#matched + 1] = e end
      ambiguous = ambiguous or amb == true
    end
  end
  if #matched > 0 then return { status = "resolved", entries = matched } end
  if ambiguous then return { status = "ambiguous" } end
  if not seen then
    if rec.file == nil then return { status = "pending", why = "no snippets added yet" } end
    if col.files[rec.file] then return { status = "unloaded" } end
    return { status = "orphaned", why = "no such file" }
  end
  return { status = "orphaned", why = "no such snippet" }
end

--- Whether an entry record selects this instance, judged in the
--- instance's own load set(s).
---@param rec table
---@param inst table
---@return boolean
function M.selects(rec, inst)
  local c = fresh()
  for _, set in ipairs(c.by_inst[inst] or {}) do
    if set_matches(set, rec) then
      local e = entry_in(set, inst)
      if e and pick_in(set, rec) == e then return true end
    end
  end
  return false
end

function M._invalidate() cache = { generation = -1 } end

return M
