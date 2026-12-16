--- Actions (design §9.3): `C.set`, the algorithm every key in the picker and
--- the collections view runs. Each selector is judged in its own context, on
--- the state the earlier ones left; the file is written once.
local intake = require("snipdex.intake")
local identity = require("snipdex.identity")
local catalog = require("snipdex.catalog")
local policy = require("snipdex.policy")
local store = require("snipdex.store")
local state = require("snipdex.state")

local M = {}

local TARGET = { "tier", "collection", "file", "name", "trigger", "nth" }

local function is_entry(sel) return sel.name ~= nil or sel.trigger ~= nil end
local function level_of(sel)
  return sel.tier and 1 or is_entry(sel) and 4 or sel.file and 3 or 2
end

-- Same target and kind, any ft.
local function same_target(a, b)
  for _, f in ipairs(TARGET) do
    if a[f] ~= b[f] then return false end
  end
  return a.kind == b.kind
end

-- The (file, filetype) pairs a tier, collection or file selector covers.
local function served_pairs(sel)
  return M.served_pairs(sel)
end

function M.served_pairs(sel)
  local cols = {}
  if sel.tier then
    for _, c in ipairs(catalog.list()) do
      if c.tier == sel.tier then cols[#cols + 1] = c end
    end
  else
    local c = catalog.get(sel.collection)
    if c then cols[1] = c end
  end
  local out = {}
  for _, c in ipairs(cols) do
    for rel, f in pairs(c.files) do
      if not sel.file or sel.file == rel then
        for _, ft in ipairs(f.fts) do
          out[#out + 1] = { tier = c.tier, collection = c.id, file = rel, ft = ft }
        end
      end
    end
    if c.runtime and not sel.file then
      -- A runtime collection's pairs: (none, ft) for each filetype it has added to.
      local fts = {}
      for _, set in pairs(intake.sets()) do
        if set.collection == c.id and set.kind == "runtime" then fts[set.ft] = true end
      end
      for ft in pairs(fts) do out[#out + 1] = { tier = c.tier, collection = c.id, ft = ft } end
    end
  end
  table.sort(out, function(a, b)
    if a.ft ~= b.ft then return a.ft < b.ft end
    if a.collection ~= b.collection then return a.collection < b.collection end
    return (a.file or "") < (b.file or "")
  end)
  return out
end

-- The members of a selector in a context (§9.3 terms).
local function members(sel, ctx)
  local out = {}
  if is_entry(sel) then
    local seen = {}
    intake.each(function(inst, info)
      if not info or info.collection ~= sel.collection or seen[inst] then return end
      seen[inst] = true
      local r = state.result(inst, ctx)
      if r.applies and not r.suppressed and identity.selects(sel, inst, r.ft) then
        local registered = false
        for _, ft in ipairs(info.ftlist) do
          if ctx.Fset[ft] or ft == "all" then registered = true break end
        end
        if registered then out[#out + 1] = { inst = inst, ft = r.ft } end
      end
    end)
  else
    for _, m in ipairs(served_pairs(sel)) do
      if ctx.Fset[m.ft] or m.ft == "all" then out[#out + 1] = m end
    end
  end
  table.sort(out, function(a, b)
    local x, y = ctx.Eorder[a.ft] or math.huge, ctx.Eorder[b.ft] or math.huge
    if x ~= y then return x < y end
    return (a.collection or "") .. (a.file or "") < (b.collection or "") .. (b.file or "")
  end)
  return out
end

-- Broad state of a member at the selector's level or broader (§9.3).
local function broad(sel, m, ctx)
  if m.inst then
    local r = state.resolve(m.inst, ctx)
    local w = r.w
    if r.held then w = r.gate_w end
    return r.state, w, r
  end
  local r = state.resolve_pair(m, ctx, level_of(sel), sel.kind == "auto")
  return r.state, r.w, r
end

-- Whether a record of yours is "at S" (§9.3): S's target and kind, with an
-- ft that matches a member (S without ft) or exactly S's (S with ft). For
-- an entry, a record in the other key form resolving to the same snippet.
local function at_S(r, sel, mems, ctx)
  local target = same_target(r, sel)
  if not target and is_entry(sel) and is_entry(r) and r.collection == sel.collection
    and (r.file == sel.file) and r.kind == nil then
    for _, m in ipairs(mems) do
      if identity.selects(r, m.inst, m.ft) then target = true break end
    end
  end
  if not target then return false end
  if sel.ft then return r.ft == sel.ft end
  if r.ft == nil then return true end
  if ctx.Fset[r.ft] then return true end
  for _, m in ipairs(mems) do
    if m.ft == r.ft then return true end
  end
  return false
end

local function clean(sel, want, ft)
  local r = {}
  for _, f in ipairs(policy.FIELDS) do r[f] = sel[f] end
  r.ft, r.state = ft, want
  local v = assert(policy.validate(r))
  v.layer = 3
  return v
end

local function with(working, fn)
  local all = {}
  for _, r in ipairs(store.records()) do
    if r.layer ~= 3 then all[#all + 1] = r end
  end
  for _, r in ipairs(working) do
    r.layer = 3
    all[#all + 1] = r
  end
  return state.with_records(all, fn)
end

local function reach(removed, written, want, still, sel)
  local everywhere, fts, seen = false, {}, {}
  for _, list in ipairs({ removed, written }) do
    for _, r in ipairs(list) do
      if r.ft == nil then everywhere = true
      elseif not seen[r.ft] then seen[r.ft] = true; fts[#fts + 1] = r.ft end
    end
  end
  table.sort(fts)
  local text
  if everywhere then
    -- Your same-target records for one filetype that still say otherwise.
    local except, seen_ft = {}, {}
    for _, r in ipairs(still or {}) do
      if r.ft and r.state ~= want and same_target(r, sel) and not seen_ft[r.ft] then
        seen_ft[r.ft] = true
        except[#except + 1] = r.ft
      end
    end
    table.sort(except)
    text = want .. " everywhere" .. (#except > 0 and (" except " .. table.concat(except, ", ")) or "")
  elseif #fts > 0 then
    text = want .. " in " .. table.concat(fts, ", ") .. (#fts == 1 and " only" or "")
  end
  return { everywhere = everywhere, fts = fts, state = want, text = text }
end

-- One selector, applied to the working records. Returns its result.
local function apply_one(item, want, working)
  local sel = vim.deepcopy(item.selector or item)
  sel.state = nil
  local ctx = state.context(item.ctx)
  if sel.unnamed then
    return { refused = "unnamed", cause = sel.unnamed,
      alternative = sel.file and { collection = sel.collection, file = sel.file } or { collection = sel.collection } }
  end
  local probe = vim.deepcopy(sel)
  probe.state = want
  local ok, why = policy.validate(probe)
  if not ok then return { refused = "invalid", cause = why } end

  return with(working, function()
    local mems = members(sel, ctx)
    if #mems == 0 then
      if is_entry(sel) then return { refused = "not_here" } end
      local fts, seen = {}, {}
      for _, m in ipairs(served_pairs(sel)) do
        if not seen[m.ft] and m.ft ~= "all" then seen[m.ft] = true; fts[#fts + 1] = m.ft end
      end
      table.sort(fts)
      return { refused = "choose_ft", fts = fts }
    end
    -- 4. Already as wanted here.
    local all_want, first_w = true, nil
    for _, m in ipairs(mems) do
      local st, w = broad(sel, m, ctx)
      if st ~= want then all_want = false break end
      first_w = first_w or w
    end
    if all_want then
      local hidden = mems[1].inst and rawget(mems[1].inst, "hidden") == true or nil
      return { already = want, w = first_w, hidden = hidden, removed = {}, written = {} }
    end
    return { mems = mems, ctx = ctx }
  end)
end

local function finish(sel, want, working, mems, ctx)
  -- 5. Remove your records at S that are not `want`.
  local removed, keep = {}, {}
  for _, r in ipairs(working) do
    if r.state ~= want and at_S(r, sel, mems, ctx) then removed[#removed + 1] = r else keep[#keep + 1] = r end
  end
  -- 6-7. Members still not `want`: write {S, ft = S.ft or w.ft, want}.
  local written = {}
  local M_ = with(keep, function()
    local out = {}
    for _, m in ipairs(mems) do
      local st, w = broad(sel, m, ctx)
      if st ~= want then out[#out + 1] = { m = m, w = w } end
    end
    return out
  end)
  if #M_ > 0 then
    local w = M_[1].w
    local rec = clean(sel, want, sel.ft or (w and w.ft) or nil)
    local exists = false
    for _, r in ipairs(keep) do
      if policy.same_selector(r, rec) and r.state == rec.state then exists = true break end
    end
    if not exists then
      keep[#keep + 1] = rec
      written[1] = rec
    end
  end
  -- 8. What still differs: your narrower records inside S, and your
  -- same-target records for other filetypes.
  local function inside(r)
    if r.kind ~= sel.kind then return false end
    if sel.tier then
      local c = r.collection and catalog.get(r.collection)
      return c ~= nil and c.tier == sel.tier
    end
    if r.collection ~= sel.collection or level_of(r) <= level_of(sel) then return false end
    return not sel.file or r.file == sel.file
  end
  local still = {}
  for _, r in ipairs(keep) do
    if r.state ~= want and (inside(r) or (same_target(r, sel) and not at_S(r, sel, mems, ctx))) then
      still[#still + 1] = r
    end
  end
  local changed = #M_
  return keep, { removed = removed, written = written, reach = reach(removed, written, want, still, sel), still_differs = still,
    changed = changed }
end

local function plain(list)
  local out = {}
  for _, r in ipairs(list or {}) do
    local p = {}
    for _, f in ipairs(policy.FIELDS) do p[f] = r[f] end
    out[#out + 1] = p
  end
  return out
end

--- `C.set` (§9.3). Each item is `{ selector, ctx }`; the context is
--- `{ win = w }`, `{ ft = x }` or `{ F, E }`.
---@param items { selector: table, ctx: table }[]
---@param want "on"|"off"
---@return table
function M.set(items, want)
  assert(want == "on" or want == "off", "want must be on or off")
  local cause, detail = store.refusal()
  if cause then
    return { saved = false, refused = cause, detail = detail, results = {} }
  end
  catalog.rescan_user_roots() -- your roots gain files between actions
  local doc = store.doc()
  local initial = {}
  for _, r in ipairs(doc.records) do
    local c = vim.deepcopy(r)
    c.layer = 3
    initial[#initial + 1] = c
  end
  local working = vim.deepcopy(initial)
  local results, any = {}, false
  for i, item in ipairs(items) do
    local sel = item.selector or item
    local pre = apply_one(item, want, working)
    if pre.mems then
      local s2 = vim.deepcopy(sel)
      s2.state = nil
      local keep, res = finish(s2, want, working, pre.mems, pre.ctx)
      working = keep
      results[i] = res
      if #res.removed > 0 or #res.written > 0 then any = true end
    else
      results[i] = pre
    end
  end
  -- The net change, written once into a fresh read.
  local remove, add = {}, {}
  local function has(list, r)
    for _, x in ipairs(list) do
      if policy.same_selector(x, r) and x.state == r.state then return true end
    end
  end
  for _, r in ipairs(initial) do
    if not has(working, r) then remove[#remove + 1] = r end
  end
  for _, r in ipairs(working) do
    if not has(initial, r) then add[#add + 1] = r end
  end
  local saved = true
  if any and (#remove > 0 or #add > 0) then
    local ok, err = store.write(remove, add)
    if not ok then return { saved = false, refused = "write_failed", detail = { msg = err }, results = results } end
    saved = true
  end
  local on, off = 0, 0
  for _, r in ipairs(results) do
    r.removed, r.written, r.still_differs = plain(r.removed), plain(r.written), plain(r.still_differs)
    if r.w then r.w = plain({ r.w })[1] end
    if r.changed then
      if want == "on" then on = on + r.changed else off = off + r.changed end
    end
  end
  return { saved = saved, results = results, changed = { on = on, off = off } }
end

return M
