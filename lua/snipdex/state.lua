--- State (design §9.2), precedence and shadowing (§10), and the two
--- wrappers that apply it (§11.1).
---
--- Everything is computed when the menu or Tab asks, in the asking window's
--- context, and cached per context under a generation: the intake hook's
--- (loads, invalidations) and the records' (the policy file, the catalog).
local intake = require("snipdex.intake")
local identity = require("snipdex.identity")
local store = require("snipdex.store")

local M = {}

local TIER_RANK = { plugin = 1, curated = 2, user = 3 }

local S = {
  idx = nil, idx_gen = -1,
  contexts = {},   -- FE key -> context cache
  memo = {},       -- window probe key -> FE key, F, E
  DEFAULT_SHOW = nil,
  PLAIN = nil,
  DUP_MATCHES = nil,
  mark_replaced = nil, -- copies' step 0
  errors = 0,
}

--- Where copies plug in: marks `res[orig].replaced` for the originals an
--- on copy replaces among the instances applying in a context.
---@param fn fun(res: table, applying: table[])
function M.set_replaced(fn) S.mark_replaced = fn end

-- Records, indexed by what they target ------------------------------------

local function build(records)
  local idx = { tier = {}, col = {}, file = {}, entry = {}, gate_tier = {}, gate_col = {}, by_col = {} }
  local function push(t, k, r)
    local l = t[k]
    if not l then l = {}; t[k] = l end
    l[#l + 1] = r
  end
  for _, r in ipairs(records) do
    if r.kind == "auto" then
      if r.tier then push(idx.gate_tier, r.tier, r) else push(idx.gate_col, r.collection, r) end
    elseif r.level == 1 then
      push(idx.tier, r.tier, r)
    elseif r.level == 2 then
      push(idx.col, r.collection, r)
    elseif r.level == 3 then
      push(idx.file, r.collection .. "\0" .. r.file, r)
    else
      push(idx.entry, r.collection .. "\0" .. (r.file or ""), r)
    end
    if r.collection then push(idx.by_col, r.collection, r) end
  end
  return idx
end

---@return table
local function index()
  if S.override then return S.override end
  local gen = store.generation()
  if S.idx and S.idx_gen == gen then return S.idx end
  local idx = build(store.records())
  S.idx, S.idx_gen = idx, gen
  S.contexts = {}
  return idx
end
M._index = index

--- Run `fn` as if `records` were every record in force (§9.3 evaluates
--- each action on the state the earlier ones left). Nothing is cached.
---@param records table[]
---@param fn function
function M.with_records(records, fn)
  local saved_ctx, saved_memo = S.contexts, S.memo
  S.override_id = (S.override_id or 0) + 1
  S.override, S.contexts, S.memo = build(records), {}, {}
  local ok, a, b = pcall(fn)
  S.override, S.contexts, S.memo = nil, saved_ctx, saved_memo
  if not ok then error(a, 0) end
  return a, b
end

--- Whether record `a` beats record `b` (§9.2): level, then an `ft`
--- qualifier, then layer, then off over on.
function M.beats(a, b)
  if a.level ~= b.level then return a.level > b.level end
  local af, bf = a.ft ~= nil, b.ft ~= nil
  if af ~= bf then return af end
  if a.layer ~= b.layer then return a.layer > b.layer end
  return a.state == "off" and b.state == "on"
end
local beats = M.beats

local function ft_ok(r, ctx, applying)
  return r.ft == nil or ctx.Fset[r.ft] or r.ft == applying
end

local function best(list, ctx, applying, win)
  for _, r in ipairs(list or {}) do
    if ft_ok(r, ctx, applying) and (not win or beats(r, win)) then win = r end
  end
  return win
end

--- The gate (§9.2 step 2) for a tier and collection in a context.
---@return boolean on, table? winner
function M.gate(tier, collection, ctx, applying)
  local idx = index()
  local w = best(idx.gate_tier[tier], ctx, applying)
  w = best(idx.gate_col[collection], ctx, applying, w)
  return not w or w.state == "on", w
end

--- Resolve an instance (§9.2): `{ applies, ft, state, w, gate_w, held }`.
--- `ft` is the applying filetype; `w` the deciding record (nil: none).
---@param inst table
---@param ctx table a context from `M.context`
---@param max_level integer? consult only records at this level or broader (§9.3's broad state)
---@return table
function M.resolve(inst, ctx, max_level)
  local info = intake.info(inst)
  if not info then return { applies = false, state = "on" } end
  local applying, rank
  for _, ft in ipairs(info.ftlist) do
    local r = ctx.Eorder[ft]
    if r and (not rank or r < rank) then applying, rank = ft, r end
  end
  if not applying then return { applies = false, state = "on" } end
  local idx = index()
  max_level = max_level or 4
  local w = best(idx.tier[info.tier], ctx, applying)
  if max_level >= 2 then w = best(idx.col[info.collection], ctx, applying, w) end
  if max_level >= 3 and info.file then w = best(idx.file[info.collection .. "\0" .. info.file], ctx, applying, w) end
  if max_level >= 4 then
    local key = info.collection .. "\0" .. ((not info.runtime and info.file) or "")
    for _, r in ipairs(idx.entry[key] or {}) do
      if ft_ok(r, ctx, applying) and (not w or beats(r, w)) and identity.selects(r, inst, applying) then w = r end
    end
  end
  local res = { applies = true, ft = applying, state = w and w.state or "on", w = w }
  if res.state == "on" and info.kind == "autosnippets" and not (w and w.layer == 3 and w.level == 4) then
    local on, gw = M.gate(info.tier, info.collection, ctx, applying)
    res.gate_w = gw
    if not on then res.state, res.held = "off", true end
  end
  return res
end

--- Broad state of a catalog member (§9.3): a (file, filetype) pair of a
--- tier, collection or file selector, judged at `max_level` or broader, or
--- the gate alone for a `kind = "auto"` selector.
---@param m { tier: string, collection: string, file: string?, ft: string }
---@param ctx table
---@param max_level integer
---@param gate boolean?
---@return { state: string, w: table? }
function M.resolve_pair(m, ctx, max_level, gate)
  if gate then
    local on, gw = M.gate(m.tier, m.collection, ctx, m.ft)
    return { state = on and "on" or "off", w = gw }
  end
  local idx = index()
  local w = best(idx.tier[m.tier], ctx, m.ft)
  if max_level >= 2 then w = best(idx.col[m.collection], ctx, m.ft, w) end
  if max_level >= 3 and m.file then w = best(idx.file[m.collection .. "\0" .. m.file], ctx, m.ft, w) end
  return { state = w and w.state or "on", w = w }
end

-- Contexts ------------------------------------------------------------------

local function redirect(fts)
  local util = require("luasnip.util.util")
  local out, seen = {}, {}
  for _, ft in ipairs(util.redirect_filetypes(fts)) do
    if not seen[ft] then seen[ft], out[#out + 1] = true, ft end
  end
  return out
end

local function make(F, E)
  local key = table.concat(F, ",") .. "|" .. table.concat(E, ",")
  local ctx = S.contexts[key]
  if ctx then return ctx end
  ctx = { key = key, F = F, E = E, Fset = {}, Eorder = {} }
  for _, ft in ipairs(F) do ctx.Fset[ft] = true end
  for i, ft in ipairs(E) do ctx.Eorder[ft] = i end
  S.contexts[key] = ctx
  return ctx
end

--- A context: `{ ft = x }` (F = {x}, E = redirect({x, "all"})), `{ F, E }`,
--- or `{ win = w }` (computed in that window).
---@param spec table?
function M.context(spec)
  index() -- contexts are dropped when the records change
  spec = spec or {}
  if spec.F and spec.E then return make(spec.F, spec.E) end
  if spec.ft then return make({ spec.ft }, redirect({ spec.ft, "all" })) end
  local win = spec.win or vim.api.nvim_get_current_win()
  if win == 0 then win = vim.api.nvim_get_current_win() end
  local buf = vim.api.nvim_win_get_buf(win)
  local cur = vim.api.nvim_win_get_cursor(win)
  -- filetype_extend changes E without touching the buffer: the redirects
  -- of the buffer's filetypes are part of the key (§10.5).
  local redirect_of = require("luasnip.session").ft_redirect
  local parts = { win, buf, vim.api.nvim_buf_get_changedtick(buf), cur[1], cur[2], vim.bo[buf].filetype,
    S.ft_gen or 0 }
  for _, ft in ipairs(vim.split(vim.bo[buf].filetype, ".", { plain = true })) do
    parts[#parts + 1] = table.concat(redirect_of[ft] or {}, ",")
  end
  local probe = table.concat(parts, ":")
  local m = S.memo[win]
  if m and m.probe == probe then return make(m.F, m.E) end
  local both = vim.api.nvim_win_call(win, function()
    local F = vim.deepcopy(require("luasnip.session").config.ft_func())
    return { F, require("luasnip.util.util").get_snippet_filetypes() }
  end)
  local F = {}
  for _, ft in ipairs(both[1]) do
    if ft ~= "all" then F[#F + 1] = ft end
  end
  S.memo[win] = { probe = probe, F = F, E = both[2] }
  return make(F, both[2])
end

-- Per-context evaluation: state of every instance applying, repeats and
-- shadowing (§10.2, §10.3), computed together once per generation.
local function literal(base)
  return rawget(base, "trig_matcher") == S.PLAIN
end
M.literal = literal

local function upvalue(fn, name)
  for i = 1, 255 do
    local n, v = debug.getupvalue(fn, i)
    if not n then return nil end
    if n == name then return v end
  end
end

-- UPSTREAM: reading closure upvalues is removed when LuaSnip stores
-- `condition` on the snippet (docs/upstream/03-store-condition.md).
local function unconditional(base)
  local rep = rawget(base, "resolveExpandParams")
  if type(rep) ~= "function" then return false end
  return upvalue(rep, "condition") == nil and upvalue(rep, "user_resolve") == nil
end
M.unconditional = unconditional

local function evaluate(ctx)
  local ig, sg, og = intake.generation(), store.generation(), S.override and S.override_id or 0
  if ctx.ig == ig and ctx.sg == sg and ctx.og == og then return ctx end
  ctx.ig, ctx.sg, ctx.og = ig, sg, og
  local res = setmetatable({}, { __mode = "k" })
  local applying = {}
  -- Only the load sets some member of which is filed under a filetype of E.
  for _, set in pairs(intake.sets()) do
    local hit = false
    for ft in pairs(set.fts) do
      if ctx.Eorder[ft] then hit = true break end
    end
    if hit then
      for _, inst in ipairs(set.insts) do
        if res[inst] == nil and intake.alive(inst) and not intake.is_superseded(inst) then
          local r = M.resolve(inst, ctx)
          r.replaced = false
          res[inst] = r
          if r.applies then applying[#applying + 1] = inst end
        end
      end
    end
  end
  -- Step 0 (§9.2): an on copy replaces its original wherever it applies.
  if S.mark_replaced then S.mark_replaced(res, applying) end
  local on = {}
  for _, inst in ipairs(applying) do
    local r = res[inst]
    if r.state == "on" and not r.replaced then on[#on + 1] = inst end
  end
  -- Repeats (§10.3): among on instances, one kept per identity: the first
  -- by E's order of its applying filetype, then the most recently added.
  -- The aliases of one entry are not repeats of each other: the key is the
  -- identity and the alias's position in its entry.
  local kept = {}
  for _, inst in ipairs(on) do
    local r = res[inst]
    local id = identity.key(inst, r.ft) -- a string, or (unnamed) the object it expands to
    local key = id and (tostring(id) .. "\0" .. intake.info(inst).pos) or inst
    r.idkey = key
    local k = kept[key]
    if not k then
      kept[key] = inst
    else
      local kr, kinfo, info = res[k], intake.info(k) or {}, intake.info(inst) or {}
      local better = ctx.Eorder[r.ft] < ctx.Eorder[kr.ft]
        or (ctx.Eorder[r.ft] == ctx.Eorder[kr.ft] and (info.seq or 0) > (kinfo.seq or 0))
      if better then
        kr.suppressed = inst
        kept[key] = inst
      else
        r.suppressed = k
      end
    end
  end
  -- Shadowing (§10.2) among kept, on, literal instances by trigger.
  local by_trig = {}
  for _, inst in ipairs(on) do
    local r = res[inst]
    local base = intake.base_of(inst)
    if not r.suppressed and literal(base) then
      local t = rawget(base, "trigger")
      local l = by_trig[t]
      if not l then l = {}; by_trig[t] = l end
      l[#l + 1] = inst
    end
  end
  for _, list in pairs(by_trig) do
    if #list > 1 then
      for _, L in ipairs(list) do
        local li, lb = intake.info(L) or {}, intake.base_of(L)
        for _, W in ipairs(list) do
          local wi, wb = intake.info(W) or {}, intake.base_of(W)
          if W ~= L and (TIER_RANK[wi.tier] or 0) > (TIER_RANK[li.tier] or 0)
            and not (rawget(wb, "wordTrig") and not rawget(lb, "wordTrig"))
            and (li.kind ~= "autosnippets" or wi.kind == "autosnippets")
            and rawget(W, "hidden") ~= true
            and (intake.originals(W) or {}).show_condition == S.DEFAULT_SHOW then
            if unconditional(wb) then
              res[L].shadowed_by = W
              break
            else
              res[L].may_lose_to = res[L].may_lose_to or W
            end
          end
        end
      end
    end
  end
  ctx.res = res
  return ctx
end

--- An instance's full result in a context: resolve's fields plus
--- `suppressed` (the kept repeat), `shadowed_by`, `may_lose_to`, `replaced`.
---@param inst table
---@param ctx table
---@return table
function M.result(inst, ctx)
  evaluate(ctx)
  local r = ctx.res[inst]
  if not r then
    r = M.resolve(inst, ctx)
    r.replaced = false
    ctx.res[inst] = r
  end
  return r
end

--- In the menu: on, not author-hidden, not shadowed, not a suppressed
--- repeat, not replaced, not superseded (§11.1).
function M.visible(inst, ctx)
  if intake.stood_down() then return true end
  if intake.is_superseded(inst) then return false end
  local r = M.result(inst, ctx or M.context())
  if not r.applies then return true end
  return r.state == "on" and not r.suppressed and not r.shadowed_by and not r.replaced and rawget(inst, "hidden") ~= true
end

--- Expands on Tab: on, not replaced, not a suppressed repeat, not
--- superseded. Author-hidden snippets expand (§11.1).
function M.expandable(inst, ctx)
  if intake.stood_down() then return true end
  if intake.is_superseded(inst) then return false end
  local r = M.result(inst, ctx or M.context())
  if not r.applies then return true end
  return r.state == "on" and not r.suppressed and not r.replaced
end

-- The wrappers (§11.1), installed by the intake hook on every live
-- instance from its `originals`, closing over the instance.
local function guarded(fn, inst)
  local ok, v = pcall(fn, inst)
  if ok then return v end
  S.errors = S.errors + 1
  return true -- show too much rather than hide by accident
end

local ours = setmetatable({}, { __mode = "k" })

function M.install(inst, o, _)
  local show = o.show_condition
  local matches = rawget(inst, "_expandable") and S.DUP_MATCHES or o.matches
  local sc = function(ltc)
    if not guarded(M.visible, inst) then return false end
    return show(ltc)
  end
  local m = function(self, ...)
    if not guarded(M.expandable, inst) then return nil end
    return matches(self, ...)
  end
  ours[sc], ours[m] = true, true
  rawset(inst, "show_condition", sc)
  rawset(inst, "matches", m)
end

--- Whether a function is one of the wrappers (the originals-miss check).
function M.is_ours(fn) return fn ~= nil and ours[fn] == true end

--- Attach: learn LuaSnip's shared defaults, then wrap every live instance
--- from now on.
function M.attach()
  local ls = require("luasnip")
  local probe = ls.snippet({ trig = "snipdex-probe-default" }, { ls.text_node("") })
  S.DEFAULT_SHOW = probe.show_condition
  S.PLAIN = require("luasnip.nodes.util.trig_engines").plain(nil, nil)
  S.DUP_MATCHES = require("luasnip.nodes.duplicate").duplicate_expandable(probe).matches
  intake.on_alive = M.install
  intake.is_ours = M.is_ours
  -- Any filetype_extend or filetype_set changes E (§10.5), for `all` and
  -- for filetypes ft_func adds as much as for the buffer's own.
  for _, name in ipairs({ "filetype_extend", "filetype_set" }) do
    local orig = ls[name]
    if type(orig) == "function" and not rawget(M, "_wrapped_" .. name) then
      ls[name] = function(...)
        S.ft_gen = (S.ft_gen or 0) + 1
        return orig(...)
      end
      M["_wrapped_" .. name] = true
    end
  end
end

--- Whether a snippet id is offered in a window (the host's item filter, §11.1).
function M.visible_id(id, win)
  local ok, inst = pcall(require("luasnip").get_id_snippet, id)
  if not ok or not inst then return true end
  return guarded(function(i) return M.visible(i, M.context({ win = win })) end, inst)
end

--- visible_id for many ids, judged in one context: the menu asks for all
--- its items at once, and the context costs more than the judgement.
---@param ids integer[]
---@param win integer?
---@return boolean[]
function M.visible_ids(ids, win)
  local ls = require("luasnip")
  local ctx = M.context({ win = win })
  local out = {}
  for i, id in ipairs(ids) do
    local ok, inst = pcall(ls.get_id_snippet, id)
    if not ok or not inst then
      out[i] = true
    else
      out[i] = guarded(function(x) return M.visible(x, ctx) end, inst)
    end
  end
  return out
end

function M.errors() return S.errors end

return M
