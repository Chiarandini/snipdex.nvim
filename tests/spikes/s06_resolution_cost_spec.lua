-- Spike S6 (design §10.5, §21.7, §22): what resolving one instance's state
-- (§9.2 steps 1-2) costs with indexed records, so a cache per (F, E) and a
-- generation counter are enough. A prototype resolver, not snipdex's.
-- Budget (§21.7): under 5 ms for 1,000 instances.
local H = require("helpers")

local LEVEL = { tier = 1, collection = 2, file = 3, entry = 4 }
local LAYER = { author = 1, default = 2, policy = 3 }

local function level(r)
  if r.name or r.trigger then return LEVEL.entry end
  if r.file then return LEVEL.file end
  if r.collection then return LEVEL.collection end
  return LEVEL.tier
end

-- Index records by the key a matching instance can look up directly.
local function index(records)
  local idx = { tier = {}, coll = {}, file = {}, entry = {} }
  local function put(t, k, r) t[k] = t[k] or {}; table.insert(t[k], r) end
  for _, r in ipairs(records) do
    local lv = level(r)
    if lv == LEVEL.tier then put(idx.tier, r.tier, r)
    elseif lv == LEVEL.collection then put(idx.coll, r.collection, r)
    elseif lv == LEVEL.file then put(idx.file, r.collection .. "\0" .. r.file, r)
    else put(idx.entry, r.collection .. "\0" .. r.file .. "\0" .. r.name, r) end
  end
  return idx
end

local function better(a, b) -- does record a beat record b (§9.2 step 1 keys)
  local la, lb = level(a), level(b)
  if la ~= lb then return la > lb end
  local fa, fb = a.ft ~= nil, b.ft ~= nil
  if fa ~= fb then return fa end
  if a.layer ~= b.layer then return LAYER[a.layer] > LAYER[b.layer] end
  return a.state == "off" and b.state ~= "off"
end

local function resolve(inst, idx, F)
  local best, gate
  local function consider(list)
    for _, r in ipairs(list or {}) do
      if r.ft == nil or F[r.ft] or r.ft == inst.ft then
        if r.kind == "auto" then
          if not gate or better(r, gate) then gate = r end
        elseif not best or better(r, best) then best = r end
      end
    end
  end
  consider(idx.tier[inst.tier]); consider(idx.coll[inst.collection])
  consider(idx.file[inst.collection .. "\0" .. inst.file])
  consider(idx.entry[inst.collection .. "\0" .. inst.file .. "\0" .. inst.name])
  local on = not best or best.state == "on"
  if on and inst.auto and not (best and level(best) == LEVEL.entry and best.layer == "policy") then
    on = not gate or gate.state == "on"
  end
  return on
end

-- 7,000 instances over 40 collections, 10 files each; 60 records of every kind.
local insts, records = {}, {}
for c = 1, 40 do
  for f = 1, 10 do
    for k = 1, 17 do
      insts[#insts + 1] = { tier = c <= 2 and "curated" or "plugin", collection = "c" .. c, file = "f" .. f,
        name = "n" .. k, ft = (k % 3 == 0) and "all" or "markdown", auto = k % 7 == 0 }
    end
  end
end
records[#records + 1] = { tier = "plugin", ft = "tex", state = "off", layer = "default" }
records[#records + 1] = { tier = "plugin", kind = "auto", state = "off", layer = "default" }
for i = 1, 60 do
  local c = "c" .. (i % 40 + 1)
  if i % 3 == 0 then records[#records + 1] = { collection = c, state = "off", layer = "policy" }
  elseif i % 3 == 1 then records[#records + 1] = { collection = c, file = "f" .. (i % 10 + 1), state = "off", layer = "policy", ft = "markdown" }
  else records[#records + 1] = { collection = c, file = "f1", name = "n" .. (i % 17 + 1), state = "on", layer = "policy" } end
end

local idx = index(records)
local F = { markdown = true }
local t0 = vim.uv.hrtime()
local on = 0
for _, inst in ipairs(insts) do if resolve(inst, idx, F) then on = on + 1 end end
local ms = (vim.uv.hrtime() - t0) / 1e6
local per_1000 = ms / #insts * 1000
H.note("%d instances resolved in %.2f ms (%.3f ms per 1,000); %d on", #insts, ms, per_1000, on)
H.ok("under the 5 ms per 1,000 budget, uncached", per_1000 < 5, ("%.3f ms"):format(per_1000))

-- With the cache §10.5 specifies, a repeated request is a table lookup.
local cache = {}
t0 = vim.uv.hrtime()
for _, inst in ipairs(insts) do cache[inst] = resolve(inst, idx, F) end
for _ = 1, 10 do for _, inst in ipairs(insts) do local _ = cache[inst] end end
H.note("10 cached passes over %d instances: %.2f ms", #insts, (vim.uv.hrtime() - t0) / 1e6)

H.done()
