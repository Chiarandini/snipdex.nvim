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

-- The entry an instance belongs to: a LuaSnip duplicate is its original's
-- entry, and a multisnippet's children (VS Code multi-prefix, Lua `ms()`)
-- share the object they expand to. Plain snippets are their own (`_S` sets
-- `snip.snippet = snip`); a proxy has no raw `snippet`.
local function group_of(base) return rawget(base, "snippet") or base end

local function add_to_set(c, inst, info)
  local g = group_of(info.base)
  local entry = c.groups[g]
  if not entry then
    entry = { group = g, insts = {}, pos = math.huge, kinds = {}, set = c.set }
    c.groups[g] = entry
    c.list[#c.list + 1] = entry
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

local function key_set(c, store_source)
  local set = c.set
  for _, e in ipairs(c.list) do
    if e.name ~= nil then
      local b = c.by_name[e.name] or {}
      b[#b + 1] = e
      c.by_name[e.name] = b
    end
    if e.trigger ~= nil then
      local b = c.by_trig[e.trigger] or {}
      b[#b + 1] = e
      c.by_trig[e.trigger] = b
    end
  end
  for _, list in pairs(c.by_trig) do positions(list) end

  for _, e in ipairs(c.list) do
    local id = { collection = set.collection }
    if set.unnamed then
      e.unnamed = set.unnamed
    elseif set.kind == "outside" then
      e.unnamed = "outside a declared root"
    elseif set.kind == "runtime" then
      if e.name ~= nil and #c.by_name[e.name] == 1 then
        id.name = e.name
        e.id = id
      else
        e.unnamed = "a name repeated within a runtime collection"
      end
    elseif not store_source then
      e.unnamed = "no source recorded"
    else
      id.file = set.file
      local unique = e.name ~= nil and #c.by_name[e.name] == 1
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

-- Computed sets, by set object; recomputed when the set changed (its
-- `gen`) or LuaSnip's store_source setting did.
local computed = setmetatable({}, { __mode = "k" })

local function compute(set)
  local store_source = intake.store_source()
  local c = computed[set]
  if c and c.gen == set.gen and c.store_source == store_source then return c end
  c = { set = set, gen = set.gen, store_source = store_source, groups = {}, list = {}, by_name = {}, by_trig = {} }
  local keep, member = {}, {}
  for _, inst in ipairs(set.insts) do
    local info = intake.info(inst)
    if info and intake.alive(inst) and not intake.is_superseded(inst) then
      keep[#keep + 1] = inst
      member[inst] = true
      add_to_set(c, inst, info)
    end
  end
  set.insts, set.member = keep, member -- prune the dead
  key_set(c, store_source)
  computed[set] = c
  return c
end
M._compute = compute

local function entry_in(c, inst)
  return c.groups[group_of(intake.base_of(inst))]
end

local function public(e, set)
  if e.id then return vim.deepcopy(e.id) end
  if set.kind == "outside" then return { collection = set.collection, path = set.file, unnamed = e.unnamed } end
  return { collection = set.collection, file = set.file, unnamed = e.unnamed }
end

-- The computed sets an instance belongs to.
local function sets_of(inst)
  local info = intake.info(inst)
  local out = {}
  for _, set in ipairs(info and info.sets or {}) do
    if intake.sets()[set.key] == set then out[#out + 1] = compute(set) end
  end
  return out
end
M._sets_of = sets_of

--- An instance's identity: `{ collection, file, name, hint? }`,
--- `{ collection, file, trigger, nth }`, `{ collection, name }` (runtime),
--- or `{ collection, file?, unnamed = cause }`. A runtime instance filed
--- under several filetypes is named per filetype; pass `ft` to choose.
---@param inst table
---@param ft string?
---@return table?
function M.of(inst, ft)
  local sets = sets_of(inst)
  local pick = sets[1]
  if not pick then return nil end
  if ft then
    for _, c in ipairs(sets) do
      if c.set.ft == ft then pick = c break end
    end
  end
  local e = entry_in(pick, inst)
  return e and public(e, pick.set) or nil
end

--- The entry of an instance in one of its sets (internal): `{ id?, unnamed?,
--- name, trigger, nth, line, insts, group }` and the computed set.
function M.entry(inst, ft)
  local sets = sets_of(inst)
  local pick = sets[1]
  if not pick then return nil end
  if ft then
    for _, c in ipairs(sets) do
      if c.set.ft == ft then pick = c break end
    end
  end
  return entry_in(pick, inst), pick
end

--- A stable key for an entry's identity: its canonical id when named, else
--- the object its instances expand to (§10.3's repeats).
function M.key(inst, ft)
  local e, c = M.entry(inst, ft)
  if not e then return nil end
  if e.id then
    if not e.idkey then
      local id = e.id
      e.idkey = table.concat({ id.collection, id.file or "", id.name or "", id.trigger or "", tostring(id.nth or "") }, "\0")
    end
    return e.idkey
  end
  return e.group
end

local function entry_data(e, set)
  local trigs = {}
  for _, inst in ipairs(e.insts) do
    trigs[rawget(intake.base_of(inst), "trigger") or "?"] = true
  end
  local tl = vim.tbl_keys(trigs)
  table.sort(tl)
  local kinds = vim.tbl_keys(e.kinds)
  table.sort(kinds)
  return { id = public(e, set), ft = set.ft, kind = set.kind, triggers = tl, kinds = kinds, line = e.line,
    instances = e.insts, group = e.group }
end

--- Every entry, as plain data: identity or unnamed cause, the load set's
--- filetype, triggers, kinds, line, and its live instances. `fts` limits
--- it to sets whose filetype is among them (runtime sets by registered
--- filetype, file sets by the filetype they were loaded for, plus any
--- instance of theirs filed under one of `fts` by its own field).
---@param fts? table<string, boolean>
---@return table[]
function M.entries(fts)
  local out = {}
  for _, set in pairs(intake.sets()) do
    local want = not fts or fts[set.ft]
    if not want and set.kind ~= "runtime" then
      for _, inst in ipairs(set.insts) do
        local info = intake.info(inst)
        for _, ft in ipairs(info and info.ftlist or {}) do
          if fts and fts[ft] then want = true break end
        end
        if want then break end
      end
    end
    if want then
      local c = compute(set)
      for _, e in ipairs(c.list) do out[#out + 1] = entry_data(e, set) end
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

-- A record's entry within one computed set, by the record's own key form
-- (§7.3): the entry, or nil and whether it was ambiguous.
local function pick_in(c, rec)
  if rec.name ~= nil then
    local cands = c.by_name[rec.name] or {}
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
    local list = c.by_trig[rec.trigger] or {}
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
        if p.pending_ids and p.pending_ids[id] then return { status = "pending", why = "needs a newer snipdex" } end
        if not id:find("/", 1, true) then return { status = "pending", why = "no snippets added yet" } end
        return { status = "orphaned", why = "no such collection" }
      end
    end
    return { status = "pending", why = "not installed" }
  end

  local matched, ambiguous, seen = {}, false, false
  for _, set in pairs(intake.sets()) do
    if set_matches(set, rec) then
      local c = compute(set)
      if #c.list > 0 then
        seen = true
        local e, amb = pick_in(c, rec)
        if e then matched[#matched + 1] = entry_data(e, set) end
        ambiguous = ambiguous or amb == true
      end
    end
  end
  if #matched > 0 then return { status = "resolved", entries = matched } end
  if ambiguous then return { status = "ambiguous" } end
  if not seen then
    if rec.file == nil then return { status = "pending", why = "no snippets added yet" } end
    if col.files[rec.file] then return { status = "unloaded" } end
    local entry = col.plugin and catalog.plugins()[col.plugin]
    if entry and entry.pending_ids and entry.pending_ids[rec.collection] then
      return { status = "pending", why = "needs a newer snipdex" }
    end
    return { status = "orphaned", why = "no such file" }
  end
  return { status = "orphaned", why = "no such snippet" }
end

--- Whether an entry record selects this instance, judged in the
--- instance's own load set(s). A runtime instance is judged in its set for
--- `ft` (its applying filetype) when given: its name may repeat in one
--- filetype and not another (§7.2).
---@param rec table
---@param inst table
---@param ft string?
---@return boolean
function M.selects(rec, inst, ft)
  for _, c in ipairs(sets_of(inst)) do
    if set_matches(c.set, rec) and (not ft or c.set.kind ~= "runtime" or c.set.ft == ft) then
      local e = entry_in(c, inst)
      if e and pick_in(c, rec) == e then return true end
    end
  end
  return false
end

return M
