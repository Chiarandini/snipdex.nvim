--- What a host shows (design §14, §15.4-15.6): collections in a context,
--- snippet files per filetype, orphaned records, and the health audit.
--- Plain data only; nothing returned is a LuaSnip object.
local catalog = require("snipdex.catalog")
local paths = require("snipdex.paths")
local intake = require("snipdex.intake")
local identity = require("snipdex.identity")
local state = require("snipdex.state")
local store = require("snipdex.store")
local policy = require("snipdex.policy")
local actions = require("snipdex.actions")

local M = {}

local function plain(r)
  if not r then return nil end
  local out = {}
  for _, f in ipairs(policy.FIELDS) do out[f] = r[f] end
  out.layer, out.line = r.layer, r.line
  return out
end

-- The reason column for a deciding record (§5).
local function reason(w, held)
  if held then return "held" end
  if not w then return nil end
  local who = w.layer == 3 and ({ "coll", "coll", "file", "you" })[w.level] or "default"
  return w.ft and (who .. "\194\183" .. w.ft) or who
end
M.reason = reason

-- A collection's state over some (file, filetype) members, at collection
-- level or broader (§9.3's broad state): "on", "off" or "mixed", with the
-- first member's deciding record.
local function judge(members, ctx)
  local st, w
  for _, m in ipairs(members) do
    local r = state.resolve_pair(m, ctx, 2)
    if not st then
      st, w = r.state, r.w
    elseif st ~= r.state then
      st = "mixed"
    end
  end
  return st, w
end

local function gate(c, ctx, ft)
  local on, w = state.gate(c.tier, c.id, ctx, ft)
  return on, w
end

--- Collections in a context (§15.4's collections view).
---@param ctx table a state context
---@return table[]
function M.collections(ctx)
  catalog.discover_all()
  local loaded, autos, manual = {}, {}, {}
  intake.each(function(_, info)
    if info then
      loaded[info.collection] = true
      if info.kind == "autosnippets" then autos[info.collection] = true else manual[info.collection] = true end
    end
  end)
  local out = {}
  for _, view in ipairs(catalog.list()) do
    local c = catalog.get(view.id) or view
    local pairs_ = actions.served_pairs({ collection = c.id })
    local here = vim.tbl_filter(function(m) return ctx.Fset[m.ft] or m.ft == "all" end, pairs_)
    table.sort(here, function(a, b) return (ctx.Eorder[a.ft] or 99) < (ctx.Eorder[b.ft] or 99) end)
    local row = {
      id = c.id, tier = c.tier, label = c.label, plugin = c.plugin, default = c.default,
      provenance = c.provenance, loaded = loaded[c.id] or false, has_auto = autos[c.id] or false,
      -- Every loaded snippet an autosnippet: `on` (autosnippets held
      -- back) would switch on nothing, so a host offers off and on+auto.
      only_auto = (autos[c.id] and not manual[c.id]) or false,
      runtime = c.runtime, unnamed = c.unnamed, applies = #here > 0,
      unknown_languages = catalog.unknown_languages(c.id),
    }
    if #here > 0 then
      local st, w = judge(here, ctx)
      row.state, row.reason, row.winner = st, reason(w), plain(w)
      if row.has_auto and st ~= "off" then
        local on, gw = gate(c, ctx, here[1].ft)
        row.gate, row.gate_reason = on and "on" or "off", reason(gw)
        row.value = on and "on+auto" or "on"
      else
        row.value = st
      end
    end
    -- Per filetype, each judged as its own (F = {ft}).
    local fts, seen = {}, {}
    for _, m in ipairs(pairs_) do
      if m.ft ~= "all" and not seen[m.ft] then
        seen[m.ft] = true
        local fctx = state.context({ F = { m.ft }, E = { m.ft, "all" } })
        local members = vim.tbl_filter(function(x) return x.ft == m.ft end, pairs_)
        local st, w = judge(members, fctx)
        local entry = { ft = m.ft, state = st, reason = reason(w) }
        if row.has_auto and st ~= "off" then
          local on = gate(c, fctx, m.ft)
          entry.value = on and "on+auto" or "on"
        else
          entry.value = st
        end
        fts[#fts + 1] = entry
      end
    end
    table.sort(fts, function(a, b) return a.ft < b.ft end)
    row.fts = fts
    out[#out + 1] = row
  end
  return out
end

--- Snippet files for a filetype (§15.5 `:LuaSnipEdit`): every catalog file
--- serving it, with who owns it and whether it loaded.
---@param ft string
---@param user_root string|false
---@return table[]
function M.files(ft, user_root)
  catalog.discover_all()
  catalog.rescan_user_roots()
  local loaded_paths = {}
  for _, set in pairs(intake.sets()) do
    if set.cpath then loaded_paths[set.cpath] = true end
  end
  local errors = intake.load_errors()
  local out = {}
  for _, view in ipairs(catalog.list()) do
    local c = catalog.get(view.id) or view
    for rel, f in pairs(c.files) do
      if vim.tbl_contains(f.fts, ft) then
        local root = c.roots[f.format]
        local path = root and (root .. "/" .. rel)
        if path then
          local access = require("snipdex.protect").access(path)
          local broken = errors[path] ~= nil
          if not broken and c.tier == "user" and f.format == "lua" then
            broken = select(2, loadfile(path)) ~= nil
          end
          out[#out + 1] = { path = path, file = rel, collection = c.id, tier = c.tier, format = f.format,
            access = access, loaded = loaded_paths[path] or false, broken = broken or nil }
        end
      end
    end
  end
  table.sort(out, function(a, b)
    local am, bm = a.tier == "user", b.tier == "user"
    if am ~= bm then return am end
    if a.collection ~= b.collection then return a.collection < b.collection end
    return a.file < b.file
  end)
  return out
end

--- Policy records that no longer find their snippet, file or collection,
--- and those still pending (§9.6), with their line in the file.
---@return table `{ orphaned, pending, ambiguous }`, lists of `{ record, line, why }`
function M.records()
  local out = { orphaned = {}, pending = {}, ambiguous = {} } ---@type table
  local doc = store.doc()
  for _, r in ipairs(doc.records or {}) do
    local st, why
    if r.tier then
      st = "ok"
    else
      local c = catalog.get(r.collection)
      if r.level == 4 then
        local res = identity.resolve(r)
        st, why = res.status, res.why
      elseif not c then
        local res = identity.resolve({ collection = r.collection, file = r.file or "?", name = "?" })
        st, why = res.status == "orphaned" and "orphaned" or "pending", res.why
      elseif r.file and not c.files[r.file] and not c.runtime then
        st, why = "orphaned", "no such file"
      else
        st = "ok"
      end
    end
    if out[st] then out[st][#out[st] + 1] = { record = plain(r), line = r.line, why = why } end
  end
  return out
end

--- One collection in detail, for a host's card in its collections view
--- (§15.4): what it is and where it comes from, what of it applies in a
--- context, what has loaded so far, the user's records and copies touching
--- it, and what health would say about it. Loads nothing: `rows` are the
--- context's rows of this collection (snipdex.snippets), `row` its
--- collections() row there.
---@param id string
---@param rows table[]
---@param row table?
---@param opts? { examples?: integer }
---@return table?
function M.summary(id, rows, row, opts)
  local c = catalog.get(id)
  if not c then return nil end
  local examples = opts and opts.examples or 8
  local out = { id = id, label = c.label, tier = c.tier, plugin = c.plugin, provenance = c.provenance,
    default = c.default or "on", runtime = c.runtime or false, unnamed = c.unnamed, roots = {}, formats = {} }
  for fmt, root in pairs(c.roots or {}) do
    out.formats[#out.formats + 1] = fmt
    out.roots[#out.roots + 1] = root
  end
  table.sort(out.formats)
  table.sort(out.roots)
  local fts, nfiles = {}, 0
  for _, f in pairs(c.files or {}) do
    nfiles = nfiles + 1
    for _, ft in ipairs(f.fts or {}) do fts[ft] = true end
  end
  out.file_count, out.ft_count = nfiles, vim.tbl_count(fts)
  if row then
    for _, k in ipairs({ "applies", "state", "value", "reason", "gate", "gate_reason", "has_auto", "only_auto", "fts", "loaded" }) do
      out[k] = row[k]
    end
  end

  -- Here: the context's rows, by file, with examples in file order.
  local here = { count = #rows, auto = 0, not_on = 0, shadowed = 0, may_lose = 0, unnamed = {}, files = {} }
  local byfile = {}
  for _, r in ipairs(rows) do
    local auto = r.kind == "autosnippets"
    if auto then here.auto = here.auto + 1 end
    if r.state ~= "on" and r.state ~= "hidden" then here.not_on = here.not_on + 1 end
    if r.state == "shadowed" then here.shadowed = here.shadowed + 1 end
    if r.may_lose_to then here.may_lose = here.may_lose + 1 end
    if r.unnamed then here.unnamed[r.unnamed] = (here.unnamed[r.unnamed] or 0) + 1 end
    local file = r.id.file or ""
    local f = byfile[file]
    if not f then
      f = { file = file, count = 0, auto = 0, labels = {} }
      byfile[file] = f
      here.files[#here.files + 1] = f
    end
    f.count = f.count + 1
    if auto then f.auto = f.auto + 1 end
    -- A pattern names nothing a reader recognises; its name does.
    local label = r.pattern and (r.name ~= "" and r.name or r.desc) or table.concat(r.triggers, "/")
    f.labels[#f.labels + 1] = { line = r.source and r.source.line or math.huge, label = label or r.triggers[1] }
  end
  table.sort(here.files, function(a, b)
    if a.count ~= b.count then return a.count > b.count end
    return a.file < b.file
  end)
  for _, f in ipairs(here.files) do
    table.sort(f.labels, function(a, b) return a.line < b.line end)
    local seen, ex = {}, {}
    for _, l in ipairs(f.labels) do
      if #ex >= examples then break end
      if not seen[l.label] then
        seen[l.label] = true
        ex[#ex + 1] = l.label
      end
    end
    f.examples, f.labels = ex, nil
  end
  out.here = here

  -- Loaded so far, by the filetype each load was for: one per snippet.
  local loaded, seen = {}, {}
  for _, set in pairs(intake.sets()) do
    if set.collection == id and set.ft then
      for _, inst in ipairs(set.insts) do
        if intake.alive(inst) and not intake.is_superseded(inst) then
          local k = set.ft .. "\0" .. tostring(identity.key(inst, set.ft) or inst)
          if not seen[k] then
            seen[k] = true
            loaded[set.ft] = (loaded[set.ft] or 0) + 1
          end
        end
      end
    end
  end
  out.loaded_fts = {}
  for ft, n in pairs(loaded) do out.loaded_fts[#out.loaded_fts + 1] = { ft = ft, count = n } end
  table.sort(out.loaded_fts, function(a, b) return a.ft < b.ft end)

  -- The user's records naming it, at any level.
  out.records = {}
  for _, r in ipairs(store.doc().records or {}) do
    if r.collection == id then out.records[#out.records + 1] = plain(r) end
  end

  -- Copies: of its snippets, and, in a root of the user's, the copies it
  -- holds of others'.
  out.copies, out.holds = {}, {}
  local copies = require("snipdex.copies")
  local done = {}
  intake.each(function(inst, info)
    local link = info and info.link
    if not link or not link.rec then return end
    local key = identity.key(inst) or tostring(inst)
    if done[key] then return end
    done[key] = true
    local entry = { name = link.rec.name or link.rec.trigger, file = link.rec.file, collection = link.rec.collection,
      status = copies.status(inst).status, path = info.cpath }
    if link.rec.collection == id then out.copies[#out.copies + 1] = entry end
    if info.collection == id then out.holds[#out.holds + 1] = entry end
  end)

  -- What health would say.
  out.unknown_languages = catalog.unknown_languages(id)
  out.load_errors = {}
  for path, msg in pairs(intake.load_errors()) do
    for _, root in ipairs(out.roots) do
      if vim.startswith(path, root .. "/") or vim.startswith(paths.comparable(path), root .. "/") then
        out.load_errors[#out.load_errors + 1] = { path = path, msg = msg }
        break
      end
    end
  end
  table.sort(out.load_errors, function(a, b) return a.path < b.path end)
  return out
end

--- Name orphaned records once per session as they are found (§9.6): one
--- `orphaned` notice whose items are the new ones, each
--- `{ record, line, why }`, with `records = true` to tell it from a copy's.
function M.notice_orphans()
  local list = {}
  for _, o in ipairs(M.records().orphaned) do
    list[#list + 1] = { key = "record\0" .. policy.encode_record(o.record), value = o }
  end
  store.notice_batch("orphaned", list, { records = true })
end

-- Collision report (§10.4): within a tier, a trigger whose winner on Tab
-- comes down to insertion order (same priority, both on, in one filetype),
-- unless every one of them is conditional: snippets told apart by context
-- (`iff` for prose and for maths) are an author's design, not an accident
-- of order. Across tiers, `may lose`.
local function collisions()
  local undetermined, may_lose = {}, {}
  local by = {}
  intake.each(function(inst, info)
    if not info then return end
    local base = intake.base_of(inst)
    if state.literal(base) then
      local ft = info.ftlist[1]
      local key = ft .. "\0" .. tostring(rawget(base, "trigger"))
      local l = by[key]
      if not l then l = {}; by[key] = l end
      l[#l + 1] = inst
    end
  end)
  for key, list in pairs(by) do
    if #list > 1 then
      local ft, trig = key:match("^(.-)%z(.*)$")
      local ctx = state.context({ ft = ft })
      local on = {}
      for _, inst in ipairs(list) do
        local r = state.result(inst, ctx)
        if r.state == "on" and not r.suppressed and not r.replaced then on[#on + 1] = { inst = inst, r = r } end
        if r.may_lose_to then
          may_lose[#may_lose + 1] = { ft = ft, trigger = trig, id = identity.of(inst), to = identity.of(r.may_lose_to) }
        end
      end
      local tiers = {}
      for _, x in ipairs(on) do
        local info = intake.info(x.inst) or {}
        local k = tostring(info.tier) .. "\0" .. tostring(x.inst.priority)
        tiers[k] = tiers[k] or { ids = {}, unconditional = 0 }
        table.insert(tiers[k].ids, identity.of(x.inst))
        if state.unconditional(intake.base_of(x.inst)) then tiers[k].unconditional = tiers[k].unconditional + 1 end
      end
      for k, group in pairs(tiers) do
        if #group.ids > 1 and group.unconditional > 0 then
          undetermined[#undetermined + 1] = { ft = ft, trigger = trig, tier = k:match("^(.-)%z"), ids = group.ids }
        end
      end
    end
  end
  -- A stable order for health, whatever order pairs() went in.
  local function by_key(a, b)
    if a.ft ~= b.ft then return a.ft < b.ft end
    if a.trigger ~= b.trigger then return a.trigger < b.trigger end
    return tostring(a.tier or (a.to and a.to.collection) or "") < tostring(b.tier or (b.to and b.to.collection) or "")
  end
  table.sort(undetermined, by_key)
  table.sort(may_lose, by_key)
  return undetermined, may_lose
end

-- Instances of one identity live more than once in one filetype: a
-- collection registered twice (§10.3, health's external registrations).
local function repeats()
  local seen, out = {}, {}
  intake.each(function(inst, info)
    if not info then return end
    local id = identity.of(inst)
    if id and not id.unnamed then
      for _, ft in ipairs(info.ftlist) do
        local key = ft .. "\0" .. vim.inspect(id, { newline = "", indent = "" }) .. "\0" .. info.pos
        if seen[key] and seen[key] ~= inst then
          out[id.collection .. "\0" .. ft] = { collection = id.collection, ft = ft }
        end
        seen[key] = seen[key] or inst
      end
    end
  end)
  return vim.tbl_values(out)
end

--- Per-collection counts for health: on, off, shadowed, unnamed.
local function counts()
  local out = {}
  intake.each(function(inst, info)
    if not info then return end
    local c = out[info.collection] or { on = 0, off = 0, shadowed = 0, unnamed = 0 }
    out[info.collection] = c
    local r = state.result(inst, state.context({ ft = info.ftlist[1] }))
    if r.state == "off" or r.replaced then c.off = c.off + 1
    elseif r.shadowed_by then c.shadowed = c.shadowed + 1
    else c.on = c.on + 1 end
    local id = identity.of(inst)
    if id and id.unnamed then c.unnamed = c.unnamed + 1 end
  end)
  return out
end

-- Your snippets with an explicit priority below 1000 (§10.1 NEWS).
local function low_priorities()
  local out = {}
  intake.each(function(inst, info)
    if info and info.tier == "user" then
      local o = intake.originals(inst)
      if o and type(o.own_priority) == "number" and o.own_priority < 1000 then
        out[#out + 1] = { id = identity.of(inst), priority = o.own_priority }
      end
    end
  end)
  return out
end

--- The health audit (§14 `C.audit`, §15.6).
function M.audit(base)
  local undetermined, may_lose = collisions()
  local doc = store.doc()
  base.counts = counts()
  base.repeats = repeats()
  base.records = M.records()
  base.records.invalid = vim.tbl_map(function(i) return { line = i.line, reason = i.reason, raw = i.raw } end,
    doc.invalid or {})
  base.collisions = undetermined
  base.may_lose = may_lose
  base.low_priorities = low_priorities()
  local writable, why = policy.writable(store.path() or false)
  base.policy = { path = store.path(), status = doc.status, err = doc.err,
    writable = writable, not_writable = why,
    last_good_in_use = doc.status ~= "ok" and doc.status ~= "absent" and doc.status ~= "disabled",
    host_invalid = store.host_invalid() }
  return base
end

return M
