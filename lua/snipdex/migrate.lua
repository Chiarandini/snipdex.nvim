--- The one-time converter (design §17): today's NoetherVim choices into the
--- policy file.
---
--- Inputs:
--- - the old toggle file (per machine): converted records are removed from
---   it, and it is renamed `.migrated` once none remain;
--- - `snippets_disabled` from config.lua, and NoetherVim-tex's `snippets`
---   options (both travel with your config): each processed record's hash
---   goes into `migrated`, so editing them later converts only new entries,
---   a choice you changed since is never reverted, and a second machine
---   does not convert again.
---
--- A record pending on this machine (its plugin not installed, its root not
--- registered, its file under no declared root) is neither converted nor
--- hashed, and is retried on later starts.
local J = require("snipdex.json")
local catalog = require("snipdex.catalog")
local intake = require("snipdex.intake")
local identity = require("snipdex.identity")
local paths = require("snipdex.paths")
local policy = require("snipdex.policy")
local port = require("snipdex.port")
local store = require("snipdex.store")

local M = {}

--- The hash marking a travelling old record processed: its canonical JSON,
--- keys sorted.
---@param rec table
---@return string
function M.hash(rec)
  local plain = {}
  for k, v in pairs(rec) do
    if type(k) == "string" and (type(v) == "string" or type(v) == "number" or type(v) == "boolean") then
      plain[k] = v
    end
  end
  local ok, text = pcall(J.encode, plain)
  return "sha256:" .. vim.fn.sha256(ok and text or vim.inspect(plain))
end

local function read_json(path)
  local fd = io.open(path, "rb")
  if not fd then return nil end
  local text = fd:read("*a")
  fd:close()
  local ok, data = pcall(vim.json.decode, text)
  return ok and data or nil, text
end

-- The directory an old owner names: an install name, `config`, or
-- `absolute` (the file is then absolute).
local function owner_dir(owner, config_dir)
  if owner == "config" then return config_dir end
  if owner == "absolute" then return "" end
  for _, p in ipairs(port.list()) do
    if p.name == owner then return p.dir end
  end
end

-- Where an old record's file is now (§17 step 6): a collection and a file
-- relative to its root, or why not.
---@return { collection: string, file: string, fmt: string, cpath: string, fts: string[] }?, string? why, string? class
local function translate(rec, config_dir)
  local dir = owner_dir(rec.owner, config_dir)
  if not dir then return nil, ("plugin %s is not installed"):format(rec.owner), "pending" end
  local abs = rec.owner == "absolute" and rec.file or (dir .. "/" .. rec.file)
  local cpath = paths.comparable(vim.fs.normalize(abs))
  local c, rel, fmt = catalog.locate(cpath)
  if not c then
    local plugin = catalog.plugin_of(cpath)
    if plugin then catalog.discover(plugin) end
    c, rel, fmt = catalog.locate(cpath)
  end
  if not c then
    if rec.owner == "absolute" then return nil, "no root of yours contains " .. rec.file, "pending" end
    return nil, ("%s is under no declared root"):format(rec.file), "pending"
  end
  if c.unnamed then return nil, "its collection cannot be named", "unnamed" end
  local f = c.files[rel]
  return { collection = c.id, file = rel, fmt = fmt, cpath = cpath, fts = f and f.fts or {} }
end

-- Live instances of a file, in one filetype or any.
local function instances_of(cpath, ft)
  local out = {}
  intake.each(function(inst, info)
    if info and info.cpath == cpath and (not ft or vim.tbl_contains(info.ftlist, ft)) then
      out[#out + 1] = inst
    end
  end)
  return out
end

-- Resolve one old record by the old rules (§17 step 2) into new records.
---@return table[] new, string? why, string? class
local function resolve(rec, where, load)
  -- The qualifier is kept only when the file serves more than one
  -- filetype; `all` means every filetype.
  local ft = rec.ft
  if ft == "all" or #where.fts <= 1 then ft = nil end
  if rec.trigger == nil then
    if not catalog.get(where.collection).files[where.file] then
      return {}, "the file no longer exists", "unresolved"
    end
    return { { collection = where.collection, file = where.file, ft = ft } }
  end
  -- Load the filetypes it names (step 1).
  for _, f in ipairs(rec.ft and { rec.ft } or where.fts) do load(f) end
  local same, seen = {}, {}
  for _, inst in ipairs(instances_of(where.cpath, rec.ft ~= "all" and rec.ft or nil)) do
    local base = intake.base_of(inst)
    if rawget(base, "trigger") == rec.trigger then
      -- One per entry: an entry loaded for several filetypes is one snippet.
      local e = identity.entry(inst)
      local key = e and e.group or base
      if not seen[key] then
        seen[key] = true
        same[#same + 1] = { inst = inst, line = intake.info(inst).line }
      end
    end
  end
  if #same == 0 then return {}, "no snippet with that trigger in that file", "unresolved" end
  local picked = same
  if (rec.nth or rec.line) and #same > 1 then
    if where.fmt == "vscode" and rec.nth then
      -- An nth on a JSON file named an order that is random per process (G4).
      return {}, "nth on a JSON file, and the trigger has several snippets", "unreliable"
    end
    table.sort(same, function(a, b) return (a.line or 0) < (b.line or 0) end)
    if rec.nth then
      picked = { same[rec.nth] }
      if not picked[1] then return {}, ("%d snippets have this trigger, not %d"):format(#same, rec.nth), "ambiguous" end
    else
      picked = {}
      for _, s in ipairs(same) do
        if s.line == rec.line then picked[#picked + 1] = s end
      end
      if #picked ~= 1 then return {}, "no snippet with this trigger on that line", "ambiguous" end
    end
  end
  local out, unnamed = {}, {}
  for _, s in ipairs(picked) do
    local id = identity.of(s.inst)
    if not id or id.unnamed then
      unnamed[#unnamed + 1] = id and id.unnamed or "no identity"
    else
      out[#out + 1] = { collection = id.collection, file = id.file, name = id.name, trigger = id.trigger,
        nth = id.nth, hint = id.hint, ft = ft }
    end
  end
  if #out == 0 and #unnamed > 0 then return {}, "now unnamed: " .. unnamed[1], "unnamed" end
  return out, (#unnamed > 0) and ("some now unnamed: " .. unnamed[1]) or nil, (#unnamed > 0) and "unnamed" or nil
end

--- Convert. `inputs`:
--- - `toggles`: path of the old toggle file;
--- - `disabled`: `snippets_disabled`, as config.lua holds it;
--- - `tex`: NoetherVim-tex's `snippets` options (`{ conventions, acronyms }`);
--- - `tex_collection`: the id NoetherVim-tex's collections take (default
---   "NoetherVim-tex");
--- - `config_dir`: what `owner = "config"` paths are relative to.
--- Returns the report (§17 results by kind).
---@param inputs table
---@param load fun(ft: string)
---@return table report
function M.run(inputs, load)
  local report = { converted = {}, unresolved = {}, ambiguous = {}, unreliable = {}, unnamed = {}, pending = {},
    kept_existing = {}, already = 0, already_by = {}, written = false }
  local cause, detail = store.refusal()
  if cause then
    report.refused, report.detail = cause, detail
    return report
  end
  local doc = store.doc()
  local migrated = {}
  for _, h in ipairs(doc.migrated or {}) do migrated[h] = true end
  local config_dir = inputs.config_dir or vim.fn.stdpath("config")

  -- The old records, each with where it came from.
  local olds = {}
  local toggle_data
  if inputs.toggles then
    toggle_data = read_json(inputs.toggles)
    if type(toggle_data) == "table" and vim.islist(toggle_data) then
      for i, r in ipairs(toggle_data) do
        if type(r) == "table" and type(r.owner) == "string" and type(r.file) == "string" then
          olds[#olds + 1] = { rec = r, source = "toggle", state = r.state == "on" and "on" or "off", index = i }
        end
      end
    end
  end
  for _, r in ipairs(type(inputs.disabled) == "table" and inputs.disabled or {}) do
    if type(r) == "table" and type(r.owner) == "string" and type(r.file) == "string" then
      local h = M.hash(r)
      if migrated[h] then
        report.already = report.already + 1
        report.already_by.config = (report.already_by.config or 0) + 1
      else
        olds[#olds + 1] = { rec = r, source = "config", state = "off", hash = h }
      end
    end
  end
  for _, opt in ipairs({ "conventions", "acronyms" }) do
    -- No options given means nothing to convert, not `false`.
    local v
    if type(inputs.tex) == "table" then v = inputs.tex[opt] end
    if v ~= nil then
      local h = M.hash({ input = "noethervim-tex", option = opt, value = v })
      if migrated[h] then
        report.already = report.already + 1
        report.already_by.tex = (report.already_by.tex or 0) + 1
      else
        olds[#olds + 1] = { tex = opt, value = v, source = "tex", hash = h }
      end
    end
  end

  -- Resolve and translate (steps 1-3, 6).
  local new = {}       -- { record, source, old }
  local processed = {} -- olds marked done (hashed or removed from the toggle file)
  for _, o in ipairs(olds) do
    if o.source == "tex" then
      local id = (inputs.tex_collection or "NoetherVim-tex") .. "/" .. o.tex
      if catalog.get(id) then
        if o.value then new[#new + 1] = { record = { collection = id, state = "on" }, source = "tex", old = o } end
        report.converted[#report.converted + 1] = { old = { [o.tex] = o.value }, source = "tex",
          new = o.value and { { collection = id, state = "on" } } or {} }
        processed[#processed + 1] = o
      else
        report.pending[#report.pending + 1] = { old = { [o.tex] = o.value }, source = "tex", why = id .. " is not known here" }
      end
    else
      local where, why, class = translate(o.rec, config_dir)
      if not where then
        local list = report[class] or report.pending
        list[#list + 1] = { old = o.rec, source = o.source, why = why }
        if class ~= "pending" then processed[#processed + 1] = o end
      else
        local recs, rwhy, rclass = resolve(o.rec, where, load)
        if rclass then
          local list = report[rclass]
          list[#list + 1] = { old = o.rec, source = o.source, why = rwhy }
        end
        if #recs > 0 then
          for _, r in ipairs(recs) do
            r.state = o.state
            new[#new + 1] = { record = r, source = o.source, old = o }
          end
          report.converted[#report.converted + 1] = { old = o.rec, source = o.source, new = recs }
        end
        processed[#processed + 1] = o
      end
    end
  end

  -- Merge (step 4): existing records always win; between old inputs on a
  -- shared selector, the toggle beats snippets_disabled.
  local add = {}
  local function find(list, rec)
    for i, x in ipairs(list) do
      if policy.same_selector(x.record or x, rec) then return i end
    end
  end
  for _, n in ipairs(new) do
    local v = policy.validate(vim.deepcopy(n.record))
    if v then
      if find(doc.records, v) then
        report.kept_existing[#report.kept_existing + 1] = { old = n.old.rec or n.old.tex, record = v }
      else
        local i = find(add, v)
        if not i then
          add[#add + 1] = { record = v, source = n.source }
        elseif add[i].source ~= "toggle" and n.source == "toggle" then
          add[i] = { record = v, source = n.source }
        end
      end
    end
  end

  -- Write (step 5): records and hashes together; only then is the toggle
  -- file trimmed.
  local hashes = {}
  for _, o in ipairs(processed) do
    if o.hash then hashes[#hashes + 1] = o.hash end
  end
  local recs = vim.tbl_map(function(a) return a.record end, add)
  if #recs > 0 or #hashes > 0 then
    local ok, err = store.write({}, recs, hashes)
    if not ok then
      report.refused, report.detail = "write_failed", { msg = err }
      return report
    end
    report.written = true
  end
  report.added = recs

  if inputs.toggles and type(toggle_data) == "table" then
    local done = {}
    for _, o in ipairs(processed) do
      if o.source == "toggle" then done[o.index] = true end
    end
    if next(done) then
      -- The original is kept once, beside it, before anything is removed.
      local keep = inputs.toggles .. ".premigration"
      if not vim.uv.fs_stat(keep) then vim.uv.fs_copyfile(inputs.toggles, keep) end
      local left = {}
      for i, r in ipairs(toggle_data) do
        if not done[i] then left[#left + 1] = r end
      end
      if #left == 0 then
        vim.uv.fs_rename(inputs.toggles, inputs.toggles .. ".migrated")
        report.toggles_renamed = true
      else
        vim.fn.writefile({ vim.json.encode(left) }, inputs.toggles)
      end
      report.toggles_left = #left
    end
  end
  return report
end

return M
